use std::{
    collections::HashMap,
    net::SocketAddr,
    sync::{
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
        Arc, Mutex,
    },
    time::Instant,
};

use bytes::Bytes;
use extendr_api::{prelude::*, Result};
use futures_util::stream::unfold;
use http_body_util::{BodyExt, StreamBody};
use hyper::{
    body::Frame,
    header::{HeaderName, HeaderValue},
    HeaderMap, Method,
};
use tokio::sync::{mpsc, oneshot};

use crate::{
    queue::{self, Event},
    response::{BodySpec, ResponseSpec},
    runtime::lock,
    sse::{self, SseStream},
    stream::{self, CloseGuard, ResponseStream},
};

/// What R decided to do with a request.
pub enum Reply {
    /// After `Headers`: keep going and read the body.
    Proceed,
    Respond(ResponseSpec),
}

static NEXT_ID: AtomicU64 = AtomicU64::new(1);

/// Request data shared between the tokio task serving it and the R object
/// handed to the app. Immutable except for the body (filled once) and the
/// reply slot (re-armed for each round trip to R).
pub struct RequestInner {
    pub id: u64,
    pub arrived: Instant,
    /// The server that received the request.
    pub server: i32,
    pub method: Method,
    pub path: String,
    pub query: String,
    pub headers: HeaderMap,
    pub local: Option<SocketAddr>,
    pub peer: Option<SocketAddr>,
    /// Released once the response is sent: R can keep the request object
    /// alive long after, and its GC cannot see how large the body is.
    body: Mutex<Bytes>,
    pub reply: Mutex<Option<oneshot::Sender<Reply>>>,
    /// Where R asks for the body of a `stream_request()` handler.
    pub pulls: Mutex<Option<mpsc::UnboundedSender<Pull>>>,
}

impl RequestInner {
    pub fn new(
        parts: &hyper::http::request::Parts,
        server: i32,
        local: Option<SocketAddr>,
        peer: Option<SocketAddr>,
    ) -> Self {
        let path = parts.uri.path().to_string();
        let query = match parts.uri.query() {
            Some(q) => format!("?{q}"),
            None => String::new(),
        };
        // hyper's headers are slices of its 8 KB read buffer. R can keep a request
        // until the next garbage collection, and a clone would keep the buffer too.
        let headers = parts
            .headers
            .iter()
            .filter_map(|(name, value)| {
                let name = HeaderName::from_bytes(name.as_str().as_bytes()).ok()?;
                let value = HeaderValue::from_bytes(value.as_bytes()).ok()?;
                Some((name, value))
            })
            .collect();
        RequestInner {
            id: NEXT_ID.fetch_add(1, Ordering::Relaxed),
            arrived: Instant::now(),
            server,
            method: parts.method.clone(),
            path,
            query,
            headers,
            local,
            peer,
            body: Mutex::new(Bytes::new()),
            reply: Mutex::new(None),
            pulls: Mutex::new(None),
        }
    }

    fn reply(&self, r: Reply) -> bool {
        // A stream's setup function runs after this and may still read the body.
        if let Reply::Respond(spec) = &r {
            if !matches!(spec.body, BodySpec::Stream(_)) {
                self.set_body(Bytes::new());
            }
        }
        match lock(&self.reply).take() {
            Some(tx) => tx.send(r).is_ok(),
            None => false,
        }
    }

    /// Request headers with duplicates folded, sorted by lowercase name.
    pub fn folded_headers(&self) -> Vec<(&str, String)> {
        let mut out: Vec<(&str, String)> = Vec::with_capacity(self.headers.keys_len());
        for name in self.headers.keys() {
            let sep = if name == hyper::header::COOKIE {
                "; "
            } else {
                ","
            };
            let mut value = String::new();
            for v in self.headers.get_all(name) {
                let v = String::from_utf8_lossy(v.as_bytes());
                if v.is_empty() {
                    continue;
                }
                if !value.is_empty() {
                    value.push_str(sep);
                }
                value.push_str(&v);
            }
            out.push((name.as_str(), value));
        }
        out.sort_by(|a, b| a.0.cmp(b.0));
        out
    }

