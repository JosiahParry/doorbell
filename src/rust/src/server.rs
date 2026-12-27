use std::{
    convert::Infallible,
    future::Future,
    net::SocketAddr,
    path::{Component, Path, PathBuf},
    sync::{atomic::Ordering, Arc, Mutex, PoisonError, RwLock},
    time::{Duration, Instant, SystemTime},
};

use extendr_api::prelude::*;
use futures_util::stream::unfold;
use http_body_util::{BodyExt, StreamBody};

use bytes::{Bytes, BytesMut};
use hyper::{
    body::{Frame, Incoming},
    header::{
        HeaderName, HeaderValue, ACCEPT, ACCEPT_RANGES, ALLOW, AUTHORIZATION, CACHE_CONTROL,
        CONTENT_LENGTH, CONTENT_TYPE, EXPECT, IF_MODIFIED_SINCE, LAST_MODIFIED, ORIGIN, RANGE,
        SET_COOKIE, TRANSFER_ENCODING, UPGRADE, VARY,
    },
    http::{request::Parts, Extensions},
    server::conn::http1,
    HeaderMap, Method, Request, Response, StatusCode, Version,
};
use hyper_util::{rt::TokioIo, service::TowerToHyperService};
use tokio::{
    io::{AsyncRead, AsyncWrite},
    sync::{broadcast, mpsc, oneshot},
    time::{timeout_at, Instant as Deadline},
};
use tokio_util::sync::CancellationToken;
use tower::ServiceBuilder;
use tower_http::{
    compression::{
        predicate::{NotForContentType, Predicate, SizeAbove},
        CompressionLayer,
    },
    cors::{AllowHeaders, AllowMethods, AllowOrigin, CorsLayer, ExposeHeaders},
};

use crate::{
    cache::{CachedResponse, RouteCache, HIT, MISS},
    error::{Error, Result},
    filecache::{self, CachedFile, Entry, Found},
    precompressed::{accepts_gzip, gzip_headers, Gzipped},
    queue::{self, Event},
    request::{DropGuard, Reply, RequestInner},
    response::{empty, error_response, full, status_response, Body, ResponseSpec},
    router::{decode_params, long_time, normalize_escapes, HttpRouter, Match, RouteTable, Target},
    runtime::{lock, runtime},
    sse,
    statics::{
        decorate, matches_etag, serve_file, StaticConfig, StaticOptions, StaticPath, Statics,
        IGNORES_CASE,
    },
    stream::Streaming,
    ws::{self, WsTarget},
};

/// State shared by every connection of one server.
pub struct ServerShared {
    pub id: i32,
    pub statics: Statics,
    pub on_headers: bool,
    pub websockets: bool,
    pub gzip: bool,
    /// Largest request body accepted, in bytes; larger ones get 413.
    pub max_body: u64,
    pub router: Option<RouteTable>,
    /// The router sits in front of an httpuv-style app; unmatched requests
    /// go to the app instead of getting 404.
    pub app: bool,
    pub cors: Option<CorsLayer>,
    pub shutdown: CancellationToken,
}

/// Accepting fails while the process has no free file descriptors, so wait
/// before trying again.
const ACCEPT_RETRY: Duration = Duration::from_millis(50);

/// How long a client may keep sending a body that is too large.
const DISCARD_TIME: Duration = Duration::from_secs(10);

/// The most bytes that `next_chunk()` returns.
const CHUNK_SIZE: usize = 1024 * 1024;

/// How long a slow client may take to fill a chunk after its first bytes.
const CHUNK_TIME: Duration = Duration::from_millis(50);

struct ConnCtx {
    server: Arc<ServerShared>,
    local: Option<SocketAddr>,
    peer: Option<SocketAddr>,
}

/// Hand an event to R and wait for its reply.
async fn ask(ev: Event, req: &RequestInner) -> Option<Reply> {
    let (tx, rx) = oneshot::channel();
    *lock(&req.reply) = Some(tx);
    if !queue::send(ev) {
        return None;
    }
    rx.await.ok()
}

/// Let R handler `id` look at a request before its connection opens. Returns
/// the response if R refuses.
async fn ask_gate(
    id: i32,
    params: Vec<(String, String)>,
    inner: &Arc<RequestInner>,
) -> Option<Response<Body>> {
    let ev = Event::Route {
        server: inner.server,
        route: id,
        req: inner.clone(),
        params,
    };
    match ask(ev, inner).await {
        Some(Reply::Proceed) => None,
        Some(Reply::Respond(spec)) => Some(spec.into_response().await),
        None => Some(error_response(500, "request was dropped")),
    }
}

/// Run R handler `id` for a request and wait for its response.
async fn ask_route(
    id: i32,
    params: Vec<(String, String)>,
    inner: Arc<RequestInner>,
) -> Option<ResponseSpec> {
    let ev = Event::Route {
        server: inner.server,
        route: id,
        req: inner.clone(),
        params,
    };
    match ask(ev, &inner).await? {
        Reply::Respond(spec) => Some(spec),
        Reply::Proceed => Some(ResponseSpec::error(500, "no response from handler")),
    }
}

