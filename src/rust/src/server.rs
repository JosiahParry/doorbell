use std::convert::Infallible;
use std::future::Future;
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use extendr_api::prelude::*;
use http_body_util::BodyExt;
use hyper::body::Incoming;

use hyper::server::conn::http1;

use bytes::{Bytes, BytesMut};
use hyper::header::HeaderValue;
use hyper::http::request::Parts;
use hyper::http::Extensions;
use hyper::{HeaderMap, Method, Request, Response, StatusCode, Version};
use hyper_util::rt::TokioIo;
use hyper_util::service::TowerToHyperService;
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::sync::{broadcast, oneshot};
use tokio_util::sync::CancellationToken;
use tower::ServiceBuilder;
use tower_http::compression::predicate::{NotForContentType, Predicate, SizeAbove};
use tower_http::compression::CompressionLayer;

use crate::cache::{CachedResponse, RouteCache};
use crate::error::{Error, Result};
use crate::precompressed::accepts_gzip;
use crate::queue::{self, Event};
use crate::request::{Reply, RequestInner};
use crate::response::{error_response, status_response, Body, ResponseSpec};
use crate::router::{method_not_allowed, HttpRouter, Match, RouteTable, Target};
use crate::runtime::{lock, runtime};
use crate::sse;
use crate::statics::{StaticConfig, StaticOptions, StaticPath, Statics};
use crate::stream::Streaming;
use crate::ws;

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
    pub shutdown: CancellationToken,
}

struct ConnCtx {
    server: Arc<ServerShared>,
    local: Option<SocketAddr>,
    peer: Option<SocketAddr>,
}

/// Hand an event to R and wait for its reply.
async fn ask(ev: Event, req: &RequestInner) -> Option<Reply> {
    let rx = req.expect_reply();
    if !queue::send(ev) {
        return None;
    }
    rx.await.ok()
}

async fn handle(
    req: Request<Incoming>,
    ctx: Arc<ConnCtx>,
) -> std::result::Result<Response<Body>, Infallible> {
    let server = &ctx.server;
    let (parts, body) = req.into_parts();
    let gzip = server.gzip && accepts_gzip(&parts.headers);

    let statics = server.statics.snapshot();
    if let Some(resp) = crate::statics::serve(&statics, &parts, gzip).await {
        return Ok(resp);
    }

    let upgrade = server.websockets && ws::is_upgrade(&parts.headers);

    if let Some(router) = &server.router {
        if !server.app {
            return Ok(routed(router, parts, body, &ctx).await);
        }
        // In front of an app: answer what Rust can, pass the rest along.
        let head = parts.method == Method::HEAD;
        let cacheable = parts.method == Method::GET || head;
        match router.lookup(&parts.method, parts.uri.path()) {
            Match::Found(Target::Fixed(fixed), _) => return Ok(fixed.response(head, gzip)),
            Match::Found(Target::Channel(tx), _) => return Ok(subscribe(&tx)),
            Match::Found(Target::Pass { cache: Some(cache) }, _) if cacheable && !upgrade => {
                if let Some(hit) = cache.get(&cache_key(&parts)).await {
                    return Ok(hit.response(head, true, gzip));
                }
                let inner = Arc::new(RequestInner::new(&parts, server.id, ctx.local, ctx.peer));
                inner.set_body(Bytes::new());
                let resp = cached(&cache, &parts, gzip, || {
                    ask_app(inner.clone(), server.clone())
                })
                .await;
                return Ok(resp);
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
            Some(Reply::Proceed) => error_response(500, "no response from application"),
            None => error_response(500, "request was dropped"),
        });
    }

    if server.on_headers {
        let ev = Event::Headers {
            server: server.id,
            req: inner.clone(),
        };
        match ask(ev, &inner).await {
            Some(Reply::Respond(spec)) => return Ok(spec.into_response().await),
            Some(Reply::Proceed) => {}
            None => return Ok(error_response(500, "request was dropped")),
        }
    }

    if upgrade {
        let req = Request::from_parts(parts, body);
        return Ok(ws::upgrade(req, inner, server.clone()));
    }

    let bytes = match read_body(body, &parts.headers, server.max_body).await {
        Ok(b) => b,
        Err(resp) => return Ok(resp),
    };
    inner.set_body(bytes);

    let ev = Event::Request {
        server: server.id,
        req: inner.clone(),
    };
    Ok(match ask(ev, &inner).await {
        Some(Reply::Respond(spec)) => spec.into_response().await,
        Some(Reply::Proceed) => error_response(500, "no response from application"),
        None => error_response(500, "request was dropped"),
    })
}