    pub fn header(&self, name: &str) -> Option<String> {
        let mut vals = self.headers.get_all(name).iter().peekable();
        vals.peek()?;
        let sep = if name.eq_ignore_ascii_case("cookie") {
            "; "
        } else {
            ","
        };
        Some(
            vals.map(|v| String::from_utf8_lossy(v.as_bytes()).into_owned())
                .collect::<Vec<_>>()
                .join(sep),
        )
    }

    pub fn set_body(&self, body: Bytes) {
        *lock(&self.body) = body;
    }

    pub fn body_bytes(&self) -> Bytes {
        lock(&self.body).clone()
    }
}

/// An HTTP request as seen from R. Nothing is copied into R until the app asks.
/// @noRd
#[extendr]
pub struct HttpRequest {
    pub(crate) inner: Arc<RequestInner>,
}

/// R waits for a piece of the body. Every pull gets an answer, also one that nobody
/// reads because the client left or the server stopped.
pub struct Pull {
    id: u64,
    /// `None` is a failure, and empty bytes are the end of the body.
    pub chunk: Option<Bytes>,
}

impl Drop for Pull {
    fn drop(&mut self) {
        queue::send(Event::Chunk {
            id: self.id,
            chunk: self.chunk.take(),
        });
    }
}

/// Tells R to forget a request that `onHeaders` has seen, unless the rest of
/// the request follows.
pub struct DropGuard {
    server: i32,
    id: u64,
    armed: bool,
}

impl DropGuard {
    pub fn new(req: &RequestInner) -> Self {
        DropGuard {
            server: req.server,
            id: req.id,
            armed: true,
        }
    }

    pub fn disarm(mut self) {
        self.armed = false;
    }
}

impl Drop for DropGuard {
    fn drop(&mut self) {
        if self.armed {
            queue::send(Event::Dropped {
                server: self.server,
                id: self.id,
            });
        }
    }
}

fn percent_decode(s: &str) -> String {
    percent_encoding::percent_decode_str(s)
        .decode_utf8_lossy()
        .into_owned()
}

/// Decode `a=1&b=two+words`.
fn parse_form(s: &str) -> Vec<(String, String)> {
    s.split('&')
        .filter(|pair| !pair.is_empty())
        .map(|pair| {
            let (name, value) = pair.split_once('=').unwrap_or((pair, ""));
            (
                percent_decode(&name.replace('+', " ")),
                percent_decode(&value.replace('+', " ")),
            )
        })
        .collect()
}

/// A named list of character vectors, one element per distinct name, in the
/// order the names first appear.
fn named_list(pairs: Vec<(String, String)>) -> Result<List> {
    if pairs
        .iter()
        .any(|(n, v)| n.contains('\0') || v.contains('\0'))
    {
        return Err(Error::Other("a value contains NUL".into()));
    }
    let mut index: HashMap<String, usize> = HashMap::new();
    let mut names: Vec<String> = Vec::new();
    let mut values: Vec<Vec<String>> = Vec::new();
    for (name, value) in pairs {
        match index.get(&name) {
            Some(&i) => values[i].push(value),
            None => {
                index.insert(name.clone(), names.len());
                names.push(name);
                values.push(vec![value]);
            }
        }
    }
    List::from_names_and_values(names, values)
}

/// Decode a URL-encoded form body into a named list.
/// @noRd
#[extendr]
fn parse_form_body(body: Raw) -> Result<List> {
    named_list(parse_form(&String::from_utf8_lossy(body.as_slice())))
}

fn addr_host(a: &Option<SocketAddr>) -> String {
    a.map(|a| a.ip().to_string()).unwrap_or_default()
}

fn addr_port(a: &Option<SocketAddr>) -> String {
    a.map(|a| a.port().to_string())
        .unwrap_or_else(|| "0".into())
}

#[extendr]
impl HttpRequest {
    /// Unique id of this request within the R session, as a string.
    fn id(&self) -> String {
        self.inner.id.to_string()
    }

    /// Seconds since the request arrived.
    fn elapsed(&self) -> f64 {
        self.inner.arrived.elapsed().as_secs_f64()
    }

    fn method(&self) -> &str {
        self.inner.method.as_str()
    }

