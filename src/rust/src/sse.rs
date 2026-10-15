//! Server-sent events.
//!
//! An SSE response is a body that never ends. Rust owns it: R pushes
//! formatted events onto a channel without blocking, and the body stream
//! (polled by hyper on a tokio worker) writes them out, adds keep-alive
//! comments when idle, and tells R when the client disconnects.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use extendr_api::prelude::*;
use extendr_api::Result;
use futures_util::stream;
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use tokio::sync::{broadcast, mpsc};

use crate::queue::{self, Event};
use crate::response::Body;
use crate::runtime::runtime;

/// Idle time before a keep-alive comment, so proxies keep the connection.
const KEEPALIVE: Duration = Duration::from_secs(15);
const KEEPALIVE_COMMENT: &[u8] = b":\n\n";

static NEXT_STREAM: AtomicU64 = AtomicU64::new(1);

pub const SSE_HEADERS: [(&str, &str); 3] = [
    ("Content-Type", "text/event-stream"),
    ("Cache-Control", "no-cache"),
    ("X-Accel-Buffering", "no"),
];

/// A field value can't contain line breaks.
fn field(s: &str) -> String {
    s.replace(['\r', '\n'], " ")
}

fn format_event(data: &str, event: Option<&str>, id: Option<&str>, retry: Option<i32>) -> Bytes {
    let mut out = String::with_capacity(data.len() + 32);
    if let Some(e) = event {
        out.push_str("event: ");
        out.push_str(&field(e));
        out.push('\n');
    }
    if let Some(i) = id {
        out.push_str("id: ");
        out.push_str(&field(i));
        out.push('\n');
    }
    if let Some(r) = retry {
        out.push_str(&format!("retry: {r}\n"));
    }
    for line in data.split('\n') {
        out.push_str("data: ");
        out.push_str(line.strip_suffix('\r').unwrap_or(line));
        out.push('\n');
    }
    out.push('\n');
    Bytes::from(out)
}

fn format_comment(text: &str) -> Bytes {
    let mut out = String::with_capacity(text.len() + 4);
    for line in text.split('\n') {
        out.push_str(": ");
        out.push_str(line);
        out.push('\n');
    }
    out.push('\n');
    Bytes::from(out)
}

/// The text of `data`: a character vector joined by newlines, or anything
/// R can coerce to character.
fn data_text(data: &Robj) -> Result<String> {
    let chars = if data.is_string() {
        data.clone()
    } else {
        data.as_character_vector()
    };
    chars
        .as_str_vector()
        .map(|v| v.join("\n"))
        .ok_or_else(|| Error::Other("`data` must be coercible to character".into()))
}

/// Marks the stream closed and tells R once the body is gone, whether the
/// client left or R closed it.
struct CloseGuard {
    server: i32,
    id: u64,
    open: Arc<AtomicBool>,
}

impl Drop for CloseGuard {
    fn drop(&mut self) {
        self.open.store(false, Ordering::Release);
        queue::send(Event::SseClose {
            server: self.server,
            stream: self.id,
        });
    }
}

type Frames = std::result::Result<Frame<Bytes>, std::io::Error>;

fn keepalive_frame() -> Frames {
    Ok(Frame::data(Bytes::from_static(KEEPALIVE_COMMENT)))
}

fn stream_body(rx: mpsc::UnboundedReceiver<Bytes>, guard: CloseGuard) -> Body {
    let frames = stream::unfold((rx, guard), |(mut rx, guard)| async move {
        match tokio::time::timeout(KEEPALIVE, rx.recv()).await {
            Ok(Some(bytes)) => Some((Ok(Frame::data(bytes)), (rx, guard))),
            Ok(None) => None,
            Err(_) => Some((keepalive_frame(), (rx, guard))),
        }
    });
    BodyExt::boxed_unsync(StreamBody::new(frames))
}

/// A body subscribed to a broadcast channel. Never involves R.
pub fn channel_body(rx: broadcast::Receiver<Bytes>) -> Body {
    let frames = stream::unfold(rx, |mut rx| async move {
        match tokio::time::timeout(KEEPALIVE, rx.recv()).await {
            Ok(Ok(bytes)) => Some((Ok(Frame::data(bytes)), rx)),
            Ok(Err(broadcast::error::RecvError::Lagged(n))) => {
                let note = format_comment(&format!("dropped {n} events"));
                Some((Ok(Frame::data(note)), rx))
            }
            Ok(Err(broadcast::error::RecvError::Closed)) => None,
            Err(_) => Some((keepalive_frame(), rx)),
        }
    });
    BodyExt::boxed_unsync(StreamBody::new(frames))
}

