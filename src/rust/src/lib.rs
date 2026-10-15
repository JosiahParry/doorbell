use std::time::Duration;

use extendr_api::prelude::*;
use extendr_api::Result;

mod error;
mod filecache;
mod queue;
mod request;
mod response;
mod runtime;
mod server;
mod statics;
mod util;
mod ws;

use queue::{Event, WsPayload};
use request::HttpRequest;
use ws::WsHandle;

fn event_to_robj(ev: Event) -> Result<Robj> {
    let list = match ev {
        Event::Headers { server, req } => List::from_names_and_values(
            ["type", "server", "req"],
            [r!("headers"), r!(server), HttpRequest { inner: req }.into()],
        )?,
        Event::Request { server, req } => List::from_names_and_values(
            ["type", "server", "req"],
            [r!("request"), r!(server), HttpRequest { inner: req }.into()],
        )?,
        Event::WsOpen { server, conn, req } => List::from_names_and_values(
            ["type", "server", "conn", "handle", "req"],
            [
                r!("ws_open"),
                r!(server),
                r!(conn.id.to_string()),
                WsHandle { conn }.into(),
                HttpRequest { inner: req }.into(),
            ],
        )?,
        Event::WsMessage {
            server,
            conn,
            message,
        } => {
            let (binary, data): (bool, Robj) = match message {
                WsPayload::Text(s) => (false, r!(s)),
                WsPayload::Binary(b) => (true, Raw::from_bytes(&b).into()),
            };
            List::from_names_and_values(
                ["type", "server", "conn", "binary", "data"],
                [r!("ws_message"), r!(server), r!(conn.to_string()), r!(binary), data],
            )?
        }
        Event::WsClose { server, conn } => List::from_names_and_values(
            ["type", "server", "conn"],
            [r!("ws_close"), r!(server), r!(conn.to_string())],
        )?,
    };
    Ok(list.into())
}

/// Take up to `max` pending events, waiting up to `timeout` seconds for
/// the first one. Returns a list of events (possibly empty).
#[extendr]
fn poll_events(timeout: f64, max: i32) -> Result<List> {
    let events = queue::events().map_err(|e| Error::Other(e.to_string()))?;
    let timeout = if timeout.is_finite() && timeout > 0.0 {
        Duration::from_secs_f64(timeout)
    } else {
        Duration::ZERO
    };
    let max = usize::try_from(max).unwrap_or(1).max(1);
    let taken = events.take(timeout, max);
    let mut out = Vec::with_capacity(taken.len());
    for ev in taken {
        out.push(event_to_robj(ev)?);
    }
    Ok(List::from_values(out))
}

/// File descriptor (socket on Windows) that becomes readable when events
/// are pending, for `later::later_fd()`.
#[extendr]
fn doorbell_fd() -> Result<i32> {
    let events = queue::events().map_err(|e| Error::Other(e.to_string()))?;
    Ok(events.bell_fd())
}

extendr_module! {
    mod httprs;
    fn poll_events;
    fn doorbell_fd;
    use request;
    use server;
    use ws;
    use util;
}
