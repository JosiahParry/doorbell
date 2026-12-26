//! Hands events from tokio workers to R's main thread through a channel.
//!
//! While R serves, it blocks on the channel. While the console is idle, a tokio
//! task writes one byte per burst of events to a socket, the "doorbell", that
//! `later::later_fd()` watches.

use std::{
    sync::{
        atomic::{fence, AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::Duration,
};

use tokio::{
    io::AsyncWriteExt,
    sync::{mpsc, Notify},
};

use crate::{
    request::RequestInner,
    runtime::{lock, runtime},
    ws::WsConn,
};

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
    /// A streamed or SSE response ended (client left, or R closed it).
    StreamClose {
        server: i32,
        stream: u64,
    },
}

impl Event {
    /// The client of a read-only request left before R started on it.
    pub fn is_abandoned(&self) -> bool {
        match self {
            Event::Headers { req, .. }
            | Event::Request { req, .. }
            | Event::Full { req, .. }
            | Event::Route { req, .. } => req.method.is_safe() && !req.is_awaited(),
            _ => false,
        }
    }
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
    rx: Mutex<mpsc::UnboundedReceiver<Event>>,
    notify: Arc<Notify>,
    bell: BellStream,
    /// R is blocked on the channel, so the doorbell is not needed.
    waiting: AtomicBool,
    /// The doorbell may hold unread bytes.
    rung: Arc<AtomicBool>,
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
    let (bell_read, mut bell_write) = rt.block_on(bell_pair())?;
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

#[cfg(unix)]
async fn bell_pair() -> std::io::Result<(BellStream, BellStream)> {
    tokio::net::UnixStream::pair()
}

#[cfg(windows)]
async fn bell_pair() -> std::io::Result<(BellStream, BellStream)> {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
    let addr = listener.local_addr()?;
    let (w, r) = tokio::join!(tokio::net::TcpStream::connect(addr), listener.accept());
    let w = w?;
    w.set_nodelay(true)?;
    Ok((r?.0, w))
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

/// Under load the next event usually arrives within microseconds; catching
/// it here is far cheaper than parking the thread and being woken.
fn spin_recv(rx: &mut mpsc::UnboundedReceiver<Event>) -> Option<Event> {
    let spin_for = spin_duration();
    if spin_for.is_zero() {
        return None;
    }
    let start = std::time::Instant::now();
    while start.elapsed() < spin_for {
        if let Ok(ev) = rx.try_recv() {
            return Some(ev);
        }
        std::hint::spin_loop();
    }
    None
}

/// `DOORBELL_SPIN_US` microseconds, default 200: long enough to catch the next
/// message of a WebSocket conversation without parking.
fn spin_duration() -> Duration {
    static SPIN: OnceLock<Duration> = OnceLock::new();
    *SPIN.get_or_init(|| {
        let us = std::env::var("DOORBELL_SPIN_US")
            .ok()
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(200);
        Duration::from_micros(us)
    })
}

impl Events {
    /// Take up to `max` events, waiting up to `timeout` for the first one.
    /// Runs on R's main thread.
    pub fn take(&self, timeout: Duration, max: usize) -> Vec<Event> {
        self.drain_bell();
        let mut rx = lock(&self.rx);
        let mut out = Vec::new();
        let first = match rx.try_recv() {
            Ok(ev) => Some(ev),
            Err(_) if timeout.is_zero() => None,
            Err(_) => spin_recv(&mut rx).or_else(|| {
                self.waiting.store(true, Ordering::Release);
                let ev = runtime().ok().and_then(|rt| {
                    rt.block_on(async {
                        tokio::time::timeout(timeout, rx.recv())
                            .await
                            .ok()
                            .flatten()
                    })
                });
                self.waiting.store(false, Ordering::Release);
                fence(Ordering::SeqCst);
                ev.or_else(|| rx.try_recv().ok())
            }),
        };
        match first {
            Some(ev) => out.push(ev),
            None => return out,
        }
        while out.len() < max {
            match rx.try_recv() {
                Ok(ev) => out.push(ev),
                Err(_) => break,
            }
        }
        if !rx.is_empty() {
            self.notify.notify_one();
        }
        out
    }

    fn drain_bell(&self) {
        if !self.rung.swap(false, Ordering::AcqRel) {
            return;
        }
        let mut buf = [0u8; 256];
        while let Ok(n) = self.bell.try_read(&mut buf) {
            if n == 0 {
                break;
            }
        }
    }

    #[cfg(unix)]
    pub fn bell_fd(&self) -> i32 {
        use std::os::fd::AsRawFd;
        self.bell.as_raw_fd()
    }

    #[cfg(windows)]
    pub fn bell_fd(&self) -> i32 {
        use std::os::windows::io::AsRawSocket;
        self.bell.as_raw_socket() as i32
    }
}