/// Create the stream for an SSE response: the body for hyper and the handle
/// for R.
pub fn open(server: i32) -> (Body, SseStream) {
    let (tx, rx) = mpsc::unbounded_channel();
    let open = Arc::new(AtomicBool::new(true));
    let id = NEXT_STREAM.fetch_add(1, Ordering::Relaxed);
    let guard = CloseGuard {
        server,
        id,
        open: open.clone(),
    };
    let handle = SseStream {
        id,
        tx: Some(tx),
        open,
        callbacks: Vec::new(),
    };
    (stream_body(rx, guard), handle)
}

/// One client's event stream, as seen from R.
#[extendr]
pub struct SseStream {
    id: u64,
    tx: Option<mpsc::UnboundedSender<Bytes>>,
    open: Arc<AtomicBool>,
    callbacks: Vec<Robj>,
}

impl SseStream {
    fn push(&self, bytes: Bytes) -> bool {
        self.is_open() && self.tx.as_ref().is_some_and(|tx| tx.send(bytes).is_ok())
    }
}

#[extendr]
impl SseStream {
    fn id(&self) -> String {
        self.id.to_string()
    }

    /// Send an event. `data` may contain newlines; it is split into
    /// `data:` lines. Returns `FALSE` if the stream is closed.
    fn send(
        &self,
        data: Robj,
        #[extendr(default = "NULL")] event: Nullable<String>,
        #[extendr(default = "NULL")] id: Nullable<String>,
        #[extendr(default = "NULL")] retry: Nullable<i32>,
    ) -> Result<bool> {
        let text = data_text(&data)?;
        let event = event.into_option();
        let id = id.into_option();
        Ok(self.push(format_event(
            &text,
            event.as_deref(),
            id.as_deref(),
            retry.into_option(),
        )))
    }

    /// Send a comment, which clients ignore.
    fn comment(&self, text: &str) -> bool {
        self.push(format_comment(text))
    }

    /// End the response.
    pub(crate) fn close(&mut self) {
        self.tx = None;
    }

    fn is_open(&self) -> bool {
        self.tx.is_some() && self.open.load(Ordering::Acquire)
    }

    /// Register a function to run when the stream closes, for whatever
    /// reason.
    fn on_close(&mut self, callback: Function) {
        self.callbacks.push(callback.into());
    }

    fn close_callbacks(&self) -> List {
        List::from_values(self.callbacks.iter().cloned())
    }
}

/// An event stream many clients subscribe to. Publishing formats the event
/// once; Rust copies it to every subscriber.
#[extendr]
pub struct SseChannel {
    pub(crate) tx: broadcast::Sender<Bytes>,
    /// Events from R, broadcast in order by one tokio task so `publish()`
    /// never wakes subscribers on R's thread.
    outbox: mpsc::UnboundedSender<Bytes>,
}

#[extendr]
impl SseChannel {
    /// `capacity` is how many events a slow client may fall behind before
    /// it skips ahead.
    fn new(#[extendr(default = "256")] capacity: i32) -> Result<Self> {
        let capacity = usize::try_from(capacity)
            .ok()
            .filter(|c| *c > 0)
            .ok_or_else(|| Error::Other("`capacity` must be positive".into()))?;
        let (tx, _) = broadcast::channel(capacity);
        let (outbox, mut inbox) = mpsc::unbounded_channel::<Bytes>();
        let fanout = tx.clone();
        runtime()
            .map_err(|e| Error::Other(e.to_string()))?
            .spawn(async move {
                while let Some(event) = inbox.recv().await {
                    let _ = fanout.send(event);
                }
            });
        Ok(SseChannel { tx, outbox })
    }

    /// Send an event to every subscriber. Returns how many are subscribed.
    fn publish(
        &self,
        data: Robj,
        #[extendr(default = "NULL")] event: Nullable<String>,
        #[extendr(default = "NULL")] id: Nullable<String>,
    ) -> Result<i32> {
        let text = data_text(&data)?;
        let event = event.into_option();
        let id = id.into_option();
        let _ = self
            .outbox
            .send(format_event(&text, event.as_deref(), id.as_deref(), None));
        Ok(i32::try_from(self.tx.receiver_count()).unwrap_or(i32::MAX))
    }

    fn subscribers(&self) -> i32 {
        i32::try_from(self.tx.receiver_count()).unwrap_or(i32::MAX)
    }
}

extendr_module! {
    mod sse;
    impl SseStream;
    impl SseChannel;
}
