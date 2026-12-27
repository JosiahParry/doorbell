//! Reads server-sent events from a URL, or from an event channel in this R process.
//!
//! A tokio task holds the connection, connects again when it ends, and puts each
//! event in an inbox. R takes them from there in batches.

use std::{
    collections::VecDeque,
    error::Error as _,
    sync::{Arc, LazyLock, Mutex},
    time::Duration,
};

use bytes::{Buf, Bytes, BytesMut};
use extendr_api::{prelude::*, Result};
use http_body_util::{BodyExt, Empty};
use hyper::{
    header::{
        HeaderMap, HeaderName, HeaderValue, ACCEPT, CACHE_CONTROL, CONTENT_TYPE, LOCATION,
        USER_AGENT,
    },
    Request, StatusCode, Uri,
};
use hyper_rustls::{HttpsConnector, HttpsConnectorBuilder};
use hyper_util::{
    client::legacy::{connect::HttpConnector, Client},
    rt::TokioExecutor,
};
use memchr::{memchr, memchr2};
use serde::de::IgnoredAny;
use tokio::{sync::Notify, task::AbortHandle};
use tokio_util::codec::Decoder;

use crate::{
    queue::{self, Event},
    response::header_value,
    runtime::{lock, runtime},
    stream::next_id,
    util::is_nested_deeper,
};

/// Bytes of events that may wait for R before the task stops reading the connection.
const MAX_WAITING: usize = 2_000_000;

/// The largest event. A server that never ends one would fill the memory.
const MAX_EVENT: usize = 64_000_000;

/// The wait before connecting again, unless the server sends `retry`.
const RETRY: Duration = Duration::from_secs(1);

/// The wait after the first failed attempt. Each further failure doubles it.
const FIRST_WAIT: Duration = Duration::from_millis(100);
const LONGEST_WAIT: Duration = Duration::from_secs(10);

const MAX_REDIRECTS: usize = 10;

const LAST_EVENT_ID: HeaderName = HeaderName::from_static("last-event-id");

pub(crate) struct Message {
    name: String,
    data: String,
    id: Option<String>,
    /// `data` is a JSON array or object.
    is_json: bool,
}

impl Message {
    pub(crate) fn new(name: Option<&str>, data: String, id: Option<String>) -> Self {
        // R strings can't contain NUL.
        let data = if data.contains('\0') {
            data.replace('\0', "")
        } else {
            data
        };
        Message {
            name: name.filter(|n| !n.is_empty()).unwrap_or("message").into(),
            is_json: data.starts_with(['{', '['])
                && serde_json::from_str::<IgnoredAny>(&data).is_ok()
                && !is_nested_deeper(data.as_bytes(), 500),
            data,
            id: id.filter(|id| !id.is_empty()),
        }
    }

    /// Roughly how much memory it takes.
    fn size(&self) -> usize {
        let id = self.id.as_ref().map_or(0, String::len);
        size_of::<Self>() + self.name.len() + self.data.len() + id
    }
}

/// Events that wait for R.
#[derive(Default)]
struct Waiting {
    messages: VecDeque<Message>,
    bytes: usize,
    /// R works on a batch, or will.
    is_announced: bool,
    /// Why the task gave up. R hears it after the last event.
    problem: Option<String>,
}

pub(crate) struct Inbox {
    id: u64,
    waiting: Mutex<Waiting>,
    room: Notify,
}

impl Inbox {
    pub(crate) fn push(&self, message: Message) {
        let mut waiting = lock(&self.waiting);
        waiting.bytes += message.size();
        waiting.messages.push_back(message);
        if !std::mem::replace(&mut waiting.is_announced, true) {
            queue::send(Event::Incoming { reader: self.id });
        }
    }
}

/// Splits a response into events, as the HTML standard defines them.
#[derive(Default)]
struct Parser {
    /// Bytes at the start of the buffer that contain no line end.
    seen: usize,
    /// The last line ended with `\r`, so a `\n` that follows belongs to it.
    after_cr: bool,
    has_started: bool,
    name: String,
    data: Option<String>,
    id: Option<String>,
    /// The last `id` of a complete event.
    last_id: Option<String>,
    retry: Option<Duration>,
}

impl Decoder for Parser {
    type Item = Message;
    type Error = std::io::Error;

