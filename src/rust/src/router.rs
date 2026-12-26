//! Matches requests to routes on tokio workers, so 404, 405 and fixed responses
//! never call R.

use std::{borrow::Cow, collections::HashMap, sync::Arc, time::Duration};

use bytes::Bytes;
use extendr_api::{prelude::*, Result};
use hyper::{
    header::{HeaderValue, ALLOW},
    Method, Response,
};
use matchit::InsertError;
use percent_encoding::{percent_decode_str, percent_encode, AsciiSet, CONTROLS};
use tokio::sync::broadcast;

use crate::{
    cache::{route_cache, CachedResponse, RouteCache},
    error::Error,
    response::{status_response, Body, ResponseSpec},
    sse::SseChannel,
};

#[derive(Clone)]
pub enum Target {
    /// Index into the R-side handler list, and the route's response cache
    /// if it has one.
    R {
        id: i32,
        cache: Option<RouteCache>,
    },
    Fixed(Arc<CachedResponse>),
    /// Subscribe the client to a broadcast event stream. R handler `gate`, if
    /// not 0, can refuse it first.
    Channel {
        tx: broadcast::Sender<Bytes>,
        gate: i32,
    },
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

#[derive(Clone)]
pub struct Socket {
    /// R handler number.
    pub id: i32,
    /// Ask that handler before the connection opens?
    pub gated: bool,
    /// Sites whose pages may connect. Empty means any.
    origins: Vec<String>,
}

impl Socket {
    /// Browsers always send `Origin`, and other clients can send anything.
    pub fn allows(&self, origin: Option<&HeaderValue>) -> bool {
        self.origins.is_empty()
            || origin.is_none_or(|o| self.origins.iter().any(|a| a.as_bytes() == o.as_bytes()))
    }
}

#[derive(Clone, Default)]
pub struct RouteTable {
    by_method: HashMap<Method, matchit::Router<Target>>,
    /// WebSocket routes, by path.
    sockets: matchit::Router<Socket>,
    /// R handler for requests no route matched.
    fallback: Option<i32>,
}

impl RouteTable {
    fn insert(&mut self, method: &str, path: &str, target: Target) -> crate::error::Result<()> {
        let method = Method::from_bytes(method.to_ascii_uppercase().as_bytes())
            .map_err(|_| Error::Server(format!("Invalid method `{method}`")))?;
        self.by_method
            .entry(method)
            .or_default()
            .insert(encode_route(path), target)
            .map_err(|e| bad_route(path, e))
    }

    pub fn lookup(&self, method: &Method, path: &str) -> Match {
        let path = &*normalize_escapes(path);
        let at = |method| self.by_method.get(method).and_then(|r| r.at(path).ok());
        let found =
            at(method).or_else(|| (method == Method::HEAD).then(|| at(&Method::GET)).flatten());
        if let Some(m) = found {
            return Match::Found(m.value.clone(), decode_params(&m.params));
        }
        let mut allowed: Vec<Method> = self
            .by_method
            .iter()
            .filter(|(_, r)| r.at(path).is_ok())
            .map(|(m, _)| m.clone())
            .collect();
        if !allowed.is_empty() {
            if allowed.contains(&Method::GET) && !allowed.contains(&Method::HEAD) {
                allowed.push(Method::HEAD);
            }
            allowed.sort_by(|a, b| a.as_str().cmp(b.as_str()));
            return Match::MethodNotAllowed(allowed);
        }
        match self.fallback {
            Some(id) => Match::Found(Target::R { id, cache: None }, Vec::new()),
            None => Match::NotFound,
        }
    }

