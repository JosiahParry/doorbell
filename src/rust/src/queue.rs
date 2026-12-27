//! Hands events from tokio workers to R's main thread through a channel.
//!
//! While R serves, it blocks on the channel. While the console is idle, a tokio
//! task writes one byte per burst of events to a socket, the "doorbell", that
//! `later::later_fd()` watches.

use std::sync::{
    atomic::{fence, AtomicBool, Ordering},
    Arc, Mutex, OnceLock,
};

use tokio::{
    io::AsyncWriteExt,
    sync::{mpsc, Notify},
};

use crate::{request::RequestInner, runtime::runtime, ws::WsConn};

pub enum Event {
    /// Headers arrived and the app wants to see them before the body.
    Headers {
        server: i32,
        req: Arc<RequestInner>,
    },
    /// A complete request (headers and body) ready for the app.
    Request {
        server: i32,
        req: Arc<RequestInner>,
    },
    /// A request without a body, for apps with `onHeaders`: R runs
    /// `onHeaders` and then `call` without a round trip in between.
    Full {
        server: i32,
        req: Arc<RequestInner>,
    },
    /// A request matched to R handler number `route`.
    Route {
        server: i32,
        route: i32,
        req: Arc<RequestInner>,
        params: Vec<(String, String)>,
    },
    /// The client left after `Headers` but before sending the whole body.
    Dropped {
        server: i32,
        id: u64,
    },
    /// `route` is the R handler number, or 0 for an httpuv-style app.
    WsOpen {
        server: i32,
        conn: Arc<WsConn>,
        req: Arc<RequestInner>,
        route: i32,
        params: Vec<(String, String)>,
    },
    WsMessage {
        server: i32,
        conn: u64,
        message: WsPayload,
    },
    WsClose {
        server: i32,
        conn: u64,
    },
    /// The answer to a [`Pull`](crate::request::Pull) with the same `id`.
    Chunk {
        id: u64,
        chunk: Option<bytes::Bytes>,
    },
    /// A streamed or SSE response that was full has room again.
    StreamRoom {
        stream: u64,
    },
    /// A reader has events for R to take.
    Incoming {
        reader: u64,
    },
    /// A reader can't connect. It gives up if `is_over`.
    ReaderProblem {
        reader: u64,
        text: String,
        is_over: bool,
    },
    /// A streamed or SSE response ended (client left, or R closed it).
    StreamClose {
        server: i32,
        stream: u64,
    },
}

pub enum WsPayload {
    Text(String),
    Binary(bytes::Bytes),
}

#[cfg(unix)]
type BellStream = tokio::net::UnixStream;
#[cfg(windows)]
type BellStream = tokio::net::TcpStream;

pub struct Events {
    tx: mpsc::UnboundedSender<Event>,
    pub rx: Mutex<mpsc::UnboundedReceiver<Event>>,
    pub notify: Arc<Notify>,
    pub bell: BellStream,
    /// R is blocked on the channel, so the doorbell is not needed.
    pub waiting: AtomicBool,
    /// The doorbell may hold unread bytes.
    pub rung: Arc<AtomicBool>,
}

static EVENTS: OnceLock<Events> = OnceLock::new();

/// The global event channel, created on first use (from R's main thread,
/// when the first server starts).
pub fn events() -> std::io::Result<&'static Events> {
    if let Some(ev) = EVENTS.get() {
        return Ok(ev);
    }
    let rt = runtime()?;
    let (tx, rx) = mpsc::unbounded_channel();
    let notify = Arc::new(Notify::new());
    #[cfg(unix)]
    let pair = async { tokio::net::UnixStream::pair() };
    #[cfg(windows)]
    let pair = async {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
        let addr = listener.local_addr()?;
        let (w, r) = tokio::join!(tokio::net::TcpStream::connect(addr), listener.accept());
        let w = w?;
        w.set_nodelay(true)?;
        Ok::<_, std::io::Error>((r?.0, w))
    };
    let (bell_read, mut bell_write) = rt.block_on(pair)?;
    let n = notify.clone();
    let rung = Arc::new(AtomicBool::new(false));
    let r = rung.clone();
    rt.spawn(async move {
        loop {
            n.notified().await;
            if bell_write.write_all(&[1u8]).await.is_err() {
                break;
            }
            r.store(true, Ordering::Release);
        }
    });
    let _ = EVENTS.set(Events {
        tx,
        rx: Mutex::new(rx),
        notify,
        bell: bell_read,
        waiting: AtomicBool::new(false),
        rung,
    });
    EVENTS
        .get()
        .ok_or_else(|| std::io::Error::other("event channel unavailable"))
}

/// Send an event to R. Callable from any thread. Returns `false` if the
/// channel was never created (no server has started).
pub fn send(ev: Event) -> bool {
    match EVENTS.get() {
        Some(e) if e.tx.send(ev).is_ok() => {
            // With the fence in `take()`, R sees this event or we see that R
            // stopped waiting.
            fence(Ordering::SeqCst);
            if !e.waiting.load(Ordering::Acquire) {
                e.notify.notify_one();
            }
            true
        }
        _ => false,
    }
}