    fn decode(&mut self, buffer: &mut BytesMut) -> std::io::Result<Option<Message>> {
        loop {
            if self.after_cr && !buffer.is_empty() {
                self.after_cr = false;
                if buffer[0] == b'\n' {
                    buffer.advance(1);
                }
            }
            let Some(end) = memchr2(b'\n', b'\r', &buffer[self.seen..]) else {
                self.seen = buffer.len();
                return Ok(None);
            };
            let line = buffer.split_to(self.seen + end);
            self.seen = 0;
            self.after_cr = buffer[0] == b'\r';
            buffer.advance(1);
            let mut line = &line[..];
            if !std::mem::replace(&mut self.has_started, true) {
                line = line.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(line);
            }
            if line.is_empty() {
                let id = self.id.take();
                if id.is_some() {
                    self.last_id.clone_from(&id);
                }
                let name = std::mem::take(&mut self.name);
                if let Some(data) = self.data.take() {
                    return Ok(Some(Message::new(Some(&name), data, id)));
                }
                continue;
            }
            let (field, value) = match memchr(b':', line) {
                Some(at) => (&line[..at], &line[at + 1..]),
                None => (line, &[][..]),
            };
            let value = String::from_utf8_lossy(value.strip_prefix(b" ").unwrap_or(value));
            match field {
                b"data" => match &mut self.data {
                    Some(data) => {
                        data.push('\n');
                        data.push_str(&value);
                    }
                    None => self.data = Some(value.into_owned()),
                },
                b"event" => self.name = value.replace('\0', ""),
                b"id" if !value.contains('\0') => {
                    self.id = Some(value.into_owned());
                }
                b"retry" if value.bytes().all(|b| b.is_ascii_digit()) => {
                    self.retry = value.parse().ok().map(Duration::from_millis).or(self.retry);
                }
                _ => {}
            }
        }
    }
}

type HttpClient = Client<HttpsConnector<HttpConnector>, Empty<Bytes>>;

/// One client for all readers. It loads the system's certificates on first use.
#[allow(deprecated, reason = "the alternative to ring needs more build tools")]
static CLIENT: LazyLock<std::io::Result<HttpClient>> = LazyLock::new(|| {
    let mut http = HttpConnector::new();
    http.enforce_http(false);
    http.set_nodelay(true);
    http.set_connect_timeout(Some(Duration::from_secs(30)));
    // The only sign that a server lost its power or its network.
    http.set_keepalive(Some(Duration::from_secs(30)));
    http.set_keepalive_interval(Some(Duration::from_secs(10)));
    http.set_keepalive_retries(Some(3));
    let https = HttpsConnectorBuilder::new()
        .with_provider_and_platform_verifier(rustls::crypto::ring::default_provider())?
        .https_or_http()
        .enable_http1()
        .wrap_connector(http);
    Ok(Client::builder(TokioExecutor::new()).build(https))
});

/// How a connection ended.
enum End {
    /// The server closed the stream, which is normal.
    Closed,
    /// The next attempt may work.
    Failed(String),
    /// The next attempt would fail too.
    Refused(String),
}

fn parse_url(url: &str) -> Option<Uri> {
    url.parse().ok().filter(|uri: &Uri| {
        matches!(uri.scheme_str(), Some("http" | "https")) && uri.host().is_some()
    })
}

/// A batch of events, with one element per event in each field.
#[derive(IntoList)]
struct Messages {
    name: Vec<String>,
    data: Vec<String>,
    id: Vec<Option<String>>,
    is_json: Vec<bool>,
}

/// Reads events until R closes it.
/// @noRd
#[extendr]
pub struct EventReader {
    /// `None` after R closes the reader, so that a channel forgets it.
    inbox: Option<Arc<Inbox>>,
    /// Holds the connection to a URL.
    task: Option<AbortHandle>,
}

impl Default for Inbox {
    fn default() -> Self {
        Inbox {
            id: next_id(),
            waiting: Mutex::default(),
            room: Notify::new(),
        }
    }
}

impl From<Arc<Inbox>> for EventReader {
    fn from(inbox: Arc<Inbox>) -> Self {
        EventReader {
            inbox: Some(inbox),
            task: None,
        }
    }
}

