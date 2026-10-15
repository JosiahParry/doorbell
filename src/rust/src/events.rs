//! Events as R sees them. Each kind is a typed struct whose fields become
//! the R list's elements.

use extendr_api::prelude::*;
use extendr_api::Result;

use crate::queue::{Event, WsPayload};
use crate::request::HttpRequest;
use crate::ws::WsHandle;

#[derive(IntoList)]
struct RequestEvent {
    server: i32,
    req: Robj,
}

#[derive(IntoList)]
struct RouteEvent {
    server: i32,
    route: i32,
    req: Robj,
    params: List,
}

#[derive(IntoList)]
struct WsOpenEvent {
    server: i32,
    conn: String,
    handle: Robj,
    req: Robj,
}

#[derive(IntoList)]
struct WsMessageEvent {
    server: i32,
    conn: String,
    binary: bool,
    data: Robj,
}

#[derive(IntoList)]
struct WsCloseEvent {
    server: i32,
    conn: String,
}

#[derive(IntoList)]
struct SseCloseEvent {
    server: i32,
    stream: String,
}

/// One batch of events, grouped by kind. R handles the kinds in field
/// order, which keeps causal order: headers before their request, and a
/// WebSocket's open before its messages before its close.
#[derive(IntoList)]
pub struct Batch {
    headers: List,
    full: List,
    request: List,
    route: List,
    ws_open: List,
    ws_message: List,
    ws_close: List,
    sse_close: List,
}

impl Batch {
    pub fn new(events: Vec<Event>) -> Result<Self> {
        let mut headers = Vec::new();
        let mut full = Vec::new();
        let mut request = Vec::new();
        let mut route = Vec::new();
        let mut ws_open = Vec::new();
        let mut ws_message = Vec::new();
        let mut ws_close = Vec::new();
        let mut sse_close = Vec::new();

        for ev in events {
            match ev {
                Event::Headers { server, req } => headers.push(Robj::from(RequestEvent {
                    server,
                    req: Robj::from(HttpRequest { inner: req }),
                })),
                Event::Full { server, req } => full.push(Robj::from(RequestEvent {
                    server,
                    req: Robj::from(HttpRequest { inner: req }),
                })),
                Event::Request { server, req } => request.push(Robj::from(RequestEvent {
                    server,
                    req: Robj::from(HttpRequest { inner: req }),
                })),
                Event::Route {
                    server,
                    route: id,
                    req,
                    params,
                } => {
                    let (names, values): (Vec<String>, Vec<String>) = params.into_iter().unzip();
                    route.push(Robj::from(RouteEvent {
                        server,
                        route: id,
                        req: Robj::from(HttpRequest { inner: req }),
                        params: List::from_names_and_values(names, values)?,
                    }));
                }
                Event::WsOpen { server, conn, req } => ws_open.push(Robj::from(WsOpenEvent {
                    server,
                    conn: conn.id.to_string(),
                    handle: Robj::from(WsHandle { conn }),
                    req: Robj::from(HttpRequest { inner: req }),
                })),
                Event::WsMessage {
                    server,
                    conn,
                    message,
                } => {
                    let (binary, data) = match message {
                        WsPayload::Text(s) => (false, Robj::from(s)),
                        WsPayload::Binary(b) => (true, Robj::from(Raw::from_bytes(&b))),
                    };
                    ws_message.push(Robj::from(WsMessageEvent {
                        server,
                        conn: conn.to_string(),
                        binary,
                        data,
                    }));
                }
                Event::WsClose { server, conn } => ws_close.push(Robj::from(WsCloseEvent {
                    server,
                    conn: conn.to_string(),
                })),
                Event::SseClose { server, stream } => sse_close.push(Robj::from(SseCloseEvent {
                    server,
                    stream: stream.to_string(),
                })),
            }
        }

        Ok(Batch {
            headers: List::from_values(headers),
            full: List::from_values(full),
            request: List::from_values(request),
            route: List::from_values(route),
            ws_open: List::from_values(ws_open),
            ws_message: List::from_values(ws_message),
            ws_close: List::from_values(ws_close),
            sse_close: List::from_values(sse_close),
        })
    }
}