/// Serve a `GET` request from `cache`, calling `fetch` for the response on a
/// miss. Concurrent misses for the same URL share one call to R. A `HEAD`
/// request must not fill the cache, because an app may answer it without a body.
async fn cached<F, Fut>(cache: &RouteCache, parts: &Parts, gzip: bool, fetch: F) -> Response<Body>
where
    F: Fn() -> Fut,
    Fut: Future<Output = Option<ResponseSpec>>,
{
    let key = cache_key(parts);
    // A response that can't be cached is handed back through this slot, but
    // only to the request whose fetch produced it.
    let slot: Arc<Mutex<Option<ResponseSpec>>> = Arc::new(Mutex::new(None));
    let init = {
        let slot = slot.clone();
        let response = fetch();
        async move {
            let spec = response.await.ok_or(())?;
            // Only a 2xx that any client may receive.
            let copy = (200..300)
                .contains(&spec.status)
                .then(|| CachedResponse::fixed(&spec))
                .flatten()
                .map(|mut copy| {
                    // fiery adds its session cookie to every new client's response.
                    copy.headers.retain(|(n, v)| {
                        n != SET_COOKIE || !v.as_bytes().starts_with(b"fiery_id=")
                    });
                    copy
                })
                // A response that sets a cookie, forbids storing or varies by
                // request belongs to the client that asked for it.
                .filter(|copy| {
                    copy.headers.iter().all(|(name, value)| {
                        let value = String::from_utf8_lossy(value.as_bytes()).to_ascii_lowercase();
                        let mut tokens = value.split(',').map(str::trim);
                        match *name {
                            SET_COOKIE => false,
                            CACHE_CONTROL => {
                                !tokens.any(|t| matches!(t, "no-store" | "no-cache" | "private"))
                            }
                            VARY => tokens.all(|t| matches!(t, "accept" | "accept-encoding")),
                            _ => true,
                        }
                    })
                });
            match copy {
                Some(c) => Ok(Arc::new(c)),
                None => {
                    *lock(&slot) = Some(spec);
                    Err(())
                }
            }
        }
    };
    match cache.try_get_with(key, init).await {
        Ok(c) => c.response(false, MISS, gzip),
        Err(_) => {
            let own = lock(&slot).take();
            let spec = match own {
                Some(spec) => Some(spec),
                // Another request's fetch ran and its response was not
                // cacheable; fetch ours.
                None => fetch().await,
            };
            match spec {
                Some(spec) => spec.into_response().await,
                None => error_response(500, "request was dropped"),
            }
        }
    }
}

/// An event-stream response fed by a broadcast channel.
fn subscribe(tx: &broadcast::Sender<Bytes>) -> Response<Body> {
    let frames = unfold(tx.subscribe(), |mut rx| async move {
        match tokio::time::timeout(sse::KEEPALIVE, rx.recv()).await {
            Ok(Ok(bytes)) => Some((Ok(Frame::data(bytes)), rx)),
            Ok(Err(broadcast::error::RecvError::Lagged(n))) => {
                let note = sse::format_comment(&format!("dropped {n} events"));
                Some((Ok(Frame::data(note)), rx))
            }
            Ok(Err(broadcast::error::RecvError::Closed)) => None,
            Err(_) => Some((sse::keepalive_frame(), rx)),
        }
    });
    let body = BodyExt::boxed_unsync(StreamBody::new(frames));
    let mut resp = Response::new(body);
    for (name, value) in sse::SSE_HEADERS {
        resp.headers_mut()
            .insert(name, HeaderValue::from_static(value));
    }
    resp
}

fn route_table(x: &Robj) -> Result<Option<RouteTable>> {
    if x.is_null() {
        return Ok(None);
    }
    let router = <&HttpRouter>::try_from(x)?;
    Ok(Some(router.table.clone()))
}

/// Cross-origin rules from R: `NULL`, or a list of character vectors where
/// `"*"` means anything (see `allow_cors()`).
fn cors_layer(x: &Robj) -> Result<Option<CorsLayer>> {
    if x.is_null() {
        return Ok(None);
    }
    let field = |name: &str| x.dollar(name).unwrap_or_else(|_| ().into());
    let texts = |name: &str| -> Vec<String> {
        field(name)
            .as_str_vector()
            .unwrap_or_default()
            .iter()
            .map(|s| s.to_string())
            .collect()
    };
    let is_any = |v: &[String]| v.iter().any(|s| s == "*");
    let bad = |what: &str, value: &str| Error::Server(format!("invalid {what} `{value}`"));

    let origins = texts("origins");
    let origin = if is_any(&origins) {
        AllowOrigin::any()
    } else {
        let list = origins
            .iter()
            .map(|o| HeaderValue::from_str(o).map_err(|_| bad("origin", o)))
            .collect::<Result<Vec<_>>>()?;
        AllowOrigin::list(list)
    };
    let methods = texts("methods");
    let methods = if is_any(&methods) {
        AllowMethods::mirror_request()
    } else {
        let list = methods
            .iter()
            .map(|m| Method::from_bytes(m.as_bytes()).map_err(|_| bad("method", m)))
            .collect::<Result<Vec<_>>>()?;
        AllowMethods::list(list)
    };
    let header_names = |names: &[String]| {
        names
            .iter()
            .map(|h| HeaderName::from_bytes(h.as_bytes()).map_err(|_| bad("header", h)))
            .collect::<Result<Vec<_>>>()
    };
    let headers = texts("headers");
    let headers = if is_any(&headers) {
        AllowHeaders::mirror_request()
    } else {
        AllowHeaders::list(header_names(&headers)?)
    };
    let max_age = field("max_age").as_real().unwrap_or(0.0);
    Ok(Some(
        CorsLayer::new()
            .allow_origin(origin)
            .allow_methods(methods)
            .allow_headers(headers)
            .expose_headers(ExposeHeaders::list(header_names(&texts("expose"))?))
            .allow_credentials(bool::try_from(field("credentials")).unwrap_or(false))
            .max_age(long_time(max_age)),
    ))
}

