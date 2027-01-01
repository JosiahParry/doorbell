use std::{
    sync::{
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
        Arc,
    },
    time::Duration,
};

use bytes::Bytes;
use extendr_api::prelude::*;
use futures_util::{SinkExt, StreamExt};
use hyper::{
    body::Incoming,
    header::{
        HeaderValue, CONNECTION, SEC_WEBSOCKET_ACCEPT, SEC_WEBSOCKET_KEY, SEC_WEBSOCKET_VERSION,
        UPGRADE,
    },
    HeaderMap, Method, Request, Response, StatusCode,
};
use hyper_util::rt::TokioIo;
use tokio::{
    sync::mpsc,
    time::{Instant, MissedTickBehavior},
};
use tokio_tungstenite::{
    tungstenite::{
        handshake::derive_accept_key,
        protocol::{frame::coding::CloseCode, CloseFrame, Role, WebSocketConfig},
        Error as WsError, Message,
    },
    WebSocketStream,
};

use crate::{
    queue::{send, Event, WsPayload},
    request::{DropGuard, RequestInner},
    response::{empty, status_response, Body},
    router::Params,
    server::ServerShared,
};

static NEXT_CONN: AtomicU64 = AtomicU64::new(1);

/// A close frame holds 125 bytes, and the code takes two.
const MAX_REASON: usize = 123;

/// How long a client may take to read the last frame.
const CLOSE_TIMEOUT: Duration = Duration::from_secs(1);

/// The only version of the protocol.
const VERSION: HeaderValue = HeaderValue::from_static("13");

/// Proxies close connections that stay silent for a minute or so.
const PING_EVERY: Duration = Duration::from_secs(20);

/// One open WebSocket connection. R holds it through [`WsHandle`] and
/// writes to it via the outgoing channel; the socket itself lives in a
/// tokio task.
pub struct WsConn {
    pub id: u64,
    tx: mpsc::UnboundedSender<Message>,
    closed: AtomicBool,
    buffered: AtomicUsize,
}

impl WsConn {
    fn push(&self, m: Message) -> bool {
        if self.closed.load(Ordering::Acquire) {
            return false;
        }
        self.buffered.fetch_add(m.len(), Ordering::Relaxed);
        self.tx.send(m).is_ok()
    }
}

pub fn is_upgrade(headers: &HeaderMap) -> bool {
    let has_token = |name, token: &str| {
        headers.get_all(name).iter().any(|v| {
            v.to_str()
                .map(|s| s.split(',').any(|t| t.trim().eq_ignore_ascii_case(token)))
                .unwrap_or(false)
        })
    };
    has_token(UPGRADE, "websocket")
        && has_token(CONNECTION, "upgrade")
        && headers.contains_key(SEC_WEBSOCKET_KEY)
}

/// Where R takes a new connection.
pub struct WsTarget {
    /// R handler number, or 0 for an httpuv-style app.
    pub route: i32,
    pub params: Params,
    pub guard: Option<DropGuard>,
}

