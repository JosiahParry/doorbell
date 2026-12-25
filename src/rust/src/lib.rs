use std::time::Duration;

use extendr_api::prelude::*;
use extendr_api::Result;

mod cache;
mod error;
mod events;
mod filecache;
mod multipart;
mod precompressed;
mod queue;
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
    let taken = events.take(timeout, max);
    if taken.is_empty() {
        return Ok(Robj::from(()));
    }
    Ok(Robj::from(Batch::new(taken)?))
}

/// File descriptor (socket on Windows) that becomes readable when events
/// are pending, for `later::later_fd()`.
/// @noRd
#[extendr]
fn doorbell_fd() -> Result<i32> {
    let events = queue::events().map_err(|e| Error::Other(e.to_string()))?;
    Ok(events.bell_fd())
}

extendr_module! {
    mod doorbell;
    fn poll_events;
    fn doorbell_fd;
    use multipart;
    use request;
    use router;
    use server;
    use session;
    use sse;
    use stream;
    use ws;
    use util;
}