fn serve_connection<S>(io: S, ctx: ConnCtx)
where
    S: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    let shutdown = ctx.server.shutdown.clone();
    let gzip = ctx.server.gzip;
    let cors = ctx.server.cors.clone();
    let ctx = Arc::new(ctx);
    tokio::spawn(async move {
        let compress_when = SizeAbove::new(1024)
            .and(NotForContentType::IMAGES)
            .and(NotForContentType::SSE)
            .and(NotForContentType::GRPC)
            .and(
                move |_: StatusCode, _: Version, _: &HeaderMap, ext: &Extensions| {
                    gzip && ext.get::<Streaming>().is_none()
                },
            );
        let svc = ServiceBuilder::new()
            .option_layer(cors)
            .layer(CompressionLayer::new().compress_when(compress_when))
            .service_fn(move |req: Request<Incoming>| {
                let ctx = ctx.clone();
                async move {
                    let server = &ctx.server;
                    let (parts, body) = req.into_parts();
                    let gzip = server.gzip && accepts_gzip(&parts.headers);

                    let statics = server
                        .statics
                        .0
                        .read()
                        .unwrap_or_else(PoisonError::into_inner)
                        .clone();
                    // Try to answer from a static path. `None` means the request belongs to R.
                    if !statics.paths.is_empty() && !ws::is_upgrade(&parts.headers) {
                        let answer = async {
                            let decoded = percent_encoding::percent_decode_str(parts.uri.path())
                                .decode_utf8_lossy();
                            // The path without empty and `.` segments, so that every spelling of a path
                            // finds the same static path. `None` if it has a `..` segment.
                            let path = if decoded.split('/').any(|segment| segment == "..") {
                                None
                            } else {
                                let mut out = String::with_capacity(decoded.len());
                                for segment in
                                    decoded.split('/').filter(|s| !matches!(*s, "" | "."))
                                {
                                    out.push('/');
                                    out.push_str(segment);
                                }
                                if out.is_empty() {
                                    out.push('/');
                                }
                                Some(out)
                            };

                            // Find the static path with the longest URL prefix (on `/` boundaries).
                            let url_path = path.as_deref().unwrap_or(&decoded);
                            if url_path.is_empty() || url_path.contains('\\') {
                                return None;
                            }
                            let trimmed = if url_path.len() > 1 {
                                url_path.strip_suffix('/').unwrap_or(url_path)
                            } else {
                                url_path
                            };
                            let mut prefix = trimmed;
                            let mut rest = "";
                            let sp = loop {
                                let key = if prefix.is_empty() { "/" } else { prefix };
                                let found = statics.paths.get(key).or_else(|| {
                                    // An excluded or validated path that is `key` in another case. The
                                    // file system would find the files behind it.
                                    if !IGNORES_CASE {
                                        return None;
                                    }
                                    statics
                                        .paths
                                        .iter()
                                        .find(|(path, sp)| {
                                            let is_guard = sp.options.exclude == Some(true)
                                                || matches!(sp.options.validation, Some(Some(_)));
                                            is_guard && path.to_lowercase() == key.to_lowercase()
                                        })
                                        .map(|(_, sp)| sp)
                                });
                                if let Some(sp) = found {
                                    break sp;
                                }
                                if prefix.is_empty() {
                                    return None;
                                }
                                let idx = prefix.rfind('/')?;
                                rest = &trimmed[idx + 1..];
                                prefix = &prefix[..idx];
                            };
                            let (own, d) = (&sp.options, &statics.defaults);
                            let o = &StaticOptions {
                                indexhtml: own.indexhtml.or(d.indexhtml),
                                fallthrough: own.fallthrough.or(d.fallthrough),
                                html_charset: own
                                    .html_charset
                                    .clone()
                                    .or_else(|| d.html_charset.clone()),
                                headers: own.headers.clone().or_else(|| d.headers.clone()),
                                validation: own.validation.clone().or_else(|| d.validation.clone()),
                                exclude: own.exclude.or(d.exclude),
                            };
                            if o.exclude == Some(true) {
                                return None;
                            }
                            let fallthrough = o.fallthrough == Some(true);

                            if let Some(Some((name, expected))) = &o.validation {
                                let ok = parts.headers.get(name.as_str()).is_some_and(|v| {
                                    constant_time_eq::constant_time_eq(
                                        v.as_bytes(),
                                        expected.as_bytes(),
                                    )
                                });
                                if !ok {
                                    return Some(status_response(403));
                                }
                            }
                            if parts.method != Method::GET && parts.method != Method::HEAD {
                                return (!fallthrough).then(|| status_response(400));
                            }
                            let has_body = parts
                                .headers
                                .get(CONTENT_LENGTH)
                                .is_some_and(|v| v.as_bytes() != b"0")
                                || parts.headers.contains_key(TRANSFER_ENCODING);
                            if has_body || path.is_none() {
                                return (!fallthrough).then(|| status_response(400));
                            }

                            // The file for the path, or its `index.html`.
                            let indexhtml = o.indexhtml == Some(true);
                            let found = async {
                                // Pushing an absolute path would replace `sp.dir`.
                                let inside = Path::new(rest).components().all(|c| {
                                    let Component::Normal(name) = c else {
                                        return false;
                                    };
                                    // Windows ignores a final dot or space, and reads `file::$DATA` as `file`.
                                    let name = name.to_string_lossy();
                                    !(cfg!(windows)
                                        && (name.ends_with(['.', ' ']) || name.contains(':')))
                                });
                                if !inside {
                                    return None;
                                }
                                let path = if rest.is_empty() {
                                    sp.dir.clone()
                                } else {
                                    sp.dir.join(rest)
                                };
                                let key = filecache::Key { path, indexhtml };
                                let c = &*filecache::CACHE;

                                let existing = c
                                    .entries
                                    .read()
                                    .unwrap_or_else(std::sync::PoisonError::into_inner)
                                    .get(&key)
                                    .cloned();
                                if let Some(e) = &existing {
                                    let mut checked = lock(&e.checked);
                                    if checked.elapsed() < filecache::REVALIDATE {
                                        return Some(filecache::found(e));
                                    }
                                    *checked = Instant::now();
                                }

                                let resolved = async {
                                    let meta = tokio::fs::metadata(&key.path).await.ok()?;
                                    if meta.is_file() {
                                        return Some((key.path.clone(), meta));
                                    }
                                    if meta.is_dir() && indexhtml {
                                        let index = key.path.join("index.html");
                                        let meta = tokio::fs::metadata(&index).await.ok()?;
                                        return meta.is_file().then_some((index, meta));
                                    }
                                    None
                                }
                                .await;
                                let Some((path, meta)) = resolved else {
                                    let old = c
                                        .entries
                                        .write()
                                        .unwrap_or_else(std::sync::PoisonError::into_inner)
                                        .remove(&key);
                                    if let Some(old) = old {
                                        c.release(&old);
                                    }
                                    return None;
                                };
                                let len = meta.len();
                                let mtime = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                                if let Some(e) = &existing {
                                    if e.path == path && e.len == len && e.mtime == mtime {
                                        return Some(filecache::found(e));
                                    }
                                }

                                let file = async {
                                    if len > filecache::MAX_FILE {
                                        return None;
                                    }
                                    let n = len as usize;
                                    if c.total.fetch_add(n, Ordering::AcqRel) + n
                                        > filecache::MAX_TOTAL
                                    {
                                        c.total.fetch_sub(n, Ordering::AcqRel);
                                        return None;
                                    }
                                    let Ok(bytes) = tokio::fs::read(&path).await else {
                                        c.total.fetch_sub(n, Ordering::AcqRel);
                                        return None;
                                    };
                                    Some(Arc::new(CachedFile {
                                        path: path.clone(),
                                        bytes: Bytes::from(bytes),
                                        content_type: filecache::media_type(&path),
                                        last_modified: filecache::http_date(mtime),
                                        mtime,
                                        gzipped: Gzipped::default(),
                                    }))
                                }
                                .await;
                                let entry = Arc::new(Entry {
                                    path,
                                    len,
                                    mtime,
                                    file,
                                    checked: Mutex::new(Instant::now()),
                                });
                                let result = filecache::found(&entry);
                                let old = c
                                    .entries
                                    .write()
                                    .unwrap_or_else(std::sync::PoisonError::into_inner)
                                    .insert(key, entry);
                                if let Some(old) = old {
                                    c.release(&old);
                                }
                                Some(result)
                            }
                            .await;
                            match found {
                                Some(Found::Cached(f)) if !parts.headers.contains_key(RANGE) => {
                                    // Answer from memory. Range requests never get here.
                                    let not_modified = matches_etag(&parts.headers, o)
                                        .unwrap_or_else(|| {
                                            parts
                                                .headers
                                                .get(IF_MODIFIED_SINCE)
                                                .and_then(|v| v.to_str().ok())
                                                .and_then(|s| httpdate::parse_http_date(s).ok())
                                                // HTTP dates have whole-second precision.
                                                .is_some_and(|since| {
                                                    match f.mtime.duration_since(since) {
                                                        Ok(newer) => newer < Duration::from_secs(1),
                                                        Err(_) => true,
                                                    }
                                                })
                                        });

                                    let mut resp = Response::new(empty());
                                    let h = resp.headers_mut();
                                    if let Some(date) = &f.last_modified {
                                        h.insert(LAST_MODIFIED, date.clone());
                                    }
                                    if not_modified {
                                        *resp.status_mut() = StatusCode::NOT_MODIFIED;
                                    } else {
                                        let gz = if gzip {
                                            f.gzipped.get(&f.bytes, Some(f.content_type))
                                        } else {
                                            None
                                        };
                                        let bytes = gz.unwrap_or(&f.bytes);
                                        h.insert(
                                            CONTENT_TYPE,
                                            HeaderValue::from_static(f.content_type),
                                        );
                                        h.insert(ACCEPT_RANGES, HeaderValue::from_static("bytes"));
                                        h.insert(CONTENT_LENGTH, HeaderValue::from(bytes.len()));
                                        if gz.is_some() {
                                            gzip_headers(h);
                                        }
                                        if parts.method != Method::HEAD {
                                            *resp.body_mut() = full(bytes.clone());
                                        }
                                    }
                                    Some(decorate(resp, o))
                                }
                                Some(Found::Cached(f)) => {
                                    Some(serve_file(&f.path, o, &parts).await)
                                }
                                Some(Found::OnDisk(path)) => {
                                    Some(serve_file(&path, o, &parts).await)
                                }
                                None if fallthrough => None,
                                None => Some(status_response(404)),
                            }
                        }
                        .await;
                        if let Some(resp) = answer {
                            return Ok(resp);
                        }
                    }

                    let upgrade = server.websockets && ws::is_upgrade(&parts.headers);

                    if let Some(router) = &server.router {
                        if !server.app {
                            // Only R-handled routes reach R.
                            return Ok(async {
                                // R strings can't hold a NUL.
                                if parts.uri.path().contains("%00")
                                    || parts.uri.query().is_some_and(|q| q.contains("%00"))
                                {
                                    return status_response(400);
                                }
                                let mut wants_socket = false;
                                let path = normalize_escapes(parts.uri.path());
                                if let Ok(m) = router.sockets.at(&path) {
                                    let socket = m.value;
                                    if ws::is_upgrade(&parts.headers) {
                                        // Browsers always send `Origin`, and other clients can send anything.
                                        let allowed = socket.origins.is_empty()
                                            || parts.headers.get(ORIGIN).is_none_or(|o| {
                                                socket
                                                    .origins
                                                    .iter()
                                                    .any(|a| a.as_bytes() == o.as_bytes())
                                            });
                                        if !allowed {
                                            return status_response(403);
                                        }
                                        let inner = Arc::new(RequestInner::new(
                                            &parts,
                                            ctx.server.id,
                                            ctx.local,
                                            ctx.peer,
                                        ));
                                        let params = decode_params(&m.params);
                                        let mut guard = None;
                                        if socket.gated {
                                            if let Some(refusal) =
                                                ask_gate(socket.id, params.clone(), &inner).await
                                            {
                                                return refusal;
                                            }
                                            guard = Some(DropGuard::new(&inner));
                                        }
                                        let target = WsTarget {
                                            route: socket.id,
                                            params,
                                            guard,
                                        };
                                        let req = Request::from_parts(parts, body);
                                        return ws::upgrade(req, inner, ctx.server.clone(), target);
                                    }
                                    wants_socket = true;
                                }
                                let (id, cache, streams, params) = match router
                                    .lookup(&parts.method, parts.uri.path())
                                {
                                    Match::NotFound if wants_socket => {
                                        let mut resp = status_response(426);
                                        resp.headers_mut()
                                            .insert(UPGRADE, HeaderValue::from_static("websocket"));
                                        return resp;
                                    }
                                    Match::NotFound => return status_response(404),
                                    Match::MethodNotAllowed(allowed) => {
                                        let mut resp = status_response(405);
                                        let list = allowed
                                            .iter()
                                            .map(Method::as_str)
                                            .collect::<Vec<_>>()
                                            .join(", ");
                                        if let Ok(v) = HeaderValue::from_str(&list) {
                                            resp.headers_mut().insert(ALLOW, v);
                                        }
                                        return resp;
                                    }
                                    Match::Found(Target::Fixed(fixed), _) => {
                                        return fixed.response(
                                            parts.method == Method::HEAD,
                                            None,
                                            gzip,
                                        )
                                    }
                                    Match::Found(Target::Channel { tx, gate }, params) => {
                                        if gate > 0 {
                                            let inner = Arc::new(RequestInner::new(
                                                &parts,
                                                ctx.server.id,
                                                ctx.local,
                                                ctx.peer,
                                            ));
                                            if let Some(refusal) =
                                                ask_gate(gate, params, &inner).await
                                            {
                                                return refusal;
                                            }
                                        }
                                        return subscribe(&tx);
                                    }
                                    Match::Found(Target::R { id, cache, streams }, params) => {
                                        (id, cache, streams, params)
                                    }
                                    Match::Found(Target::Pass { .. }, _) => {
                                        return status_response(404)
                                    }
                                };
                                let head = parts.method == Method::HEAD;
                                let cacheable = is_cacheable(&parts);
                                // Cache hits skip building the request entirely.
                                if let (Some(c), true) = (&cache, cacheable) {
                                    if let Some(hit) = c.get(&cache_key(&parts)).await {
                                        return hit.response(head, HIT, gzip);
                                    }
                                }
                                let inner = Arc::new(RequestInner::new(
                                    &parts,
                                    ctx.server.id,
                                    ctx.local,
                                    ctx.peer,
                                ));
                                if streams {
                                    let limit = ctx.server.max_body;
                                    let mut body = body;
                                    let mut started = false;
                                    let resp = if declared_length(&parts.headers) > limit {
                                        status_response(413)
                                    } else {
                                        let (tx, mut pulls) = mpsc::unbounded_channel();
                                        *lock(&inner.pulls) = Some(tx);
                                        // Reads only what R asks for, and ends only with an error.
                                        let feed = async {
                                            let mut buf = BytesMut::new();
                                            let mut total = 0;
                                            let mut ended = false;
                                            while let Some(mut pull) = pulls.recv().await {
                                                started = true;
                                                let mut deadline = None;
                                                while !ended && buf.len() < CHUNK_SIZE {
                                                    if deadline.is_none() && !buf.is_empty() {
                                                        deadline =
                                                            Some(Deadline::now() + CHUNK_TIME);
                                                    }
                                                    let frame = match deadline {
                                                        None => body.frame().await,
                                                        Some(at) => {
                                                            match timeout_at(at, body.frame()).await
                                                            {
                                                                Ok(frame) => frame,
                                                                Err(_) => break,
                                                            }
                                                        }
                                                    };
                                                    match frame {
                                                        None => ended = true,
                                                        Some(Err(_)) => return 400,
                                                        Some(Ok(frame)) => {
                                                            if let Ok(data) = frame.into_data() {
                                                                total += data.len() as u64;
                                                                if total > limit {
                                                                    return 413;
                                                                }
                                                                buf.extend_from_slice(&data);
                                                            }
                                                        }
                                                    }
                                                }
                                                let n = buf.len().min(CHUNK_SIZE);
                                                pull.chunk = Some(buf.split_to(n).freeze());
                                            }
                                            // R can't ask any more, but its response is on the way.
                                            std::future::pending().await
                                        };
                                        tokio::select! {
                                            spec = ask_route(id, params, inner) => match spec {
                                                Some(spec) => spec.into_response().await,
                                                None => error_response(500, "request was dropped"),
                                            },
                                            status = feed => status_response(status),
                                        }
                                    };
                                    // A client that sent `Expect` waits for the answer before
                                    // the body.
                                    if started || !parts.headers.contains_key(EXPECT) {
                                        discard(body);
                                    }
                                    return resp;
                                }
                                let bytes = match read_body(
                                    body,
                                    &parts.headers,
                                    ctx.server.max_body,
                                )
                                .await
                                {
                                    Ok(b) => b,
                                    Err(resp) => return resp,
                                };
                                inner.set_body(bytes);

                                match cache {
                                    Some(cache) if cacheable && !head => {
                                        cached(&cache, &parts, gzip, || {
                                            ask_route(id, params.clone(), inner.clone())
                                        })
                                        .await
                                    }
                                    _ => match ask_route(id, params, inner).await {
                                        Some(spec) => spec.into_response().await,
                                        None => error_response(500, "request was dropped"),
                                    },
                                }
                            }
                            .await);
                        }
                        // In front of an app: answer what Rust can, pass the rest along.
                        let head = parts.method == Method::HEAD;
                        let cacheable = is_cacheable(&parts);
                        match router.lookup(&parts.method, parts.uri.path()) {
                            Match::Found(Target::Fixed(fixed), _) => {
                                return Ok(fixed.response(head, None, gzip))
                            }
                            Match::Found(Target::Channel { tx, .. }, _) => {
                                return Ok(subscribe(&tx))
                            }
                            Match::Found(Target::Pass { cache: Some(cache) }, _)
                                if cacheable && !upgrade =>
                            {
                                if let Some(hit) = cache.get(&cache_key(&parts)).await {
                                    return Ok(hit.response(head, HIT, gzip));
                                }
                                if !head {
                                    let inner = Arc::new(RequestInner::new(
                                        &parts, server.id, ctx.local, ctx.peer,
                                    ));
                                    let resp = cached(&cache, &parts, gzip, || {
                                        let (inner, server) = (inner.clone(), server.clone());
                                        async move {
                                            let ev = if server.on_headers {
                                                Event::Full {
                                                    server: server.id,
                                                    req: inner.clone(),
                                                }
                                            } else {
                                                Event::Request {
                                                    server: server.id,
                                                    req: inner.clone(),
                                                }
                                            };
                                            match ask(ev, &inner).await? {
                                                Reply::Respond(spec) => Some(spec),
                                                Reply::Proceed => Some(ResponseSpec::error(
                                                    500,
                                                    "no response from application",
                                                )),
                                            }
                                        }
                                    })
                                    .await;
                                    return Ok(resp);
                                }
                            }
                            _ => {}
                        }
                    }

                    let inner = Arc::new(RequestInner::new(
                        &parts,
                        ctx.server.id,
                        ctx.local,
                        ctx.peer,
                    ));

                    // Without a body there is nothing to wait for between the headers and
                    // the request, so R runs `onHeaders` and `call` in one trip.
                    if server.on_headers && !upgrade && !has_body(&parts.headers) {
                        inner.set_body(Bytes::new());
                        let ev = Event::Full {
                            server: server.id,
                            req: inner.clone(),
                        };
                        return Ok(match ask(ev, &inner).await {
                            Some(Reply::Respond(spec)) => spec.into_response().await,
                            Some(Reply::Proceed) => {
                                error_response(500, "no response from application")
                            }
                            None => error_response(500, "request was dropped"),
                        });
                    }

                    let mut guard = None;
                    if server.on_headers {
                        let ev = Event::Headers {
                            server: server.id,
                            req: inner.clone(),
                        };
                        match ask(ev, &inner).await {
                            Some(Reply::Respond(spec)) => return Ok(spec.into_response().await),
                            Some(Reply::Proceed) => guard = Some(DropGuard::new(&inner)),
                            None => return Ok(error_response(500, "request was dropped")),
                        }
                    }

                    if upgrade {
                        let req = Request::from_parts(parts, body);
                        let target = WsTarget {
                            route: 0,
                            params: Vec::new(),
                            guard,
                        };
                        return Ok(ws::upgrade(req, inner, server.clone(), target));
                    }

                    let bytes = match read_body(body, &parts.headers, server.max_body).await {
                        Ok(b) => b,
                        Err(resp) => return Ok(resp),
                    };
                    inner.set_body(bytes);
                    if let Some(guard) = guard {
                        guard.disarm();
                    }

                    let ev = Event::Request {
                        server: server.id,
                        req: inner.clone(),
                    };
                    Ok::<_, Infallible>(match ask(ev, &inner).await {
                        Some(Reply::Respond(spec)) => spec.into_response().await,
                        Some(Reply::Proceed) => error_response(500, "no response from application"),
                        None => error_response(500, "request was dropped"),
                    })
                }
            });
        let svc = TowerToHyperService::new(svc);
        let conn = http1::Builder::new()
            .keep_alive(true)
            .serve_connection(TokioIo::new(io), svc)
            .with_upgrades();
        tokio::select! {
            _ = conn => {}
            _ = shutdown.cancelled() => {}
        }
    });
}

