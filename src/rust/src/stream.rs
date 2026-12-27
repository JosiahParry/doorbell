//! Streamed responses. R puts chunks on a channel, and a tokio worker sends them
//! and tells R when the client leaves.

use std::sync::{
    atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    Arc,
};

use bytes::Bytes;
use extendr_api::{prelude::*, Result};
use tokio::sync::mpsc;

use crate::{
    queue::{self, Event},
    sse::data_text,
    util::to_utf8,
};

/// Bytes that may wait for the client before `send()` in R waits too. With room for
/// only one chunk of 1 MB, R and the connection would take turns.
const MAX_WAITING: usize = 2_000_000;

static NEXT_STREAM: AtomicU64 = AtomicU64::new(1);

pub(crate) fn next_id() -> u64 {
    NEXT_STREAM.fetch_add(1, Ordering::Relaxed)
}

/// Marks a streamed response so the compression layer leaves it alone:
/// gzip would hold chunks back until it has enough to compress.
#[derive(Clone, Copy)]
pub struct Streaming;

/// Marks the stream closed and tells R once the body is gone, whether the
/// client left or R closed it.
pub(crate) struct CloseGuard {
    server: i32,
    id: u64,
    open: Arc<AtomicBool>,
    backlog: Arc<Backlog>,
}

impl CloseGuard {
    /// `len` bytes left the queue. Tell R if it waits for room.
    pub(crate) fn sent(&self, len: usize) {
        let left = self.backlog.bytes.fetch_sub(len, Ordering::SeqCst) - len;
        if left < MAX_WAITING && self.backlog.is_awaited.swap(false, Ordering::SeqCst) {
            queue::send(Event::StreamRoom { stream: self.id });
        }
    }
}

impl Drop for CloseGuard {
    fn drop(&mut self) {
        self.open.store(false, Ordering::Release);
        queue::send(Event::StreamClose {
            server: self.server,
            stream: self.id,
        });
    }
}

/// What R sent and the connection hasn't taken.
#[derive(Default)]
struct Backlog {
    bytes: AtomicUsize,
    /// R waits for an [`Event::StreamRoom`].
    is_awaited: AtomicBool,
}

/// R's end of a streamed or SSE response.
pub(crate) struct Outbox {
    pub id: u64,
    tx: Option<mpsc::UnboundedSender<std::io::Result<Bytes>>>,
    open: Arc<AtomicBool>,
    backlog: Arc<Backlog>,
}

impl Outbox {
    /// The connection takes chunks from the receiver, reports each to the guard,
    /// and drops the guard at the end.
    pub fn new(
        server: i32,
    ) -> (
        Self,
        mpsc::UnboundedReceiver<std::io::Result<Bytes>>,
        CloseGuard,
    ) {
        let (tx, rx) = mpsc::unbounded_channel();
        let outbox = Outbox {
            id: next_id(),
            tx: Some(tx),
            open: Arc::new(AtomicBool::new(true)),
            backlog: Arc::default(),
        };
        let guard = CloseGuard {
            server,
            id: outbox.id,
            open: outbox.open.clone(),
            backlog: outbox.backlog.clone(),
        };
        (outbox, rx, guard)
    }

    /// Queue a chunk. R sends more at once after `"room"`, waits for an event
    /// after `"full"`, and stops after `"closed"`.
    pub fn push(&self, bytes: Bytes) -> &'static str {
        let Some(tx) = self.tx.as_ref().filter(|_| self.is_open()) else {
            return "closed";
        };
        let len = bytes.len();
        let mut waiting = self.backlog.bytes.fetch_add(len, Ordering::SeqCst) + len;
        // An empty chunk has nothing to send.
        if len > 0 && tx.send(Ok(bytes)).is_err() {
            return "closed";
        }
        if waiting >= MAX_WAITING {
            self.backlog.is_awaited.store(true, Ordering::SeqCst);
            // The connection may have taken it before it could see that R waits.
            waiting = self.backlog.bytes.load(Ordering::SeqCst);
        }
        if waiting >= MAX_WAITING {
            "full"
        } else {
            "room"
        }
    }

    pub fn is_open(&self) -> bool {
        self.tx.is_some() && self.open.load(Ordering::Acquire)
    }

    /// End the response once everything in the queue has been sent.
    pub fn close(&mut self) {
        self.tx = None;
    }
}

/// One client's streamed response, as seen from R.
/// @noRd
#[extendr]
pub struct ResponseStream {
    pub(crate) outbox: Outbox,
}

#[extendr]
impl ResponseStream {
    fn id(&self) -> String {
        self.outbox.id.to_string()
    }

    /// Send raw bytes, text with nothing between elements, or any other object
    /// as a line of JSON.
    fn send(&self, data: Robj) -> Result<&'static str> {
        let bytes = if let Ok(raw) = Raw::try_from(&data) {
            Bytes::copy_from_slice(raw.as_slice())
        } else if data.is_string() && data.names().is_none() && data.class().is_none() {
            let text = to_utf8(&data).as_str_vector().unwrap_or_default().concat();
            Bytes::from(text)
        } else {
            Bytes::from(data_text(&data)? + "\n")
        };
        Ok(self.outbox.push(bytes))
    }

    /// End the response.
    pub(crate) fn close(&mut self) {
        self.outbox.close();
    }

    /// Break the connection, so that an incomplete response never looks complete.
    fn fail(&mut self) {
        if let Some(tx) = self.outbox.tx.take() {
            let _ = tx.send(Err(std::io::Error::other("the stream failed")));
        }
    }

    fn is_open(&self) -> bool {
        self.outbox.is_open()
    }
}

extendr_module! {
    mod stream;
    impl ResponseStream;
}
