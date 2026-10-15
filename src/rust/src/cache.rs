//! Response caching for routes registered with `cache =`.
//!
//! A cache hit is answered on the tokio worker without involving R.
//! Concurrent misses for the same URL are coalesced by moka: one request
//! runs the R handler and the rest wait for its result.

use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use hyper::header::{HeaderName, HeaderValue, CONTENT_LENGTH};
use hyper::{Response, StatusCode};
use moka::future::Cache;

use crate::response::{empty, full, BodySpec, Body, ResponseSpec};

pub const CACHE_HEADER: &str = "x-httprs-cache";

/// A response in a form that can be replayed any number of times.
pub struct CachedResponse {
    status: StatusCode,
    headers: Vec<(HeaderName, HeaderValue)>,
    body: Bytes,
}

impl CachedResponse {
    /// `None` unless the response is a 2xx with an in-memory body: errors,
    /// files and streams are never cached.
    pub fn from_spec(spec: &ResponseSpec) -> Option<Self> {
        let status = StatusCode::from_u16(spec.status).ok()?;
        if !status.is_success() {
            return None;
        }
        let body = match &spec.body {
            BodySpec::Empty => Bytes::new(),
            BodySpec::Bytes(b) => b.clone(),
            BodySpec::File { .. } | BodySpec::Stream(_) => return None,
        };
        let headers = spec
            .headers
            .iter()
            .filter_map(|(n, v)| {
                let n = HeaderName::from_bytes(n.as_bytes()).ok()?;
                let v = HeaderValue::from_str(v).ok()?;
                (n != CONTENT_LENGTH).then_some((n, v))
            })
            .collect();
        Some(CachedResponse {
            status,
            headers,
            body,
        })
    }

    pub fn response(&self, head: bool, hit: bool) -> Response<Body> {
        let body = if head {
            empty()
        } else {
            full(self.body.clone())
        };
        let mut resp = Response::new(body);
        *resp.status_mut() = self.status;
        let h = resp.headers_mut();
        for (n, v) in &self.headers {
            h.append(n.clone(), v.clone());
        }
        h.insert(
            HeaderName::from_static(CACHE_HEADER),
            HeaderValue::from_static(if hit { "HIT" } else { "MISS" }),
        );
        resp
    }
}

pub type RouteCache = Cache<String, Arc<CachedResponse>>;

/// A cache whose entries expire after `ttl`, holding at most about
/// `max_bytes` of response bodies.
pub fn route_cache(ttl: Duration, max_bytes: u64) -> RouteCache {
    Cache::builder()
        .time_to_live(ttl)
        .weigher(|key: &String, value: &Arc<CachedResponse>| {
            let size = key.len() + value.body.len() + 256;
            u32::try_from(size).unwrap_or(u32::MAX)
        })
        .max_capacity(max_bytes)
        .build()
}