/// A running server. Dropping it does not stop it; call `stop()`.
/// @noRd
#[extendr]
pub struct HttpServer {
    shared: Arc<ServerShared>,
    port: i32,
    stopped: Option<oneshot::Receiver<()>>,
}

fn build_statics(paths: &Robj, options: &Robj) -> Result<StaticConfig> {
    let mut cfg = StaticConfig {
        defaults: StaticOptions::from_robj(options)?,
        ..Default::default()
    };
    if let Ok(list) = List::try_from(paths) {
        for (url, sp) in list.iter() {
            if url.is_empty() {
                return Err(Error::StaticPath("all static paths must be named".into()));
            }
            // A `staticPath` object: `list(path = , options = )`.
            let sp = List::try_from(&sp)
                .map_err(|_| Error::StaticPath("expected a staticPath object".into()))?;
            let mut dir = None;
            let mut options = StaticOptions::default();
            for (name, v) in sp.iter() {
                match name {
                    "path" => dir = v.as_str().map(PathBuf::from),
                    "options" => options = StaticOptions::from_robj(&v)?,
                    _ => {}
                }
            }
            let dir = dir.ok_or_else(|| Error::StaticPath("staticPath needs a `path`".into()))?;
            if dir.as_os_str().is_empty() && options.exclude != Some(true) {
                return Err(Error::StaticPath("static path must not be empty".into()));
            }
            cfg.paths
                .insert(url.to_string(), StaticPath { dir, options });
        }
    }
    Ok(cfg)
}