    fn path(&self) -> &str {
        &self.inner.path
    }

    /// The query string including its leading `?`, or `""`.
    fn query(&self) -> &str {
        &self.inner.query
    }

    /// A single header (case-insensitive), or `NULL` if absent.
    fn header(&self, name: &str) -> Nullable<String> {
        match self.inner.header(name) {
            Some(v) => Nullable::NotNull(v),
            None => Nullable::Null,
        }
    }

    /// All headers as a named character vector with lowercase names.
    fn headers(&self) -> Result<Robj> {
        let folded = self.inner.folded_headers();
        let names: Vec<&str> = folded.iter().map(|(n, _)| *n).collect();
        let values: Vec<&str> = folded.iter().map(|(_, v)| v.as_str()).collect();
        let mut out: Robj = Strings::from_values(values).into();
        out.set_names(names)?;
        Ok(out)
    }

    /// The query string as a named list. A repeated key gives a longer
    /// character vector.
    fn query_params(&self) -> Result<List> {
        named_list(parse_form(self.inner.query.trim_start_matches('?')))
    }

    /// The cookies the client sent, as a named list.
    fn cookies(&self) -> Result<List> {
        let header = self.inner.header("cookie").unwrap_or_default();
        let pairs = header
            .split(';')
            .filter_map(|pair| pair.trim().split_once('='))
            .map(|(name, value)| {
                let value = value.trim().trim_matches('"');
                (name.trim().to_string(), percent_decode(value))
            })
            .filter(|(_, value)| !value.contains('\0'))
            .collect();
        named_list(pairs)
    }

    /// Ask for the next piece of the body. The answer is an event with this id.
    fn next_chunk(&self) -> String {
        let id = stream::next_id();
        let pull = Pull { id, chunk: None };
        if let Some(tx) = &*lock(&self.inner.pulls) {
            let _ = tx.send(pull);
        }
        id.to_string()
    }

    /// The request body as a raw vector.
    fn body(&self) -> Raw {
        Raw::from_bytes(&self.inner.body_bytes())
    }

    fn body_length(&self) -> f64 {
        self.inner.body_bytes().len() as f64
    }

    fn remote_addr(&self) -> String {
        addr_host(&self.inner.peer)
    }

    fn remote_port(&self) -> String {
        addr_port(&self.inner.peer)
    }

    /// The CGI-style variables of a Rook request environment.
    /// Returns `list(vars, headers, has_body)`. One character vector costs less
    /// than an R object per variable.
    fn rook_vars(&self) -> Result<List> {
        let r = &self.inner;
        let folded = r.folded_headers();
        let n = 12 + folded.len();
        let mut names: Vec<String> = Vec::with_capacity(n);
        let mut values: Vec<String> = Vec::with_capacity(n);
        let mut push = |k: &str, v: &str| {
            names.push(k.to_string());
            values.push(v.to_string());
        };
        push("REQUEST_METHOD", r.method.as_str());
        push("SCRIPT_NAME", "");
        push("PATH_INFO", &r.path);
        push("QUERY_STRING", &r.query);
        push("rook.version", "1.1-0");
        push("rook.url_scheme", "http");
        push("SERVER_NAME", &addr_host(&r.local));
        push("SERVER_PORT", &addr_port(&r.local));
        push("REMOTE_ADDR", &addr_host(&r.peer));
        push("REMOTE_PORT", &addr_port(&r.peer));
        for (name, value) in &folded {
            let cgi: String = name
                .chars()
                .map(|c| {
                    if c == '-' {
                        '_'
                    } else {
                        c.to_ascii_uppercase()
                    }
                })
                .collect();
            push(&format!("HTTP_{cgi}"), value);
            match *name {
                "content-type" => push("CONTENT_TYPE", value),
                "content-length" => push("CONTENT_LENGTH", value),
                _ => {}
            }
        }
        let mut vars: Robj = Strings::from_values(values).into();
        vars.set_names(names)?;

        let hnames: Vec<&str> = folded.iter().map(|(n, _)| *n).collect();
        let mut headers: Robj = Strings::from_values(folded.iter().map(|(_, v)| v.as_str())).into();
        headers.set_names(hnames)?;

        List::from_names_and_values(
            ["vars", "headers", "has_body"],
            [vars, headers, (!r.body_bytes().is_empty()).into()],
        )
    }

