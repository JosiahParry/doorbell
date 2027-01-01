//! Matches requests to routes on tokio workers, so 404, 405 and fixed responses
//! never call R.

use std::{borrow::Cow, collections::HashMap, sync::Arc, time::Duration};

use bytes::Bytes;
use extendr_api::{prelude::*, Result};
use hyper::Method;
use matchit::InsertError;
use percent_encoding::{percent_decode_str, percent_encode, AsciiSet, CONTROLS};
use tokio::sync::broadcast;

use crate::{
    cache::{route_cache, CachedResponse, RouteCache},
    error::Error,
    response::ResponseSpec,
    sse::SseChannel,
};

#[derive(Clone)]
pub enum Target {
    /// Index into the R-side handler list, and the route's response cache
    /// if it has one.
    R {
        id: i32,
        cache: Option<RouteCache>,
        /// Does R read the body in chunks?
        streams: bool,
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

/// The type in `{id:int}`.
#[derive(Clone, Copy)]
enum ParamType {
    Int,
    Dbl,
    Chr,
}

impl ParamType {
    fn parse(name: &str) -> Option<Self> {
        match name {
            "int" => Some(Self::Int),
            "dbl" => Some(Self::Dbl),
            "chr" => Some(Self::Chr),
            _ => None,
        }
    }

    /// `None` if the text isn't a value of this type.
    fn read(self, text: Cow<'_, str>) -> Option<Param> {
        match self {
            Self::Chr => Some(Param::Chr(text.into_owned())),
            _ if text.starts_with('+') => None,
            // R uses the smallest integer for `NA`.
            Self::Int => text.parse().ok().filter(|x| *x != i32::MIN).map(Param::Int),
            Self::Dbl => text
                .parse()
                .ok()
                .filter(|x: &f64| x.is_finite())
                .map(Param::Dbl),
        }
    }
}

/// The value of a path parameter.
#[derive(Clone)]
pub enum Param {
    Int(i32),
    Dbl(f64),
    Chr(String),
}

impl From<Param> for Robj {
    fn from(x: Param) -> Self {
        match x {
            Param::Int(x) => x.into(),
            Param::Dbl(x) => x.into(),
            Param::Chr(x) => x.into(),
        }
    }
}

/// Path parameters by name, in the order of the path.
pub type Params = Vec<(String, Param)>;

pub enum Match {
    Found(Target, Params),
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
    pub origins: Vec<String>,
}

#[derive(Clone)]
struct Typed<T> {
    value: T,
    types: Vec<ParamType>,
}

impl<T> Typed<T> {
    /// The route for `path`, if every parameter has a value of its type.
    fn find<'a>(routes: &'a matchit::Router<Self>, path: &str) -> Option<(&'a T, Params)> {
        let found = routes.at(path).ok()?;
        let params = found
            .params
            .iter()
            .zip(&found.value.types)
            .map(|((name, text), ty)| {
                let text = percent_decode_str(text).decode_utf8_lossy();
                Some((name.to_string(), ty.read(text)?))
            })
            .collect::<Option<Params>>()?;
        Some((&found.value.value, params))
    }
}

#[derive(Clone, Default)]
pub struct RouteTable {
    by_method: HashMap<Method, matchit::Router<Typed<Target>>>,
    /// WebSocket routes, by path.
    sockets: matchit::Router<Typed<Socket>>,
    /// R handler for requests no route matched.
    fallback: Option<Target>,
}

impl RouteTable {
    fn insert(&mut self, method: &str, path: &str, target: Target) -> crate::error::Result<()> {
        let method = Method::from_bytes(method.to_ascii_uppercase().as_bytes())
            .map_err(|_| Error::Server(format!("Invalid method `{method}`")))?;
        let (encoded, types) = encode_route(path)?;
        let route = Typed {
            value: target,
            types,
        };
        self.by_method
            .entry(method)
            .or_default()
            .insert(encoded.clone(), route)
            .map_err(|e| bad_route(path, &encoded, e))
    }

    pub fn socket(&self, path: &str) -> Option<(&Socket, Params)> {
        Typed::find(&self.sockets, &normalize_escapes(path))
    }

