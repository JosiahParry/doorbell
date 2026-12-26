use std::{
    convert::Infallible,
    future::Future,
    net::SocketAddr,
    sync::{Arc, Mutex},
    time::Duration,
};

use extendr_api::prelude::*;
use http_body_util::BodyExt;

use bytes::{Bytes, BytesMut};
use hyper::{
    body::Incoming,
    header::{HeaderName, HeaderValue, ACCEPT, AUTHORIZATION, ORIGIN, UPGRADE},
    http::{request::Parts, Extensions},
    server::conn::http1,
    HeaderMap, Method, Request, Response, StatusCode, Version,
};
use hyper_util::{rt::TokioIo, service::TowerToHyperService};
use tokio::{
    io::{AsyncRead, AsyncWrite},
    sync::{broadcast, oneshot},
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
    precompressed::accepts_gzip,
    queue::{self, Event},
    request::{DropGuard, Reply, RequestInner},
    response::{error_response, status_response, Body, ResponseSpec},
    router::{long_time, method_not_allowed, HttpRouter, Match, RouteTable, Target},
    runtime::{lock, runtime},
    sse,
    statics::{StaticConfig, StaticOptions, StaticPath, Statics},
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
        let cacheable = is_cacheable(&parts);
        match router.lookup(&parts.method, parts.uri.path()) {
            Match::Found(Target::Fixed(fixed), _) => return Ok(fixed.response(head, None, gzip)),
            Match::Found(Target::Channel { tx, .. }, _) => return Ok(subscribe(&tx)),
            Match::Found(Target::Pass { cache: Some(cache) }, _) if cacheable && !upgrade => {
                if let Some(hit) = cache.get(&cache_key(&parts)).await {
                    return Ok(hit.response(head, HIT, gzip));
                }
                if !head {
                    let inner = Arc::new(RequestInner::new(&parts, server.id, ctx.local, ctx.peer));
                    let resp = cached(&cache, &parts, gzip, || {
                        ask_app(inner.clone(), server.clone())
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
            Some(Reply::Proceed) => error_response(500, "no response from application"),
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
    // R strings can't hold a NUL.
    if parts.uri.path().contains("%00") || parts.uri.query().is_some_and(|q| q.contains("%00")) {
        return status_response(400);
    }
    let mut wants_socket = false;
    if let Some((socket, params)) = router.socket(parts.uri.path()) {
        if ws::is_upgrade(&parts.headers) {
            if !socket.allows(parts.headers.get(ORIGIN)) {
                return status_response(403);
            }
            let inner = Arc::new(RequestInner::new(
                &parts,
                ctx.server.id,
                ctx.local,
                ctx.peer,
            ));
            let mut guard = None;
            if socket.gated {
                if let Some(refusal) = ask_gate(socket.id, params.clone(), &inner).await {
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
    let (id, cache, params) = match router.lookup(&parts.method, parts.uri.path()) {
        Match::NotFound if wants_socket => {
            let mut resp = status_response(426);
            resp.headers_mut()
                .insert(UPGRADE, HeaderValue::from_static("websocket"));
            return resp;
        }
        Match::NotFound => return status_response(404),
        Match::MethodNotAllowed(allowed) => return method_not_allowed(&allowed),
        Match::Found(Target::Fixed(fixed), _) => {
            return fixed.response(parts.method == Method::HEAD, None, gzip)
        }
        Match::Found(Target::Channel { tx, gate }, params) => {
            if gate > 0 {
                let inner = Arc::new(RequestInner::new(
                    &parts,
                    ctx.server.id,
                    ctx.local,
                    ctx.peer,
                ));
                if let Some(refusal) = ask_gate(gate, params, &inner).await {
                    return refusal;
                }
            }
            return subscribe(&tx);
        }
        Match::Found(Target::R { id, cache }, params) => (id, cache, params),
        Match::Found(Target::Pass { .. }, _) => return status_response(404),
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
    let bytes = match read_body(body, &parts.headers, ctx.server.max_body).await {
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

/// A plain request to a path that only takes WebSocket connections.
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
    cors: Option<CorsLayer>,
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
        Ok(start_pipe(settings, name, mask)?)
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

#[cfg(unix)]
fn start_pipe(settings: Settings, name: &str, mask: i32) -> Result<HttpServer> {
    let rt = runtime()?;
    queue::events()?;
    // Replace a socket left by a previous run, but no other file and no socket
    // that a server still uses.
    use std::{
        os::unix::fs::{FileTypeExt, MetadataExt},
        path::Path,
    };
    if std::fs::symlink_metadata(name).is_ok_and(|m| m.file_type().is_socket()) {
        match std::os::unix::net::UnixStream::connect(name) {
            Err(e) if e.kind() == std::io::ErrorKind::ConnectionRefused => {
                std::fs::remove_file(name)?;
            }
            _ => {
                return Err(Error::Server(format!(
                    "Failed to create server: `{name}` is in use"
                )))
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
    let path = std::path::absolute(name)?;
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
        // A client that sent `Expect` waits for the answer before the body.
        if !headers.contains_key(hyper::header::EXPECT) {
            discard(body);
        }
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
                discard(body);
                return Err(status_response(413));
            }
            buf.extend_from_slice(&data);
        }
    }
    Ok(buf.freeze())
}
