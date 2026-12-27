use std::{
    sync::{
        atomic::{fence, Ordering},
        OnceLock,
    },
    time::{Duration, Instant},
};

use extendr_api::{prelude::*, Result};

mod cache;
mod error;
mod events;
mod filecache;
mod multipart;
mod precompressed;
mod queue;
mod reader;
mod request;
mod response;
mod router;
mod runtime;
mod server;
mod session;
mod sse;
mod statics;
mod stream;
mod util;
mod ws;

use events::Batch;
use runtime::lock;

/// Take up to `max` pending events, waiting up to `timeout` seconds for
/// the first one. Returns `NULL` if there were none, otherwise the events
/// grouped by type (see `Batch`).
/// @noRd
#[extendr]
fn poll_events(timeout: f64, max: i32) -> Result<Robj> {
    let events = queue::events().map_err(|e| Error::Other(e.to_string()))?;
    let timeout = if timeout.is_finite() && timeout > 0.0 {
        Duration::from_secs_f64(timeout)
    } else {
        Duration::ZERO
    };
    let max = usize::try_from(max).unwrap_or(1).max(1);
    if events.rung.swap(false, Ordering::AcqRel) {
        let mut buf = [0u8; 256];
        while events.bell.try_read(&mut buf).is_ok_and(|n| n > 0) {}
    }
    let mut rx = lock(&events.rx);
    let mut first = rx.try_recv().ok();
    if first.is_none() && !timeout.is_zero() {
        // Under load the next event usually arrives within microseconds; catching
        // it here is far cheaper than parking the thread and being woken.
        //
        // `DOORBELL_SPIN_US` sets for how many microseconds. The default is long
        // enough to catch the next message of a WebSocket conversation.
        static SPIN: OnceLock<Duration> = OnceLock::new();
        let spin_for = *SPIN.get_or_init(|| {
            let us = std::env::var("DOORBELL_SPIN_US")
                .ok()
                .and_then(|s| s.parse::<u64>().ok())
                .unwrap_or(200);
            Duration::from_micros(us)
        });
        let start = Instant::now();
        while first.is_none() && start.elapsed() < spin_for {
            first = rx.try_recv().ok();
            if first.is_none() {
                std::hint::spin_loop();
            }
        }
        if first.is_none() {
            events.waiting.store(true, Ordering::Release);
            first = runtime::runtime().ok().and_then(|rt| {
                rt.block_on(async {
                    tokio::time::timeout(timeout, rx.recv())
                        .await
                        .ok()
                        .flatten()
                })
            });
            events.waiting.store(false, Ordering::Release);
            fence(Ordering::SeqCst);
            first = first.or_else(|| rx.try_recv().ok());
        }
    }
    let Some(first) = first else {
        return Ok(Robj::from(()));
    };
    let mut taken = vec![first];
    while taken.len() < max {
        match rx.try_recv() {
            Ok(ev) => taken.push(ev),
            Err(_) => break,
        }
    }
    if !rx.is_empty() {
        events.notify.notify_one();
    }
    // Making the R objects can run R code, so let go of the channel first.
    drop(rx);
    Ok(Batch::try_from(taken)?.into())
}

/// File descriptor (socket on Windows) that becomes readable when events
/// are pending, for `later::later_fd()`.
/// @noRd
#[extendr]
fn doorbell_fd() -> Result<i32> {
    let events = queue::events().map_err(|e| Error::Other(e.to_string()))?;
    #[cfg(unix)]
    let fd = std::os::fd::AsRawFd::as_raw_fd(&events.bell);
    #[cfg(windows)]
    let fd = std::os::windows::io::AsRawSocket::as_raw_socket(&events.bell) as i32;
    Ok(fd)
}

extendr_module! {
    mod doorbell;
    fn poll_events;
    fn doorbell_fd;
    use multipart;
    use reader;
    use request;
    use router;
    use server;
    use session;
    use sse;
    use stream;
    use ws;
    use util;
}