/// Answer the handshake and hand the upgraded socket to a new task.
pub fn upgrade(
    mut req: Request<Incoming>,
    inner: Arc<RequestInner>,
    server: Arc<ServerShared>,
    target: WsTarget,
) -> Response<Body> {
    let Some(key) = req.headers().get(SEC_WEBSOCKET_KEY) else {
        return status_response(400);
    };
    if req.method() != Method::GET {
        return status_response(400);
    }
    if req.headers().get(SEC_WEBSOCKET_VERSION) != Some(&VERSION) {
        let mut resp = status_response(426);
        let h = resp.headers_mut();
        h.insert(UPGRADE, HeaderValue::from_static("websocket"));
        h.insert(SEC_WEBSOCKET_VERSION, VERSION);
        return resp;
    }
    let accept = derive_accept_key(key.as_bytes());
    let Ok(accept) = HeaderValue::from_str(&accept) else {
        return status_response(400);
    };
    let on_upgrade = hyper::upgrade::on(&mut req);
    tokio::spawn(async move {
        let Ok(upgraded) = on_upgrade.await else {
            return;
        };
        let limit = usize::try_from(server.max_body)
            .ok()
            .filter(|n| *n < usize::MAX);
        let config = WebSocketConfig::default()
            .max_message_size(limit)
            .max_frame_size(limit);
        let ws =
            WebSocketStream::from_raw_socket(TokioIo::new(upgraded), Role::Server, Some(config))
                .await;
        let (mut sink, mut stream) = ws.split();
        let (tx, mut rx) = mpsc::unbounded_channel::<Message>();
        let conn = Arc::new(WsConn {
            id: NEXT_CONN.fetch_add(1, Ordering::Relaxed),
            tx,
            closed: AtomicBool::new(false),
            buffered: AtomicUsize::new(0),
        });
        let id = conn.id;
        let sid = server.id;
        send(Event::WsOpen {
            server: sid,
            conn: conn.clone(),
            req: inner,
            route: target.route,
            params: target.params,
        });
        if let Some(guard) = target.guard {
            guard.disarm();
        }

        let writer = async {
            let mut ping = tokio::time::interval_at(Instant::now() + PING_EVERY, PING_EVERY);
            ping.set_missed_tick_behavior(MissedTickBehavior::Delay);
            loop {
                let msg = tokio::select! {
                    msg = rx.recv() => match msg {
                        Some(msg) => msg,
                        None => break,
                    },
                    _ = ping.tick() => Message::Ping(Bytes::new()),
                };
                let closing = matches!(msg, Message::Close(_));
                let len = msg.len();
                let sent = sink.send(msg).await;
                conn.buffered.fetch_sub(len, Ordering::Relaxed);
                if sent.is_err() || closing {
                    break;
                }
            }
            let _ = sink.close().await;
        };
        let reader = async {
            while let Some(msg) = stream.next().await {
                let msg = match msg {
                    Ok(msg) => msg,
                    // The code tells the client what was wrong with its message.
                    Err(WsError::Capacity(_)) => return Some(CloseCode::Size),
                    Err(WsError::Utf8(_)) => return Some(CloseCode::Invalid),
                    Err(_) => return Some(CloseCode::Protocol),
                };
                if conn.closed.load(Ordering::Acquire) && !matches!(msg, Message::Close(_)) {
                    continue;
                }
                let message = match msg {
                    // R strings can't hold a NUL.
                    Message::Text(t) if t.as_str().contains('\0') => {
                        let _ = conn.push(Message::Close(Some(CloseFrame {
                            code: CloseCode::Invalid,
                            reason: "Text contains NUL".into(),
                        })));
                        conn.closed.store(true, Ordering::Release);
                        continue;
                    }
                    Message::Text(t) => WsPayload::Text(t.as_str().to_owned()),
                    Message::Binary(b) => WsPayload::Binary(b),
                    Message::Close(_) => break,
                    _ => continue,
                };
                send(Event::WsMessage {
                    server: sid,
                    conn: id,
                    message,
                });
            }
            None
        };
        let code = tokio::select! {
            code = reader => code,
            _ = writer => None,
            _ = server.shutdown.cancelled() => Some(CloseCode::Away),
        };
        let _ = tokio::time::timeout(CLOSE_TIMEOUT, async {
            if let Some(code) = code {
                let reason = "".into();
                let _ = sink
                    .send(Message::Close(Some(CloseFrame { code, reason })))
                    .await;
            }
            // Answers the client's close frame, if it sent one.
            let _ = sink.close().await;
        })
        .await;
        conn.closed.store(true, Ordering::Release);
        send(Event::WsClose {
            server: sid,
            conn: id,
        });
    });
    let mut resp = Response::new(empty());
    *resp.status_mut() = StatusCode::SWITCHING_PROTOCOLS;
    let h = resp.headers_mut();
    h.insert(UPGRADE, HeaderValue::from_static("websocket"));
    h.insert(CONNECTION, HeaderValue::from_static("Upgrade"));
    h.insert(SEC_WEBSOCKET_ACCEPT, accept);
    resp
}

/// R's handle to a WebSocket connection.
/// @noRd
#[extendr]
pub struct WsHandle {
    pub(crate) conn: Arc<WsConn>,
}

#[extendr]
impl WsHandle {
    fn id(&self) -> String {
        self.conn.id.to_string()
    }

    /// Queue a text message. Returns `FALSE` if the connection is closed.
    fn send_text(&self, message: &str) -> bool {
        self.conn.push(Message::text(message))
    }

    /// Queue a binary message. Returns `FALSE` if the connection is closed.
    fn send_binary(&self, message: Raw) -> bool {
        self.conn
            .push(Message::binary(Bytes::copy_from_slice(message.as_slice())))
    }

    /// Start the closing handshake.
    fn close(&self, code: i32, reason: &str) -> bool {
        let code = u16::try_from(code).unwrap_or(1001);
        let mut end = reason.len().min(MAX_REASON);
        while !reason.is_char_boundary(end) {
            end -= 1;
        }
        let frame = CloseFrame {
            code: CloseCode::from(code),
            reason: reason[..end].into(),
        };
        let sent = self.conn.push(Message::Close(Some(frame)));
        self.conn.closed.store(true, Ordering::Release);
        sent
    }

    /// How many bytes the client hasn't taken yet.
    fn buffered(&self) -> f64 {
        self.conn.buffered.load(Ordering::Relaxed) as f64
    }

    fn is_open(&self) -> bool {
        !self.conn.closed.load(Ordering::Acquire)
    }
}

extendr_module! {
    mod ws;
    impl WsHandle;
}