struct Settings {
    id: i32,
    on_headers: bool,
    websockets: bool,
    gzip: bool,
    max_body: u64,
    router: Option<RouteTable>,
    app: bool,
    cors: Option<CorsLayer>,
    statics: StaticConfig,
}

impl Settings {
    fn into_shared(self) -> Arc<ServerShared> {
        Arc::new(ServerShared {
            id: self.id,
            statics: Statics(RwLock::new(Arc::new(self.statics))),
            on_headers: self.on_headers,
            websockets: self.websockets,
            gzip: self.gzip,
            max_body: self.max_body,
            router: self.router,
            app: self.app,
            cors: self.cors,
            shutdown: CancellationToken::new(),
        })
    }
}

#[extendr]
impl HttpServer {
    /// Bind a TCP listener and start serving.
    #[allow(clippy::too_many_arguments)]
    fn start_tcp(
        id: i32,
        host: &str,
        port: i32,
        on_headers: bool,
        websockets: bool,
        gzip: bool,
        static_paths: Robj,
        static_options: Robj,
        router: Robj,
        app: bool,
        max_body: f64,
        cors: Robj,
    ) -> extendr_api::Result<HttpServer> {
        let settings = Settings {
            id,
            on_headers,
            websockets,
            gzip,
            statics: build_statics(&static_paths, &static_options)?,
            router: route_table(&router)?,
            app,
            max_body: body_limit(max_body),
            cors: cors_layer(&cors)?,
        };
        let rt = runtime().map_err(Error::from)?;
        queue::events().map_err(Error::from)?;
        let port_u16 =
            u16::try_from(port).map_err(|_| Error::Server(format!("invalid port {port}")))?;
        let listener = rt
            .block_on(tokio::net::TcpListener::bind((host, port_u16)))
            .map_err(|e| Error::Server(format!("Failed to create server: {e}")))?;
        let local = listener.local_addr().map_err(Error::from)?;
        let shared = settings.into_shared();
        let (done_tx, done_rx) = oneshot::channel();
        let s = shared.clone();
        rt.spawn(async move {
        loop {
            tokio::select! {
                _ = s.shutdown.cancelled() => break,
                accepted = listener.accept() => {
                    let Ok((stream, peer)) = accepted else {
                        tokio::time::sleep(ACCEPT_RETRY).await;
                        continue;
                    };
                    let _ = stream.set_nodelay(true);
                    let local = stream.local_addr().ok();
                    serve_connection(stream, ConnCtx { server: s.clone(), local, peer: Some(peer) });
                }
            }
        }
        drop(listener);
        let _ = done_tx.send(());
    });
        Ok(HttpServer {
            shared,
            port: i32::from(local.port()),
            stopped: Some(done_rx),
        })
    }