/// Serve a request through the route table. Only R-handled routes reach R.
async fn routed(
    router: &RouteTable,
    parts: Parts,
    body: Incoming,
    ctx: &ConnCtx,
) -> Response<Body> {
    let gzip = ctx.server.gzip && accepts_gzip(&parts.headers);
    let (id, cache, params) = match router.lookup(&parts.method, parts.uri.path()) {
        Match::NotFound => return status_response(404),
        Match::MethodNotAllowed(allowed) => return method_not_allowed(&allowed),
        Match::Found(Target::Fixed(fixed), _) => {
            return fixed.response(parts.method == Method::HEAD, gzip)
        }
        Match::Found(Target::Channel(tx), _) => return subscribe(&tx),
        Match::Found(Target::R { id, cache }, params) => (id, cache, params),
        Match::Found(Target::Pass { .. }, _) => return status_response(404),
    };
    let cacheable = parts.method == Method::GET || parts.method == Method::HEAD;
    // Cache hits skip building the request entirely.
    if let (Some(c), true) = (&cache, cacheable) {
        if let Some(hit) = c.get(&cache_key(&parts)).await {
            return hit.response(parts.method == Method::HEAD, true, gzip);
        }
    }
    let inner = Arc::new(RequestInner::new(
        &parts,
        ctx.server.id,
        ctx.local,
        ctx.peer,
    ));
    let bytes = match read_body(body, &parts.headers, ctx.server.max_body).await {
        Ok(b) => b,
        Err(resp) => return resp,
    };
    inner.set_body(bytes);

    match cache {
        Some(cache) if cacheable => {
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

/// Run an httpuv-style app on a bodyless request and wait for its response.
async fn ask_app(inner: Arc<RequestInner>, server: Arc<ServerShared>) -> Option<ResponseSpec> {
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
        Reply::Proceed => Some(ResponseSpec::error(500, "no response from application")),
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

/// Serve from `cache`, calling `fetch` for the response on a miss.
/// Concurrent misses for the same URL share one call to R.
async fn cached<F, Fut>(cache: &RouteCache, parts: &Parts, gzip: bool, fetch: F) -> Response<Body>
where
    F: Fn() -> Fut,
    Fut: Future<Output = Option<ResponseSpec>>,
{
    let head = parts.method == Method::HEAD;
    let key = cache_key(parts);
    if let Some(hit) = cache.get(&key).await {
        return hit.response(head, true, gzip);
    }

    // A response that can't be cached is handed back through this slot, but
    // only to the request whose fetch produced it.
    let slot: Arc<Mutex<Option<ResponseSpec>>> = Arc::new(Mutex::new(None));
    let init = {
        let slot = slot.clone();
        let response = fetch();
        async move {
            let spec = response.await.ok_or(())?;
            match CachedResponse::from_spec(&spec) {
                Some(c) => Ok(Arc::new(c)),
                None => {
                    *lock(&slot) = Some(spec);
                    Err(())
                }
            }
        }
    };
    match cache.try_get_with(key, init).await {
        Ok(c) => c.response(head, false, gzip),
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
    let mut resp = Response::new(sse::channel_body(tx.subscribe()));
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

fn serve_connection<S>(io: S, ctx: ConnCtx)
where
    S: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    let shutdown = ctx.server.shutdown.clone();
    let gzip = ctx.server.gzip;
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
            .layer(CompressionLayer::new().compress_when(compress_when))
            .service_fn(move |req| handle(req, ctx.clone()));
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
            cfg.paths
                .insert(url.to_string(), StaticPath::from_robj(&sp)?);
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
    statics: StaticConfig,
}

impl Settings {
    fn into_shared(self) -> Arc<ServerShared> {
        Arc::new(ServerShared {
            id: self.id,
            statics: Statics::new(self.statics),
            on_headers: self.on_headers,
            websockets: self.websockets,
            gzip: self.gzip,
            max_body: self.max_body,
            router: self.router,
            app: self.app,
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
        };
        Ok(start_tcp(settings, host, port)?)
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
        };
        Ok(start_pipe(settings, name, mask)?)
    }

    fn id(&self) -> i32 {
        self.shared.id
    }

    /// The bound port (useful when started on port 0).
    fn port(&self) -> i32 {
        self.port
    }

    fn is_running(&self) -> bool {
        !self.shared.shutdown.is_cancelled()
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
        self.shared.statics.modify(|cfg| cfg.defaults.update(&opts));
        Ok(())
    }
}

fn start_tcp(settings: Settings, host: &str, port: i32) -> Result<HttpServer> {
    let rt = runtime()?;
    queue::events()?;
    let port_u16 =
        u16::try_from(port).map_err(|_| Error::Server(format!("invalid port {port}")))?;
    let listener = rt
        .block_on(tokio::net::TcpListener::bind((host, port_u16)))
        .map_err(|e| Error::Server(format!("Failed to create server: {e}")))?;
    let local = listener.local_addr()?;
    let shared = settings.into_shared();
    let (done_tx, done_rx) = oneshot::channel();
    let s = shared.clone();
    rt.spawn(async move {
        loop {
            tokio::select! {
                _ = s.shutdown.cancelled() => break,
                accepted = listener.accept() => {
                    let Ok((stream, peer)) = accepted else { continue };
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

#[cfg(unix)]
fn start_pipe(settings: Settings, name: &str, mask: i32) -> Result<HttpServer> {
    let rt = runtime()?;
    queue::events()?;
    let _ = std::fs::remove_file(name);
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
    let path = name.to_string();
    rt.spawn(async move {
        loop {
            tokio::select! {
                _ = s.shutdown.cancelled() => break,
                accepted = listener.accept() => {
                    let Ok((stream, _)) = accepted else { continue };
                    serve_connection(stream, ConnCtx { server: s.clone(), local: None, peer: None });
                }
            }
        }
        drop(listener);
        let _ = tokio::fs::remove_file(path).await;
        let _ = done_tx.send(());
    });
    Ok(HttpServer {
        shared,
        port: 0,
        stopped: Some(done_rx),
    })
}

/// A named pipe server (`\\.\pipe\name`). Each pipe instance serves one
/// client, so a fresh instance is created before each connection is handed
/// off. `mask` has no Windows equivalent and is ignored, as in httpuv.
#[cfg(windows)]
fn start_pipe(settings: Settings, name: &str, _mask: i32) -> Result<HttpServer> {
    use tokio::net::windows::named_pipe::ServerOptions;

    let rt = runtime()?;
    queue::events()?;
    let create_err = |e: std::io::Error| Error::Server(format!("Failed to create server: {e}"));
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

extendr_module! {
    mod server;
    impl HttpServer;
}

/// Responses are cached per path and query string.
fn cache_key(parts: &Parts) -> String {
    parts.uri.path_and_query().map_or_else(
        || parts.uri.path().to_string(),
        |pq| pq.as_str().to_string(),
    )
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

/// Read a request body into one buffer, sized from `Content-Length` when
/// the client sends it. A body over `limit` bytes is answered with 413.
async fn read_body(
    body: Incoming,
    headers: &HeaderMap,
    limit: u64,
) -> std::result::Result<Bytes, Response<Body>> {
    let declared = headers
        .get(hyper::header::CONTENT_LENGTH)
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.parse::<u64>().ok());
    if declared.is_some_and(|n| n > limit) {
        return Err(status_response(413));
    }
    // Trust Content-Length for the first allocation only up to 64 MB.
    let capacity = declared.unwrap_or(0).min(64 * 1024 * 1024) as usize;
    let mut buf = BytesMut::with_capacity(capacity);
    let mut body = body;
    while let Some(frame) = body.frame().await {
        let frame = frame.map_err(|_| status_response(400))?;
        if let Ok(data) = frame.into_data() {
            if (buf.len() + data.len()) as u64 > limit {
                return Err(status_response(413));
            }
            buf.extend_from_slice(&data);
        }
    }
    Ok(buf.freeze())
}