    /// The WebSocket handler for a path, and its path parameters.
    pub fn socket(&self, path: &str) -> Option<(&Socket, Vec<(String, String)>)> {
        let path = normalize_escapes(path);
        let m = self.sockets.at(&path).ok()?;
        Some((m.value, decode_params(&m.params)))
    }
}

fn bad_route(path: &str, error: InsertError) -> Error {
    let why = match error {
        InsertError::Conflict { with } if with == encode_route(path) => {
            "another route has the same method and path".into()
        }
        InsertError::Conflict { with } => {
            format!("it matches the same requests as `{with}`")
        }
        InsertError::InvalidParam => "write a parameter as `{name}`".into(),
        InsertError::InvalidParamSegment => "put a `/` between two parameters".into(),
        InsertError::InvalidCatchAll => "`{*name}` must come last, after a `/`".into(),
        other => other.to_string(),
    };
    Error::Server(format!("Route `{path}`: {why}"))
}

/// What a normalized path escapes, besides non-ASCII characters.
const ESCAPED: &AsciiSet = &CONTROLS
    .add(b' ')
    .add(b'#')
    .add(b'%')
    .add(b'/')
    .add(b'?')
    .add(b'{')
    .add(b'}');

/// One spelling for each path: `/caf%c3%a9`, `/caf%C3%A9` and `/café` are the
/// same, and so are `/a%2Db` and `/a-b`.
fn normalize_escapes(path: &str) -> Cow<'_, str> {
    if path.is_ascii() && !path.contains('%') {
        return Cow::Borrowed(path);
    }
    Cow::Owned(encode_path(path))
}

fn encode_path(path: &str) -> String {
    let segments: Vec<String> = path
        .split('/')
        .map(|segment| {
            let bytes: Vec<u8> = percent_decode_str(segment).collect();
            percent_encode(&bytes, ESCAPED).to_string()
        })
        .collect();
    segments.join("/")
}

/// A route's path in the form requests have, with its `{parameters}` kept.
fn encode_route(path: &str) -> String {
    let mut out = String::with_capacity(path.len());
    let mut rest = path;
    while let Some(open) = rest.find('{') {
        let end = rest[open..].find('}').map_or(rest.len(), |i| open + i + 1);
        out.push_str(&encode_path(&rest[..open]));
        out.push_str(&rest[open..end]);
        rest = &rest[end..];
    }
    out.push_str(&encode_path(rest));
    out
}

fn decode_params(params: &matchit::Params) -> Vec<(String, String)> {
    params
        .iter()
        .map(|(k, v)| {
            let v = percent_decode_str(v).decode_utf8_lossy();
            (k.to_string(), v.into_owned())
        })
        .collect()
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

/// The cache accepts at most 1000 years, and `Inf` means "always".
pub fn long_time(seconds: f64) -> Duration {
    const CENTURY: f64 = 100.0 * 365.0 * 24.0 * 3600.0;
    Duration::from_secs_f64(seconds.clamp(0.0, CENTURY))
}

/// A set of routes, built from R and handed to a server when it starts.
/// @noRd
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
    /// R handler number `gate`, if not 0, can refuse a client.
    fn channel(
        &mut self,
        method: &str,
        path: &str,
        channel: &SseChannel,
        #[extendr(default = "0L")] gate: i32,
    ) -> Result<()> {
        let tx = channel.tx.clone();
        Ok(self
            .table
            .insert(method, path, Target::Channel { tx, gate })?)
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
        let cache = (cache_ttl > 0.0)
            .then(|| route_cache(long_time(cache_ttl), cache_max_bytes.max(0.0) as u64));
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
        let cache = (cache_ttl > 0.0)
            .then(|| route_cache(long_time(cache_ttl), cache_max_bytes.max(0.0) as u64));
        Ok(self.table.insert(method, path, Target::R { id, cache })?)
    }

    /// Route `method path` to a response that never involves R.
    fn fixed(&mut self, method: &str, path: &str, response: Robj) -> Result<()> {
        let spec = ResponseSpec::from_robj(&response)?;
        let fixed = CachedResponse::fixed(&spec).ok_or_else(|| {
            Error::Server(format!("route `{path}`: the response has no fixed body"))
        })?;
        Ok(self
            .table
            .insert(method, path, Target::Fixed(Arc::new(fixed)))?)
    }

    /// Route WebSocket connections at `path` to R handler number `id`. If
    /// `gated`, the handler sees the request first and can refuse it.
    fn socket(&mut self, path: &str, id: i32, origins: Vec<String>, gated: bool) -> Result<()> {
        let any = origins.iter().any(|o| o == "*");
        let origins = if any { Vec::new() } else { origins };
        Ok(self
            .table
            .sockets
            .insert(encode_route(path), Socket { id, gated, origins })
            .map_err(|e| bad_route(path, e))?)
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
