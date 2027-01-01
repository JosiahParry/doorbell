//! Events as R sees them. Each event type is a struct whose fields become
//! the R list's elements.

use std::sync::Arc;

use extendr_api::{prelude::*, Result};

use crate::{
    queue::{Event, WsPayload},
    request::{HttpRequest, RequestInner},
    router::{Param, Params},
    runtime::lock,
    ws::WsHandle,
};

/// Requests have one element per request in each field: under load, a list per
/// request costs more than answering it.
#[derive(IntoList)]
struct RequestEvents {
    server: Vec<i32>,
    req: List,
}

#[derive(IntoList)]
struct RouteEvents {
    server: Vec<i32>,
    route: Vec<i32>,
    req: List,
    params: List,
}

#[derive(IntoList)]
struct DroppedEvent {
    server: i32,
    id: String,
}

#[derive(IntoList)]
struct WsOpenEvent {
    server: i32,
    conn: String,
    handle: Robj,
    req: Robj,
    route: i32,
    params: List,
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
struct StreamRoomEvent {
    stream: String,
}

#[derive(IntoList)]
struct StreamCloseEvent {
    server: i32,
    stream: String,
}

#[derive(IntoList)]
struct IncomingEvent {
    reader: String,
}

#[derive(IntoList)]
struct ReaderProblemEvent {
    reader: String,
    text: String,
    is_over: bool,
}

/// `data` is `NULL` after the last chunk, and when `failed`.
#[derive(IntoList)]
struct ChunkEvent {
    id: String,
    failed: bool,
    data: Robj,
}

/// One batch of events, grouped by type. R handles the types in list
/// order, which keeps causal order: headers before their request, and a
/// WebSocket's open before its messages before its close.
pub struct Batch(List);

#[derive(Default)]
struct Requests {
    server: Vec<i32>,
    req: Vec<Robj>,
}

impl Requests {
    fn push(&mut self, server: i32, req: Arc<RequestInner>) {
        self.server.push(server);
        self.req.push(Robj::from(HttpRequest { inner: req }));
    }

    fn into_robj(self) -> Robj {
        if self.req.is_empty() {
            return Robj::from(());
        }
        Robj::from(RequestEvents {
            server: self.server,
            req: List::from_values(self.req),
        })
    }
}

impl TryFrom<Vec<Event>> for Batch {
    type Error = Error;

    fn try_from(events: Vec<Event>) -> Result<Self> {
        let mut headers = Requests::default();
        let mut full = Requests::default();
        let mut request = Requests::default();
        let mut dropped = Vec::new();
        let (mut servers, mut routes) = (Vec::new(), Vec::new());
        let (mut reqs, mut matched) = (Vec::new(), Vec::new());
        let no_params = Robj::from(List::new(0));
        let mut ws_open = Vec::new();
        let mut ws_message = Vec::new();
        let mut ws_close = Vec::new();
        let mut stream_room = Vec::new();
        let mut stream_close = Vec::new();
        let mut chunks = Vec::new();
        let mut incoming = Vec::new();
        let mut reader_problem = Vec::new();

        for ev in events {
            // The client of a read-only request left before R started on it.
            if let Event::Headers { req, .. }
            | Event::Request { req, .. }
            | Event::Full { req, .. }
            | Event::Route { req, .. } = &ev
            {
                let waits = lock(&req.reply).as_ref().is_some_and(|tx| !tx.is_closed());
                if req.method.is_safe() && !waits {
                    continue;
                }
            }
            match ev {
                Event::Headers { server, req } => headers.push(server, req),
                Event::Full { server, req } => full.push(server, req),
                Event::Request { server, req } => request.push(server, req),
                Event::Route {
                    server,
                    route,
                    req,
                    params,
                } => {
                    servers.push(server);
                    routes.push(route);
                    reqs.push(Robj::from(HttpRequest { inner: req }));
                    matched.push(if params.is_empty() {
                        no_params.clone()
                    } else {
                        Robj::from(params_list(params)?)
                    });
                }
                Event::Dropped { server, id } => dropped.push(Robj::from(DroppedEvent {
                    server,
                    id: id.to_string(),
                })),
                Event::WsOpen {
                    server,
                    conn,
                    req,
                    route,
                    params,
                } => ws_open.push(Robj::from(WsOpenEvent {
                    server,
                    conn: conn.id.to_string(),
                    handle: Robj::from(WsHandle { conn }),
                    req: Robj::from(HttpRequest { inner: req }),
                    route,
                    params: params_list(params)?,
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
                Event::Chunk { id, chunk } => chunks.push(Robj::from(ChunkEvent {
                    id: id.to_string(),
                    failed: chunk.is_none(),
                    data: match chunk {
                        Some(bytes) if !bytes.is_empty() => Raw::from_bytes(&bytes).into(),
                        _ => ().into(),
                    },
                })),
                Event::Incoming { reader } => incoming.push(Robj::from(IncomingEvent {
                    reader: reader.to_string(),
                })),
                Event::ReaderProblem {
                    reader,
                    text,
                    is_over,
                } => reader_problem.push(Robj::from(ReaderProblemEvent {
                    reader: reader.to_string(),
                    text,
                    is_over,
                })),
                Event::StreamRoom { stream } => stream_room.push(Robj::from(StreamRoomEvent {
                    stream: stream.to_string(),
                })),
                Event::StreamClose { server, stream } => {
                    stream_close.push(Robj::from(StreamCloseEvent {
                        server,
                        stream: stream.to_string(),
                    }))
                }
            }
        }

        let route = if routes.is_empty() {
            Robj::from(())
        } else {
            Robj::from(RouteEvents {
                server: servers,
                route: routes,
                req: List::from_values(reqs),
                params: List::from_values(matched),
            })
        };
        // Most batches have one type, and R visits each element.
        let types = [
            ("headers", headers.into_robj()),
            ("full", full.into_robj()),
            ("request", request.into_robj()),
            ("dropped", group(dropped)),
            ("route", route),
            ("ws_open", group(ws_open)),
            ("ws_message", group(ws_message)),
            ("ws_close", group(ws_close)),
            ("stream_room", group(stream_room)),
            ("stream_close", group(stream_close)),
            ("chunk", group(chunks)),
            ("incoming", group(incoming)),
            ("reader_problem", group(reader_problem)),
        ];
        Ok(Batch(List::from_pairs(
            types
                .into_iter()
                .filter(|(_, events)| !events.is_null())
                .collect::<Vec<_>>(),
        )))
    }
}

impl From<Batch> for Robj {
    fn from(batch: Batch) -> Self {
        batch.0.into()
    }
}

/// One type's events as a list, or `NULL` when there are none, so a batch
/// of one event allocates one list, not eight.
fn group(events: Vec<Robj>) -> Robj {
    if events.is_empty() {
        Robj::from(())
    } else {
        Robj::from(List::from_values(events))
    }
}

fn params_list(params: Params) -> Result<List> {
    let (names, values): (Vec<String>, Vec<Param>) = params.into_iter().unzip();
    List::from_names_and_values(names, values)
}
