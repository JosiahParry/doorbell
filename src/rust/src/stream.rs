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
    util::to_utf8,
};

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
    pub server: i32,
    pub id: u64,
    pub open: Arc<AtomicBool>,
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

/// One client's streamed response, as seen from R.
/// @noRd
#[extendr]
pub struct ResponseStream {
    pub(crate) id: u64,
    pub(crate) tx: Option<mpsc::UnboundedSender<Bytes>>,
    pub(crate) open: Arc<AtomicBool>,
    pub(crate) buffered: Arc<AtomicUsize>,
    pub(crate) callbacks: Vec<Robj>,
}

#[extendr]
impl ResponseStream {
    fn id(&self) -> String {
        self.id.to_string()
    }

    /// Send a chunk: a raw vector, or a character vector written as UTF-8
    /// text with nothing between elements. Returns `FALSE` if the stream is
    /// closed.
    fn write(&self, data: Robj) -> Result<bool> {
        let bytes = if let Ok(raw) = Raw::try_from(&data) {
            Bytes::copy_from_slice(raw.as_slice())
        } else if let Some(text) = to_utf8(&data).as_str_vector() {
            Bytes::from(text.concat())
        } else {
            return Err(Error::Other(
                "`data` must be a raw or character vector".into(),
            ));
        };
        if !self.is_open() {
            return Ok(false);
        }
        if bytes.is_empty() {
            return Ok(true);
        }
        let len = bytes.len();
        self.buffered.fetch_add(len, Ordering::Relaxed);
        let sent = self.tx.as_ref().is_some_and(|tx| tx.send(bytes).is_ok());
        if !sent {
            self.buffered.fetch_sub(len, Ordering::Relaxed);
        }
        Ok(sent)
    }

    /// Bytes written but not yet taken by the connection.
    fn buffered(&self) -> f64 {
        self.buffered.load(Ordering::Relaxed) as f64
    }

    /// End the response once everything written has been sent.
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

extendr_module! {
    mod stream;
    impl ResponseStream;
}