    /// Bind a Unix domain socket and start serving.
    #[allow(clippy::too_many_arguments)]
    fn start_pipe(
        id: i32,
        name: &str,
        mask: i32,
        on_headers: bool,
        websockets: bool,
        gzip: bool,
        static_paths: Robj,
        static_options: Robj,
        router: Robj,
        app: bool,
        max_body: f64,
        cors: Robj,
    ) -> extendr_api::Result<HttpServer> {
        let settings = Settings {
            id,
            on_headers,
            websockets,
            gzip,
            statics: build_statics(&static_paths, &static_options)?,
            router: route_table(&router)?,
            app,
            max_body: body_limit(max_body),
            cors: cors_layer(&cors)?,
        };
        #[cfg(unix)]
        {
            let rt = runtime().map_err(Error::from)?;
            queue::events().map_err(Error::from)?;
            // Replace a socket left by a previous run, but no other file and no socket
            // that a server still uses.
            use std::{
                os::unix::fs::{FileTypeExt, MetadataExt},
                path::Path,
            };
            if std::fs::symlink_metadata(name).is_ok_and(|m| m.file_type().is_socket()) {
                match std::os::unix::net::UnixStream::connect(name) {
                    Err(e) if e.kind() == std::io::ErrorKind::ConnectionRefused => {
                        std::fs::remove_file(name).map_err(Error::from)?;
                    }
                    _ => {
                        return Err(Error::Server(format!(
                            "Failed to create server: `{name}` is in use"
                        ))
                        .into())
                    }
                }
            }
            let inode = |path: &Path| {
                std::fs::symlink_metadata(path)
                    .map(|m| (m.dev(), m.ino()))
                    .ok()
            };
            let listener = {
                let _enter = rt.enter();
                let old = (mask >= 0).then(|| unsafe { libc::umask(mask as libc::mode_t) });
                let l = tokio::net::UnixListener::bind(name);
                if let Some(old) = old {
                    unsafe { libc::umask(old) };
                }
                l.map_err(|e| Error::Server(format!("Failed to create server: {e}")))?
            };
            let shared = settings.into_shared();
            let (done_tx, done_rx) = oneshot::channel();
            let s = shared.clone();
            // R may change its working directory before the server stops.
            let path = std::path::absolute(name).map_err(Error::from)?;
            let created = inode(&path);
            rt.spawn(async move {
        loop {
            tokio::select! {
                _ = s.shutdown.cancelled() => break,
                accepted = listener.accept() => {
                    let Ok((stream, _)) = accepted else {
                        tokio::time::sleep(ACCEPT_RETRY).await;
                        continue;
                    };
                    serve_connection(stream, ConnCtx { server: s.clone(), local: None, peer: None });
                }
            }
        }
        drop(listener);
        if inode(&path) == created {
            let _ = tokio::fs::remove_file(path).await;
        }
        let _ = done_tx.send(());
    });
            Ok(HttpServer {
                shared,
                port: 0,
                stopped: Some(done_rx),
            })
        }
        // A named pipe server (`\\.\pipe\name`). Each pipe instance serves one
        // client, so a fresh instance is created before each connection is handed
        // off. `mask` has no Windows equivalent and is ignored, as in httpuv.
        #[cfg(windows)]
        {
            let _ = mask;
            use tokio::net::windows::named_pipe::ServerOptions;

            let rt = runtime().map_err(Error::from)?;
            queue::events().map_err(Error::from)?;
            let create_err =
                |e: std::io::Error| Error::Server(format!("Failed to create server: {e}"));
            let mut pipe = {
                let _enter = rt.enter();
                ServerOptions::new()
                    .first_pipe_instance(true)
                    .create(name)
                    .map_err(create_err)?
            };
            let shared = settings.into_shared();
            let (done_tx, done_rx) = oneshot::channel();
            let s = shared.clone();
            let name = name.to_string();
            rt.spawn(async move {
        loop {
            tokio::select! {
                _ = s.shutdown.cancelled() => break,
                connected = pipe.connect() => {
                    let Ok(next) = ServerOptions::new().create(&name) else { break };
                    let client = std::mem::replace(&mut pipe, next);
                    if connected.is_ok() {
                        serve_connection(client, ConnCtx { server: s.clone(), local: None, peer: None });
                    }
                }
            }
        }
        drop(pipe);
        let _ = done_tx.send(());
    });
            Ok(HttpServer {
                shared,
                port: 0,
                stopped: Some(done_rx),
            })
        }
    }

