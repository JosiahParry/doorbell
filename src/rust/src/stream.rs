//! Streamed responses.
//!
//! R writes chunks onto a channel without blocking; the body stream, polled
//! by hyper on a tokio worker, sends each one as soon as it arrives and
//! tells R when the client disconnects. Server-sent events are built on the
//! same pieces.

use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;

use bytes::Bytes;
use extendr_api::prelude::*;
use extendr_api::Result;
use futures_util::stream;
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use tokio::sync::mpsc;

use crate::queue::{self, Event};
use crate::response::Body;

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

fn body(rx: mpsc::UnboundedReceiver<Bytes>, guard: CloseGuard, buffered: Arc<AtomicUsize>) -> Body {
    let frames = stream::unfold(
        (rx, guard, buffered),
        |(mut rx, guard, buffered)| async move {
            let bytes = rx.recv().await?;
            buffered.fetch_sub(bytes.len(), Ordering::Relaxed);
            let frame: std::result::Result<Frame<Bytes>, std::io::Error> = Ok(Frame::data(bytes));
            Some((frame, (rx, guard, buffered)))
        },
    );
    BodyExt::boxed_unsync(StreamBody::new(frames))
}

/// Create a streamed response: the body for hyper and the handle for R.
pub fn open(server: i32) -> (Body, ResponseStream) {
    let (tx, rx) = mpsc::unbounded_channel();
    let open = Arc::new(AtomicBool::new(true));
    let buffered = Arc::new(AtomicUsize::new(0));
    let id = next_id();
    let guard = CloseGuard {
        server,
        id,
        open: open.clone(),
    };
    let handle = ResponseStream {
        id,
        tx: Some(tx),
        open,
        buffered: buffered.clone(),
        callbacks: Vec::new(),
    };
    (body(rx, guard, buffered), handle)
}

/// One client's streamed response, as seen from R.
#[extendr]
pub struct ResponseStream {
    id: u64,
    tx: Option<mpsc::UnboundedSender<Bytes>>,
    open: Arc<AtomicBool>,
    buffered: Arc<AtomicUsize>,
    callbacks: Vec<Robj>,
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
        let bytes = if let Some(raw) = data.as_raw_slice() {
            Bytes::copy_from_slice(raw)
        } else if let Some(text) = data.as_str_vector() {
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
