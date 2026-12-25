//! Server-sent events. R puts formatted events on a channel, and a tokio worker
//! writes them, sends keep-alive comments, and tells R when the client leaves.

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use extendr_api::prelude::*;
use extendr_api::Result;
use futures_util::stream;
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use tokio::sync::{broadcast, mpsc};

use crate::response::scalar_to_string;
use crate::response::Body;
use crate::runtime::runtime;
use crate::stream::{self as rstream, CloseGuard};
use crate::util::to_utf8;

/// Idle time before a keep-alive comment, so proxies keep the connection.
const KEEPALIVE: Duration = Duration::from_secs(15);
const KEEPALIVE_COMMENT: &[u8] = b":\n\n";

pub const SSE_HEADERS: [(&str, &str); 3] = [
    ("Content-Type", "text/event-stream"),
    ("Cache-Control", "no-cache"),
    ("X-Accel-Buffering", "no"),
];

/// A field value can't contain line breaks.
fn field(s: &str) -> String {
    s.replace(['\r', '\n'], " ")
}

/// Lines as an event stream defines them: after `\n`, `\r` or `\r\n`.
fn lines(text: &str) -> impl Iterator<Item = &str> {
    text.split('\n')
        .flat_map(|line| line.strip_suffix('\r').unwrap_or(line).split('\r'))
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
    for line in lines(data) {
        out.push_str("data: ");
        out.push_str(line);
        out.push('\n');
    }
    out.push('\n');
    Bytes::from(out)
}

fn format_comment(text: &str) -> Bytes {
    let mut out = String::with_capacity(text.len() + 4);
    for line in lines(text) {
        out.push_str(": ");
        out.push_str(line);
        out.push('\n');
    }
    out.push('\n');
    Bytes::from(out)
}

/// The text of `data`. `event_text()` in R/stream.R converts anything that
/// isn't plain text, and returns the condition if it fails.
fn data_text(data: &Robj) -> Result<String> {
    let text = if is_plain_text(data) {
        data.clone()
    } else {
        call!("doorbell:::event_text", data)?
    };
    if text.inherits("error") {
        let message = call!("conditionMessage", text)?;
        return Err(Error::Other(message.as_str().unwrap_or_default().into()));
    }
    to_utf8(&text)
        .as_str_vector()
        .map(|v| v.join("\n"))
        .ok_or_else(|| Error::Other("`data` must be text".into()))
}

fn is_plain_text(data: &Robj) -> bool {
    data.is_string() && data.names().is_none() && data.class().is_none()
}

type Frames = std::result::Result<Frame<Bytes>, std::io::Error>;

fn keepalive_frame() -> Frames {
    Ok(Frame::data(Bytes::from_static(KEEPALIVE_COMMENT)))
}

fn stream_body(
    rx: mpsc::UnboundedReceiver<Bytes>,
    guard: CloseGuard,
    buffered: Arc<AtomicUsize>,
) -> Body {
    let frames = stream::unfold((rx, guard), move |(mut rx, guard)| {
        let buffered = buffered.clone();
        async move {
            match tokio::time::timeout(KEEPALIVE, rx.recv()).await {
                Ok(Some(bytes)) => {
                    buffered.fetch_sub(bytes.len(), Ordering::Relaxed);
                    Some((Ok(Frame::data(bytes)), (rx, guard)))
                }
                Ok(None) => None,
                Err(_) => Some((keepalive_frame(), (rx, guard))),
            }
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
    let buffered = Arc::new(AtomicUsize::new(0));
    let id = rstream::next_id();
    let guard = CloseGuard {
        server,
        id,
        open: open.clone(),
    };
    let handle = SseStream {
        id,
        tx: Some(tx),
        open,
        buffered: buffered.clone(),
        callbacks: Vec::new(),
    };
    (stream_body(rx, guard, buffered), handle)
}

/// One client's event stream, as seen from R.
/// @noRd
#[extendr]
pub struct SseStream {
    id: u64,
    tx: Option<mpsc::UnboundedSender<Bytes>>,
    open: Arc<AtomicBool>,
    buffered: Arc<AtomicUsize>,
    callbacks: Vec<Robj>,
}

impl SseStream {
    fn push(&self, bytes: Bytes) -> bool {
        if !self.is_open() {
            return false;
        }
        let len = bytes.len();
        self.buffered.fetch_add(len, Ordering::Relaxed);
        let sent = self.tx.as_ref().is_some_and(|tx| tx.send(bytes).is_ok());
        if !sent {
            self.buffered.fetch_sub(len, Ordering::Relaxed);
        }
        sent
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
        #[extendr(default = "NULL")] event: Robj,
        #[extendr(default = "NULL")] id: Robj,
        #[extendr(default = "NULL")] retry: Robj,
    ) -> Result<bool> {
        Ok(self.push(format_event(
            &data_text(&data)?,
            scalar_to_string(&event).as_deref(),
            scalar_to_string(&id).as_deref(),
            scalar_to_string(&retry).and_then(|s| s.parse().ok()),
        )))
    }

    /// Send a comment, which clients ignore.
    fn comment(&self, text: &str) -> bool {
        self.push(format_comment(text))
    }

    /// How many bytes the client hasn't taken yet.
    fn buffered(&self) -> f64 {
        self.buffered.load(Ordering::Relaxed) as f64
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
/// @noRd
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
        #[extendr(default = "NULL")] event: Robj,
        #[extendr(default = "NULL")] id: Robj,
    ) -> Result<i32> {
        let _ = self.outbox.send(format_event(
            &data_text(&data)?,
            scalar_to_string(&event).as_deref(),
            scalar_to_string(&id).as_deref(),
            None,
        ));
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