    fn id(&self) -> i32 {
        self.shared.id
    }

    /// The bound port (useful when started on port 0).
    fn port(&self) -> i32 {
        self.port
    }

    /// Stop accepting, close every connection, and wait until the
    /// listening socket is released.
    fn stop(&mut self) {
        self.shared.shutdown.cancel();
        if let (Some(done), Ok(rt)) = (self.stopped.take(), runtime()) {
            rt.block_on(async {
                let _ = tokio::time::timeout(Duration::from_secs(5), done).await;
            });
        }
    }

    fn set_static_paths(&self, paths: Robj) -> extendr_api::Result<()> {
        let parsed = build_statics(&paths, &().into())?;
        self.shared
            .statics
            .modify(|cfg| cfg.paths.extend(parsed.paths));
        Ok(())
    }

    fn remove_static_paths(&self, paths: Vec<String>) {
        self.shared.statics.modify(|cfg| {
            for p in &paths {
                cfg.paths.remove(p);
            }
        });
    }

    fn set_static_options(&self, options: Robj) -> extendr_api::Result<()> {
        let opts = StaticOptions::from_robj(&options).map_err(extendr_api::Error::from)?;
        self.shared.statics.modify(|cfg| {
            // Overwrite the fields that are set in `opts`.
            let defaults = &mut cfg.defaults;
            if opts.indexhtml.is_some() {
                defaults.indexhtml = opts.indexhtml;
            }
            if opts.fallthrough.is_some() {
                defaults.fallthrough = opts.fallthrough;
            }
            if opts.html_charset.is_some() {
                defaults.html_charset = opts.html_charset.clone();
            }
            if opts.headers.is_some() {
                defaults.headers = opts.headers.clone();
            }
            if opts.validation.is_some() {
                defaults.validation = opts.validation.clone();
            }
            if opts.exclude.is_some() {
                defaults.exclude = opts.exclude;
            }
        });
        Ok(())
    }
}

