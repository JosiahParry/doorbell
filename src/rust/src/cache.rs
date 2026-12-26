//! Response caches for routes. moka makes concurrent misses for one key wait
//! for a single call to R.

use crate::{
    precompressed::{gzip_headers, Gzipped},
    response::{empty, full, header_value, Body, BodySpec, ResponseSpec},
};
use bytes::Bytes;
use hyper::{
    header::{
        HeaderName, HeaderValue, CACHE_CONTROL, CONTENT_ENCODING, CONTENT_LENGTH, CONTENT_TYPE,
        SET_COOKIE, VARY,
    },
    Response, StatusCode,
};
use moka::future::Cache;
use std::{sync::Arc, time::Duration};

pub const HIT: Option<&str> = Some("HIT");
pub const MISS: Option<&str> = Some("MISS");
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
    /// `None` unless the response is a 2xx that any client may receive.
    pub fn from_spec(spec: &ResponseSpec) -> Option<Self> {
        if !(200..300).contains(&spec.status) {
            return None;
        }
        let mut copy = Self::fixed(spec)?;
        // fiery adds its session cookie to every new client's response.
        copy.headers
            .retain(|(n, v)| n != SET_COOKIE || !v.as_bytes().starts_with(b"fiery_id="));
        copy.is_shareable().then_some(copy)
    }

    /// `None` for files and streams, which have no body in memory.
    pub fn fixed(spec: &ResponseSpec) -> Option<Self> {
        let status = StatusCode::from_u16(spec.status).ok()?;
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
                let v = header_value(v)?;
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

    /// A response that sets a cookie, forbids storing or varies by request
    /// belongs to the client that asked for it.
    fn is_shareable(&self) -> bool {
        self.headers.iter().all(|(name, value)| {
            let value = String::from_utf8_lossy(value.as_bytes()).to_ascii_lowercase();
            let mut tokens = value.split(',').map(str::trim);
            match *name {
                SET_COOKIE => false,
                CACHE_CONTROL => !tokens.any(|t| matches!(t, "no-store" | "no-cache" | "private")),
                VARY => tokens.all(|t| matches!(t, "accept" | "accept-encoding")),
                _ => true,
            }
        })
    }

    /// Replay the response. With `gzip`, compress it the first time and reuse
    /// that copy. `status` goes into the cache header, if given.
    pub fn response(&self, head: bool, status: Option<&'static str>, gzip: bool) -> Response<Body> {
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
        if let Some(status) = status {
            h.insert(
                HeaderName::from_static(CACHE_HEADER),
                HeaderValue::from_static(status),
            );
        }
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
