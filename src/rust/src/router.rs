//! Request routing on the tokio workers.
//!
//! Routes are matched here, before R is involved: unknown paths get 404,
//! known paths with the wrong method get 405, and fixed routes are answered
//! from memory. Only requests for R handlers reach R, tagged with the
//! handler's index and the extracted path parameters.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use extendr_api::prelude::*;
use extendr_api::Result;
use hyper::header::{HeaderValue, ALLOW, CONTENT_TYPE};
use hyper::{Method, Response, StatusCode};
use tokio::sync::broadcast;

use crate::cache::{route_cache, RouteCache};
use crate::error::Error;
use crate::precompressed::{gzip_headers, Gzipped};
use crate::response::{empty, full, status_response, Body};
use crate::sse::SseChannel;

/// A response known when the route is registered.
pub struct Fixed {
    status: StatusCode,
    content_type: HeaderValue,
    body: Bytes,
    gzipped: Gzipped,
}

impl Fixed {
    /// With `gzip`, a compressed copy is made once and reused.
    pub fn response(&self, head: bool, gzip: bool) -> Response<Body> {
        let gz = if gzip {
            self.gzipped
                .get(&self.body, self.content_type.to_str().ok())
        } else {
            None
        };
        let bytes = gz.unwrap_or(&self.body);
        let mut resp = Response::new(if head { empty() } else { full(bytes.clone()) });
        *resp.status_mut() = self.status;
        let h = resp.headers_mut();
        h.insert(CONTENT_TYPE, self.content_type.clone());
        if gz.is_some() {
            gzip_headers(h);
        }
        resp
    }
}
#[derive(Clone)]
pub enum Target {
    /// Index into the R-side handler list, and the route's response cache
    /// if it has one.
    R {
        id: i32,
        cache: Option<RouteCache>,
    },
    Fixed(Arc<Fixed>),
    /// Subscribe the client to a broadcast event stream.
    Channel(broadcast::Sender<Bytes>),
    /// In front of an httpuv-style app: hand the request to the app, caching
    /// its responses if `cache` is set.
    Pass {
        cache: Option<RouteCache>,
    },
}

pub enum Match {
    Found(Target, Vec<(String, String)>),
    MethodNotAllowed(Vec<Method>),
    NotFound,
}

#[derive(Clone, Default)]
pub struct RouteTable {
    by_method: HashMap<Method, matchit::Router<Target>>,
    /// R handler for requests no route matched.
    fallback: Option<i32>,
}

impl RouteTable {
    fn insert(&mut self, method: &str, path: &str, target: Target) -> crate::error::Result<()> {
        let method = Method::from_bytes(method.to_ascii_uppercase().as_bytes())
            .map_err(|_| Error::Server(format!("invalid method `{method}`")))?;
        self.by_method
            .entry(method)
            .or_default()
            .insert(path, target)
            .map_err(|e| Error::Server(format!("route `{path}`: {e}")))
    }

    pub fn lookup(&self, method: &Method, path: &str) -> Match {
        let routes = self.by_method.get(method).or_else(|| {
            (method == Method::HEAD)
                .then(|| self.by_method.get(&Method::GET))
                .flatten()
        });
        if let Some(m) = routes.and_then(|r| r.at(path).ok()) {
            let params = m
                .params
                .iter()
                .map(|(k, v)| {
                    let v = percent_encoding::percent_decode_str(v).decode_utf8_lossy();
                    (k.to_string(), v.into_owned())
                })
                .collect();
            return Match::Found(m.value.clone(), params);
        }
        if let Some(id) = self.fallback {
            return Match::Found(Target::R { id, cache: None }, Vec::new());
        }
        let allowed: Vec<Method> = self
            .by_method
            .iter()
            .filter(|(_, r)| r.at(path).is_ok())
            .map(|(m, _)| m.clone())
            .collect();
        if allowed.is_empty() {
            Match::NotFound
        } else {
            Match::MethodNotAllowed(allowed)
        }
    }
}

pub fn method_not_allowed(allowed: &[Method]) -> Response<Body> {
    let mut resp = status_response(405);
    let list = allowed
        .iter()
        .map(Method::as_str)
        .collect::<Vec<_>>()
        .join(", ");
    if let Ok(v) = HeaderValue::from_str(&list) {
        resp.headers_mut().insert(ALLOW, v);
    }
    resp
}

/// A set of routes, built from R and handed to a server when it starts.
#[extendr]
pub struct HttpRouter {
    pub(crate) table: RouteTable,
}

#[extendr]
impl HttpRouter {
    fn new() -> Self {
        HttpRouter {
            table: RouteTable::default(),
        }
    }

    /// Route `method path` to an event stream: each request subscribes to
    /// `channel` without involving R.
    fn channel(&mut self, method: &str, path: &str, channel: &SseChannel) -> Result<()> {
        Ok(self
            .table
            .insert(method, path, Target::Channel(channel.tx.clone()))?)
    }

    /// In front of an httpuv-style app: cache the app's successful responses
    /// to `method path` for `cache_ttl` seconds.
    fn pass(
        &mut self,
        method: &str,
        path: &str,
        cache_ttl: f64,
        #[extendr(default = "67108864")] cache_max_bytes: f64,
    ) -> Result<()> {
        let cache = (cache_ttl.is_finite() && cache_ttl > 0.0).then(|| {
            route_cache(
                Duration::from_secs_f64(cache_ttl),
                cache_max_bytes.max(0.0) as u64,
            )
        });
        Ok(self.table.insert(method, path, Target::Pass { cache })?)
    }

    /// Route `method path` to R handler number `id`. With `cache_ttl > 0`,
    /// successful responses are cached for that many seconds, keyed by path
    /// and query string, in at most `cache_max_bytes`.
    fn handler(
        &mut self,
        method: &str,
        path: &str,
        id: i32,
        #[extendr(default = "0")] cache_ttl: f64,
        #[extendr(default = "67108864")] cache_max_bytes: f64,
    ) -> Result<()> {
        let cache = (cache_ttl.is_finite() && cache_ttl > 0.0).then(|| {
            route_cache(
                Duration::from_secs_f64(cache_ttl),
                cache_max_bytes.max(0.0) as u64,
            )
        });
        Ok(self.table.insert(method, path, Target::R { id, cache })?)
    }

    /// Route `method path` to a response that never involves R.
    fn fixed(
        &mut self,
        method: &str,
        path: &str,
        status: i32,
        content_type: &str,
        body: Raw,
    ) -> Result<()> {
        let status = u16::try_from(status)
            .ok()
            .and_then(|s| StatusCode::from_u16(s).ok())
            .ok_or_else(|| Error::Server(format!("invalid status {status}")))?;
        let content_type = HeaderValue::from_str(content_type)
            .map_err(|_| Error::Server(format!("invalid content type `{content_type}`")))?;
        let fixed = Fixed {
            status,
            content_type,
            body: Bytes::copy_from_slice(body.as_slice()),
            gzipped: Gzipped::default(),
        };
        Ok(self
            .table
            .insert(method, path, Target::Fixed(Arc::new(fixed)))?)
    }

    /// R handler number `id` answers requests no route matched.
    fn fallback(&mut self, id: i32) {
        self.table.fallback = Some(id);
    }
}

extendr_module! {
    mod router;
    impl HttpRouter;
}