    /// Send the response. Accepts a Rook-style response list.
    /// Returns `FALSE` if the client already went away.
    fn respond(&self, response: Robj) -> Result<bool> {
        let spec = ResponseSpec::from_robj(&response)?;
        Ok(self.inner.reply(Reply::Respond(spec)))
    }

    /// `respond()` for the fields of a response, which saves unpacking the list.
    fn send(&self, status: Robj, headers: Robj, body: Robj) -> Result<bool> {
        let spec = ResponseSpec::from_parts(&status, &headers, &body)?;
        Ok(self.inner.reply(Reply::Respond(spec)))
    }

    /// Answer with an event stream and return its handle. The response
    /// headers go out now; events follow as they are sent.
    fn start_sse(&self, response: Robj) -> Result<SseStream> {
        let mut spec = ResponseSpec::from_robj(&response)?;
        for (name, value) in sse::SSE_HEADERS {
            if !spec
                .headers
                .iter()
                .any(|(n, _)| n.eq_ignore_ascii_case(name))
            {
                spec.headers.push((name.into(), value.into()));
            }
        }
        let (tx, rx) = mpsc::unbounded_channel();
        let open = Arc::new(AtomicBool::new(true));
        let buffered = Arc::new(AtomicUsize::new(0));
        let id = stream::next_id();
        let guard = CloseGuard {
            server: self.inner.server,
            id,
            open: open.clone(),
        };
        let mut handle = SseStream {
            id,
            tx: Some(tx),
            open,
            buffered: buffered.clone(),
            callbacks: Vec::new(),
        };
        let frames = unfold((rx, guard), move |(mut rx, guard)| {
            let buffered = buffered.clone();
            async move {
                match tokio::time::timeout(sse::KEEPALIVE, rx.recv()).await {
                    Ok(Some(bytes)) => {
                        buffered.fetch_sub(bytes.len(), Ordering::Relaxed);
                        Some((Ok(Frame::data(bytes)), (rx, guard)))
                    }
                    Ok(None) => None,
                    Err(_) => Some((sse::keepalive_frame(), (rx, guard))),
                }
            }
        });
        spec.body = BodySpec::Stream(BodyExt::boxed_unsync(StreamBody::new(frames)));
        if !self.inner.reply(Reply::Respond(spec)) {
            handle.close();
        }
        Ok(handle)
    }

    /// Answer with a streamed body and return its handle. `response` gives
    /// the status and headers, which go out now; chunks follow as they are
    /// written.
    fn start_stream(&self, response: Robj) -> Result<ResponseStream> {
        let mut spec = ResponseSpec::from_robj(&response)?;
        let (tx, rx) = mpsc::unbounded_channel();
        let open = Arc::new(AtomicBool::new(true));
        let buffered = Arc::new(AtomicUsize::new(0));
        let id = stream::next_id();
        let guard = CloseGuard {
            server: self.inner.server,
            id,
            open: open.clone(),
        };
        let mut handle = ResponseStream {
            id,
            tx: Some(tx),
            open,
            buffered: buffered.clone(),
            callbacks: Vec::new(),
        };
        let frames = unfold(
            (rx, guard, buffered),
            |(mut rx, guard, buffered)| async move {
                let bytes = rx.recv().await?;
                buffered.fetch_sub(bytes.len(), Ordering::Relaxed);
                let frame: std::result::Result<Frame<Bytes>, std::io::Error> =
                    Ok(Frame::data(bytes));
                Some((frame, (rx, guard, buffered)))
            },
        );
        spec.body = BodySpec::Stream(BodyExt::boxed_unsync(StreamBody::new(frames)));
        if !self.inner.reply(Reply::Respond(spec)) {
            handle.close();
        }
        Ok(handle)
    }

    /// After `onHeaders`: continue reading the body.
    fn proceed(&self) -> bool {
        self.inner.reply(Reply::Proceed)
    }
}

extendr_module! {
    mod request;
    fn parse_form_body;
    impl HttpRequest;
}
