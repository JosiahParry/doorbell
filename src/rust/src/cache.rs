//! Response caching for routes registered with `cache =`.
//!
//! A cache hit is answered on the tokio worker without involving R.
//! Concurrent misses for the same URL are coalesced by moka: one request
//! runs the R handler and the rest wait for its result.

use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use hyper::header::{HeaderName, HeaderValue, CONTENT_ENCODING, CONTENT_LENGTH, CONTENT_TYPE};
use hyper::{Response, StatusCode};
use moka::future::Cache;

use crate::precompressed::{gzip_headers, Gzipped};
use crate::response::{empty, full, Body, BodySpec, ResponseSpec};

pub const CACHE_HEADER: &str = "x-doorbell-cache";

/// A response in a form that can be replayed any number of times.
pub struct CachedResponse {
    status: StatusCode,
    headers: Vec<(HeaderName, HeaderValue)>,
    body: Bytes,
    content_type: Option<String>,
    /// Already encoded by the app, so never gzipped again.
    encoded: bool,
    gzipped: Gzipped,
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
        let headers: Vec<(HeaderName, HeaderValue)> = spec
            .headers
            .iter()
            .filter_map(|(n, v)| {
                let n = HeaderName::from_bytes(n.as_bytes()).ok()?;
                let v = HeaderValue::from_str(v).ok()?;
                (n != CONTENT_LENGTH).then_some((n, v))
            })
            .collect();
        let content_type = headers
            .iter()
            .find(|(n, _)| n == CONTENT_TYPE)
            .and_then(|(_, v)| v.to_str().ok())
            .map(str::to_string);
        let encoded = headers
            .iter()
            .any(|(n, v)| n == CONTENT_ENCODING && v != "identity");
        Some(CachedResponse {
            status,
            headers,
            body,
            content_type,
            encoded,
            gzipped: Gzipped::default(),
        })
    }

    /// Replay the response. With `gzip`, a compressed copy is made the first
    /// time and served from then on.
    pub fn response(&self, head: bool, hit: bool, gzip: bool) -> Response<Body> {
        let gz = if gzip && !self.encoded {
            self.gzipped.get(&self.body, self.content_type.as_deref())
        } else {
            None
        };
        let bytes = gz.unwrap_or(&self.body);
        let mut resp = Response::new(if head { empty() } else { full(bytes.clone()) });
        *resp.status_mut() = self.status;
        let h = resp.headers_mut();
        for (n, v) in &self.headers {
            if gz.is_some() && n == CONTENT_ENCODING {
                continue;
            }
            h.append(n.clone(), v.clone());
        }
        if gz.is_some() {
            gzip_headers(h);
        }
        if head {
            h.insert(CONTENT_LENGTH, HeaderValue::from(bytes.len()));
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
            let size = key.len() + 2 * value.body.len() + 256;
            u32::try_from(size).unwrap_or(u32::MAX)
        })
        .max_capacity(max_bytes)
        .build()
}
