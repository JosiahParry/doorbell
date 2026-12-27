//! Server-sent events. R puts formatted events on a channel, and a tokio worker
//! writes them, sends keep-alive comments, and tells R when the client leaves.

use std::{
    sync::{Arc, Mutex, Weak},
    time::Duration,
};

use bytes::Bytes;
use extendr_api::{prelude::*, Result};
use hyper::body::Frame;
use tokio::sync::{broadcast, mpsc};

use crate::{
    queue,
    reader::{EventReader, Inbox, Message},
    response::scalar_to_string,
    runtime::{lock, runtime},
    stream::Outbox,
    util::to_utf8,
};

/// Idle time before a keep-alive comment, so proxies keep the connection.
pub const KEEPALIVE: Duration = Duration::from_secs(15);
const KEEPALIVE_COMMENT: &[u8] = b":\n\n";

pub const SSE_HEADERS: [(&str, &str); 3] = [
    ("Content-Type", "text/event-stream"),
    ("Cache-Control", "no-cache"),
    ("X-Accel-Buffering", "no"),
];

/// A field value can't contain line breaks.
fn field(s: String) -> String {
    if s.contains(['\r', '\n']) {
        s.replace(['\r', '\n'], " ")
    } else {
        s
    }
}

/// Lines as an event stream defines them: after `\n`, `\r` or `\r\n`.
fn lines(text: &str) -> impl Iterator<Item = &str> {
    text.split('\n')
        .flat_map(|line| line.strip_suffix('\r').unwrap_or(line).split('\r'))
}

/// `event` and `id` must be a [`field`].
fn format_event(data: &str, event: Option<&str>, id: Option<&str>, retry: Option<i32>) -> Bytes {
    let mut out = String::with_capacity(data.len() + 32);
    if let Some(e) = event {
        out.push_str("event: ");
        out.push_str(e);
        out.push('\n');
    }
    if let Some(i) = id {
        out.push_str("id: ");
        out.push_str(i);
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

pub fn format_comment(text: &str) -> Bytes {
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
pub(crate) fn data_text(data: &Robj) -> Result<String> {
    let is_plain = data.is_string() && data.names().is_none() && data.class().is_none();
    let text = if is_plain {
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

pub type Frames = std::result::Result<Frame<Bytes>, std::io::Error>;

pub fn keepalive_frame() -> Frames {
    Ok(Frame::data(Bytes::from_static(KEEPALIVE_COMMENT)))
}

/// One client's event stream, as seen from R.
/// @noRd
#[extendr]
pub struct SseStream {
    pub(crate) outbox: Outbox,
}

#[extendr]
impl SseStream {
    fn id(&self) -> String {
        self.outbox.id.to_string()
    }

    /// Send an event. `data` may contain newlines; it is split into
    /// `data:` lines.
    fn send(
        &self,
        data: Robj,
        #[extendr(default = "NULL")] event: Robj,
        #[extendr(default = "NULL")] id: Robj,
        #[extendr(default = "NULL")] retry: Robj,
    ) -> Result<&'static str> {
        Ok(self.outbox.push(format_event(
            &data_text(&data)?,
            scalar_to_string(&event).map(field).as_deref(),
            scalar_to_string(&id).map(field).as_deref(),
            scalar_to_string(&retry).and_then(|s| s.parse().ok()),
        )))
    }

    /// Send a comment, which clients ignore.
    fn comment(&self, text: &str) -> &'static str {
        self.outbox.push(format_comment(text))
    }

    /// End the response.
    pub(crate) fn close(&mut self) {
        self.outbox.close();
    }

    fn is_open(&self) -> bool {
        self.outbox.is_open()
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
    /// Readers in this R process.
    readers: Mutex<Vec<Weak<Inbox>>>,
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
        Ok(SseChannel {
            tx,
            outbox,
            readers: Mutex::default(),
        })
    }

    /// Send an event to every subscriber. Returns how many are subscribed.
    fn publish(
        &self,
        data: Robj,
        #[extendr(default = "NULL")] event: Robj,
        #[extendr(default = "NULL")] id: Robj,
    ) -> Result<i32> {
        let mut data = data_text(&data)?;
        if data.contains('\r') {
            data = lines(&data).collect::<Vec<_>>().join("\n");
        }
        let event = scalar_to_string(&event).map(field);
        let id = scalar_to_string(&id).map(field);
        let bytes = format_event(&data, event.as_deref(), id.as_deref(), None);
        let _ = self.outbox.send(bytes);
        for reader in lock(&self.readers).iter().filter_map(Weak::upgrade) {
            reader.push(Message::new(event.as_deref(), data.clone(), id.clone()));
        }
        Ok(self.subscribers())
    }

    fn subscribers(&self) -> i32 {
        let mut readers = lock(&self.readers);
        readers.retain(|reader| reader.strong_count() > 0);
        i32::try_from(self.tx.receiver_count() + readers.len()).unwrap_or(i32::MAX)
    }

    /// Read the events in this R process, without a server in between.
    fn read(&self) -> Result<EventReader> {
        // R waits for events on this channel.
        queue::events().map_err(|e| Error::Other(e.to_string()))?;
        let inbox = Arc::new(Inbox::default());
        lock(&self.readers).push(Arc::downgrade(&inbox));
        Ok(inbox.into())
    }
}

extendr_module! {
    mod sse;
    impl SseStream;
    impl SseChannel;
}
