use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;

use bytes::Bytes;
use extendr_api::prelude::*;
use futures_util::{SinkExt, StreamExt};
use hyper::body::Incoming;
use hyper::header::{HeaderValue, CONNECTION, SEC_WEBSOCKET_ACCEPT, SEC_WEBSOCKET_KEY, UPGRADE};
use hyper::{HeaderMap, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use tokio::sync::mpsc;
use tokio_tungstenite::tungstenite::handshake::derive_accept_key;
use tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode;
use tokio_tungstenite::tungstenite::protocol::{CloseFrame, Role, WebSocketConfig};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::WebSocketStream;

use crate::queue::{send, Event, WsPayload};
use crate::request::RequestInner;
use crate::response::{empty, status_response, Body};
use crate::server::ServerShared;

static NEXT_CONN: AtomicU64 = AtomicU64::new(1);

/// One open WebSocket connection. R holds it through [`WsHandle`] and
/// writes to it via the outgoing channel; the socket itself lives in a
/// tokio task.
pub struct WsConn {
    pub id: u64,
    tx: mpsc::UnboundedSender<Message>,
    closed: AtomicBool,
}

impl WsConn {
    fn push(&self, m: Message) -> bool {
        !self.closed.load(Ordering::Acquire) && self.tx.send(m).is_ok()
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

/// Answer the handshake and hand the upgraded socket to a new task.
pub fn upgrade(
    mut req: Request<Incoming>,
    inner: Arc<RequestInner>,
    server: Arc<ServerShared>,
) -> Response<Body> {
    let Some(key) = req.headers().get(SEC_WEBSOCKET_KEY) else {
        return status_response(400);
    };
    let accept = derive_accept_key(key.as_bytes());
    let Ok(accept) = HeaderValue::from_str(&accept) else {
        return status_response(400);
    };
    let on_upgrade = hyper::upgrade::on(&mut req);
    tokio::spawn(async move {
        if let Ok(upgraded) = on_upgrade.await {
            run(TokioIo::new(upgraded), inner, server).await;
        }
    });
    let mut resp = Response::new(empty());
    *resp.status_mut() = StatusCode::SWITCHING_PROTOCOLS;
    let h = resp.headers_mut();
    h.insert(UPGRADE, HeaderValue::from_static("websocket"));
    h.insert(CONNECTION, HeaderValue::from_static("Upgrade"));
    h.insert(SEC_WEBSOCKET_ACCEPT, accept);
    resp
}

async fn run<S>(io: S, req: Arc<RequestInner>, server: Arc<ServerShared>)
where
    S: tokio::io::AsyncRead + tokio::io::AsyncWrite + Unpin + Send + 'static,
{
    let config = WebSocketConfig::default()
        .max_message_size(None)
        .max_frame_size(None);
    let ws = WebSocketStream::from_raw_socket(io, Role::Server, Some(config)).await;
    let (mut sink, mut stream) = ws.split();
    let (tx, mut rx) = mpsc::unbounded_channel::<Message>();
    let conn = Arc::new(WsConn {
        id: NEXT_CONN.fetch_add(1, Ordering::Relaxed),
        tx,
        closed: AtomicBool::new(false),
    });
    let id = conn.id;
    let sid = server.id;
    send(Event::WsOpen {
        server: sid,
        conn: conn.clone(),
        req,
    });

    let writer = async {
        while let Some(msg) = rx.recv().await {
            let closing = matches!(msg, Message::Close(_));
            if sink.send(msg).await.is_err() || closing {
                break;
            }
        }
        let _ = sink.close().await;
    };
    let reader = async {
        while let Some(Ok(msg)) = stream.next().await {
            let message = match msg {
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
    };
    tokio::select! {
        _ = reader => {}
        _ = writer => {}
        _ = server.shutdown.cancelled() => {}
    }
    conn.closed.store(true, Ordering::Release);
    send(Event::WsClose {
        server: sid,
        conn: id,
    });
}

/// R's handle to a WebSocket connection.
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
        let frame = CloseFrame {
            code: CloseCode::from(code),
            reason: reason.into(),
        };
        let sent = self.conn.push(Message::Close(Some(frame)));
        self.conn.closed.store(true, Ordering::Release);
        sent
    }

    fn is_open(&self) -> bool {
        !self.conn.closed.load(Ordering::Acquire)
    }
}

extendr_module! {
    mod ws;
    impl WsHandle;
}