extendr_module! {
    mod server;
    impl HttpServer;
}

/// Only requests that every client could make use a cache: the key doesn't
/// include credentials or a body.
fn is_cacheable(parts: &Parts) -> bool {
    (parts.method == Method::GET || parts.method == Method::HEAD)
        && !parts.headers.contains_key(AUTHORIZATION)
        && !has_body(&parts.headers)
}

/// Responses are cached per path, query string and `Accept` headers, which an
/// app may use to choose a format.
fn cache_key(parts: &Parts) -> String {
    let path = parts
        .uri
        .path_and_query()
        .map_or(parts.uri.path(), |pq| pq.as_str());
    let mut key = path.to_string();
    for accept in parts.headers.get_all(ACCEPT) {
        key.push(' ');
        key.extend(accept.as_bytes().escape_ascii().map(char::from));
    }
    key
}

/// Does the request declare a body?
fn has_body(headers: &HeaderMap) -> bool {
    headers.contains_key(hyper::header::TRANSFER_ENCODING)
        || headers
            .get(hyper::header::CONTENT_LENGTH)
            .is_some_and(|v| v.as_bytes() != b"0")
}

/// `max_body` from R: a positive finite number of bytes, or no limit.
fn body_limit(max_body: f64) -> u64 {
    if max_body.is_finite() && max_body > 0.0 {
        max_body as u64
    } else {
        u64::MAX
    }
}

/// Read the rest of a refused body. Many clients read the answer only after they
/// sent everything, and closing the connection first would lose it.
fn discard(mut body: Incoming) {
    tokio::spawn(tokio::time::timeout(DISCARD_TIME, async move {
        while let Some(Ok(_)) = body.frame().await {}
    }));
}

/// `Content-Length`, or 0 if the client doesn't send it.
fn declared_length(headers: &HeaderMap) -> u64 {
    headers
        .get(CONTENT_LENGTH)
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.parse().ok())
        .unwrap_or(0)
}

/// Read a request body into one buffer, sized from `Content-Length` when
/// the client sends it. A body over `limit` bytes is answered with 413.
async fn read_body(
    body: Incoming,
    headers: &HeaderMap,
    limit: u64,
) -> std::result::Result<Bytes, Response<Body>> {
    let declared = declared_length(headers);
    if declared > limit {
        // A client that sent `Expect` waits for the answer before the body.
        if !headers.contains_key(EXPECT) {
            discard(body);
        }
        return Err(status_response(413));
    }
    // Trust Content-Length for the first allocation only up to 64 MB.
    let capacity = declared.min(64 * 1024 * 1024) as usize;
    let mut buf = BytesMut::with_capacity(capacity);
    let mut body = body;
    while let Some(frame) = body.frame().await {
        let frame = frame.map_err(|_| status_response(400))?;
        if let Ok(data) = frame.into_data() {
            if (buf.len() + data.len()) as u64 > limit {
                discard(body);
                return Err(status_response(413));
            }
            buf.extend_from_slice(&data);
        }
    }
    Ok(buf.freeze())
}