#[extendr]
impl EventReader {
    /// Subscribe to `url`. `names` and `values` are the request's headers.
    fn new(url: &str, names: Vec<String>, values: Vec<String>) -> Result<Self> {
        let source = parse_url(url)
            .ok_or_else(|| Error::Other("`source` must start with http:// or https://".into()))?;
        let defaults: HeaderMap = [
            (ACCEPT, "text/event-stream"),
            (CACHE_CONTROL, "no-cache"),
            (USER_AGENT, concat!("doorbell/", env!("CARGO_PKG_VERSION"))),
        ]
        .into_iter()
        .map(|(name, value)| (name, HeaderValue::from_static(value)))
        .collect();
        let mut given = defaults.clone();
        for (name, value) in names.iter().zip(&values) {
            let (name, value) = HeaderName::from_bytes(name.as_bytes())
                .ok()
                .zip(header_value(value))
                .ok_or_else(|| Error::Other(format!("the header `{name}` is invalid")))?;
            given.insert(name, value);
        }
        // R waits for events on this channel.
        queue::events().map_err(|e| Error::Other(e.to_string()))?;
        let runtime = runtime().map_err(|e| Error::Other(e.to_string()))?;

        let inbox = Arc::new(Inbox::default());
        let mut reader = EventReader::from(inbox.clone());
        let task = runtime.spawn(async move {
            let describe = |problem: String| {
                // Without the password and the query, which can contain a key.
                let server = source.authority().map_or("", |s| s.as_str());
                format!(
                    "can't read events from {}://{}{}: {problem}",
                    source.scheme_str().unwrap_or_default(),
                    server.rsplit('@').next().unwrap_or_default(),
                    source.path()
                )
            };
            let mut parser = Parser::default();
            let mut failures = 0;
            loop {
                let end = 'connection: {
                    let client = match &*CLIENT {
                        Ok(client) => client,
                        Err(e) => break 'connection End::Refused(e.to_string()),
                    };
                    let mut url = source.clone();
                    let mut headers = given.clone();
                    match parser.last_id.as_deref() {
                        // The server took the id back.
                        Some("") => {
                            headers.remove(LAST_EVENT_ID);
                        }
                        id => {
                            if let Some(id) = id.and_then(header_value) {
                                headers.insert(LAST_EVENT_ID, id);
                            }
                        }
                    }
                    let mut redirects = 0;
                    let mut body = loop {
                        let mut request = Request::new(Empty::new());
                        *request.uri_mut() = url.clone();
                        *request.headers_mut() = headers.clone();
                        let response = match client.request(request).await {
                            Ok(response) => response,
                            Err(e) => {
                                // The first cause says more than "client error (Connect)".
                                let mut cause = e.source();
                                while let Some(deeper) = cause.and_then(|c| c.source()) {
                                    cause = Some(deeper);
                                }
                                let problem = cause.map_or(e.to_string(), |c| c.to_string());
                                break 'connection End::Failed(problem);
                            }
                        };
                        let status = response.status();
                        let header = |name| response.headers().get(name)?.to_str().ok();
                        if status.is_redirection() {
                            redirects += 1;
                            let next = header(LOCATION).and_then(|to| {
                                let to = to.split('#').next()?;
                                if to.parse::<Uri>().is_ok_and(|to| to.scheme().is_some()) {
                                    return parse_url(to);
                                }
                                let scheme = url.scheme_str()?;
                                if to.starts_with("//") {
                                    return parse_url(&format!("{scheme}:{to}"));
                                }
                                let (path, query) = to.split_at(to.find('?').unwrap_or(to.len()));
                                let path = if path.is_empty() {
                                    url.path().to_string()
                                } else if path.starts_with('/') {
                                    path.to_string()
                                } else {
                                    format!("{}/{path}", url.path().rsplit_once('/')?.0)
                                };
                                let mut parts = Vec::new();
                                for part in path.split('/') {
                                    match part {
                                        "." => {}
                                        ".." if parts.len() > 1 => {
                                            parts.pop();
                                        }
                                        ".." => {}
                                        _ => parts.push(part),
                                    }
                                }
                                let path = parts.join("/");
                                parse_url(&format!("{scheme}://{}{path}{query}", url.authority()?))
                            });
                            let Some(next) = next.filter(|_| redirects <= MAX_REDIRECTS) else {
                                let problem = format!("{status}, which leads nowhere");
                                break 'connection End::Refused(problem);
                            };
                            // The headers can contain a key for this server alone.
                            let is_same_server = next.host() == url.host()
                                && next.port_u16() == url.port_u16()
                                && (next.scheme() == url.scheme()
                                    || next.scheme_str() == Some("https"));
                            if !is_same_server {
                                let id = headers.remove(LAST_EVENT_ID);
                                headers = defaults.clone();
                                headers.extend(id.map(|id| (LAST_EVENT_ID, id)));
                            }
                            url = next;
                            continue;
                        }
                        let is_stream = header(CONTENT_TYPE)
                            .and_then(|t| t.split(';').next())
                            .is_some_and(|t| t.trim().eq_ignore_ascii_case("text/event-stream"));
                        break 'connection match status {
                            StatusCode::OK if is_stream => break response.into_body(),
                            StatusCode::OK => {
                                End::Refused("the response isn't text/event-stream".into())
                            }
                            StatusCode::REQUEST_TIMEOUT | StatusCode::TOO_MANY_REQUESTS => {
                                End::Failed(status.to_string())
                            }
                            _ if status.is_server_error() => End::Failed(status.to_string()),
                            _ => End::Refused(status.to_string()),
                        };
                    };
                    parser = Parser {
                        last_id: parser.last_id,
                        retry: parser.retry,
                        ..Parser::default()
                    };
                    let mut buffer = BytesMut::new();
                    while let Some(Ok(frame)) = body.frame().await {
                        let Ok(bytes) = frame.into_data() else {
                            continue;
                        };
                        buffer.extend_from_slice(&bytes);
                        while let Ok(Some(message)) = parser.decode(&mut buffer) {
                            inbox.push(message);
                        }
                        if buffer.len() + parser.data.as_ref().map_or(0, String::len) > MAX_EVENT {
                            let problem = "an event is larger than 64 MB".into();
                            break 'connection End::Refused(problem);
                        }
                        while lock(&inbox.waiting).bytes >= MAX_WAITING {
                            inbox.room.notified().await;
                        }
                    }
                    End::Closed
                };
                let wait = match end {
                    End::Closed => {
                        failures = 0;
                        parser.retry.unwrap_or(RETRY).max(FIRST_WAIT)
                    }
                    End::Failed(problem) => {
                        failures += 1;
                        // A server that restarts is often back before that.
                        if failures == 4 {
                            queue::send(Event::ReaderProblem {
                                reader: inbox.id,
                                text: describe(format!("{problem}. Trying again.")),
                                is_over: false,
                            });
                        }
                        (FIRST_WAIT * 2u32.pow(failures.min(8) - 1))
                            .min(LONGEST_WAIT)
                            .max(parser.retry.unwrap_or_default())
                    }
                    End::Refused(problem) => {
                        let text = describe(problem);
                        let mut waiting = lock(&inbox.waiting);
                        if waiting.is_announced {
                            waiting.problem = Some(text);
                        } else {
                            queue::send(Event::ReaderProblem {
                                reader: inbox.id,
                                text,
                                is_over: true,
                            });
                        }
                        return;
                    }
                };
                tokio::time::sleep(wait).await;
            }
        });
        reader.task = Some(task.abort_handle());
        Ok(reader)
    }

    fn id(&self) -> String {
        self.inbox.as_ref().map_or(0, |inbox| inbox.id).to_string()
    }

    /// Take up to `max` events.
    fn take(&self, max: i32) -> Robj {
        let Some(inbox) = &self.inbox else {
            return ().into();
        };
        let mut waiting = lock(&inbox.waiting);
        let n = usize::try_from(max).unwrap_or_default();
        let n = waiting.messages.len().min(n);
        let taken: Vec<Message> = waiting.messages.drain(..n).collect();
        waiting.bytes -= taken.iter().map(Message::size).sum::<usize>();
        // Making the R objects can run R code, so let go of the inbox first.
        drop(waiting);
        inbox.room.notify_one();
        let mut batch = Messages {
            name: Vec::with_capacity(n),
            data: Vec::with_capacity(n),
            id: Vec::with_capacity(n),
            is_json: Vec::with_capacity(n),
        };
        for message in taken {
            batch.name.push(message.name);
            batch.data.push(message.data);
            batch.id.push(message.id);
            batch.is_json.push(message.is_json);
        }
        batch.into()
    }

    /// R is done with a batch. If more events wait, they come after the requests
    /// that arrived in the meantime.
    fn finish_batch(&self) {
        let Some(inbox) = &self.inbox else {
            return;
        };
        let mut waiting = lock(&inbox.waiting);
        waiting.is_announced = !waiting.messages.is_empty();
        if waiting.is_announced {
            queue::send(Event::Incoming { reader: inbox.id });
        } else if let Some(text) = waiting.problem.take() {
            queue::send(Event::ReaderProblem {
                reader: inbox.id,
                text,
                is_over: true,
            });
        }
    }

    /// Close the connection.
    fn close(&mut self) {
        self.inbox = None;
        if let Some(task) = &self.task {
            task.abort();
        }
    }
}

impl Drop for EventReader {
    fn drop(&mut self) {
        self.close();
    }
}

extendr_module! {
    mod reader;
    impl EventReader;
}