    pub fn lookup(&self, method: &Method, path: &str) -> Match {
        let path = &*normalize_escapes(path);
        let at = |method| {
            self.by_method
                .get(method)
                .and_then(|r| Typed::find(r, path))
        };
        let found =
            at(method).or_else(|| (method == Method::HEAD).then(|| at(&Method::GET)).flatten());
        if let Some((target, params)) = found {
            return Match::Found(target.clone(), params);
        }
        let mut allowed: Vec<Method> = self
            .by_method
            .iter()
            .filter(|(_, r)| Typed::find(r, path).is_some())
            .map(|(m, _)| m.clone())
            .collect();
        if !allowed.is_empty() {
            if allowed.contains(&Method::GET) && !allowed.contains(&Method::HEAD) {
                allowed.push(Method::HEAD);
            }
            allowed.sort_by(|a, b| a.as_str().cmp(b.as_str()));
            return Match::MethodNotAllowed(allowed);
        }
        match &self.fallback {
            Some(target) => Match::Found(target.clone(), Vec::new()),
            None => Match::NotFound,
        }
    }
}

fn bad_route(path: &str, encoded: &str, error: InsertError) -> Error {
    let why = match error {
        InsertError::Conflict { with } if with == encoded => {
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
pub fn normalize_escapes(path: &str) -> Cow<'_, str> {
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

/// A route's path in the form requests have, with its `{parameters}` kept, and
/// the types of those.
fn encode_route(path: &str) -> crate::error::Result<(String, Vec<ParamType>)> {
    let mut out = String::with_capacity(path.len());
    let mut types = Vec::new();
    let mut rest = path;
    while let Some(open) = rest.find('{') {
        let end = rest[open..].find('}').map_or(rest.len(), |i| open + i + 1);
        out.push_str(&encode_path(&rest[..open]));
        let param = &rest[open..end];
        let typed = param.strip_suffix('}').and_then(|p| p.split_once(':'));
        let ty = if let Some((name, ty)) = typed {
            out.push_str(name);
            out.push('}');
            ParamType::parse(ty)
                .ok_or_else(|| Error::Server(format!("Route `{path}`: unknown type `{ty}`")))?
        } else {
            out.push_str(param);
            ParamType::Chr
        };
        types.push(ty);
        rest = &rest[end..];
    }
    out.push_str(&encode_path(rest));
    Ok((out, types))
}

/// Convert an argument of a tool like a path parameter. `NULL` if it isn't a
/// value of the type.
/// @noRd
#[extendr]
fn read_param(text: &str, r#type: &str) -> Robj {
    ParamType::parse(r#type)
        .and_then(|ty| ty.read(text.into()))
        .map_or_else(|| Robj::from(()), Robj::from)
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
    /// and query string, in at most `cache_max_bytes`. If `streams`, R reads the
    /// body in chunks.
    fn handler(
        &mut self,
        method: &str,
        path: &str,
        id: i32,
        #[extendr(default = "0")] cache_ttl: f64,
        #[extendr(default = "67108864")] cache_max_bytes: f64,
        #[extendr(default = "FALSE")] streams: bool,
    ) -> Result<()> {
        let cache = (cache_ttl > 0.0)
            .then(|| route_cache(long_time(cache_ttl), cache_max_bytes.max(0.0) as u64));
        let target = Target::R { id, cache, streams };
        Ok(self.table.insert(method, path, target)?)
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
        let (encoded, types) = encode_route(path)?;
        let route = Typed {
            value: Socket { id, gated, origins },
            types,
        };
        Ok(self
            .table
            .sockets
            .insert(encoded.clone(), route)
            .map_err(|e| bad_route(path, &encoded, e))?)
    }

    /// R handler number `id` answers requests no route matched.
    fn fallback(&mut self, id: i32, #[extendr(default = "FALSE")] streams: bool) {
        self.table.fallback = Some(Target::R {
            id,
            cache: None,
            streams,
        });
    }
}

extendr_module! {
    mod router;
    fn read_param;
    impl HttpRouter;
}
