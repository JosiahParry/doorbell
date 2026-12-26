use std::path::PathBuf;

use bytes::Bytes;
use extendr_api::prelude::*;
use futures_util::StreamExt;
use http_body_util::{combinators::UnsyncBoxBody, BodyExt, Empty, Full, StreamBody};
use hyper::{
    body::Frame,
    header::{HeaderName, HeaderValue, CONTENT_LENGTH, CONTENT_TYPE},
    Response, StatusCode,
};
use tokio_util::io::ReaderStream;

use crate::{
    error::{Error, Result},
    stream::Streaming,
    util::to_utf8,
};

pub type Body = UnsyncBoxBody<Bytes, std::io::Error>;

pub enum BodySpec {
    Empty,
    Bytes(Bytes),
    File {
        path: PathBuf,
        /// For files doorbell deletes after the response.
        remove: Option<RemoveOnDrop>,
    },
    /// A body that is produced over time, e.g. server-sent events.
    Stream(Body),
}

/// A response produced by R, detached from any R object so it can cross
/// back to the tokio workers.
pub struct ResponseSpec {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: BodySpec,
}

pub fn scalar_to_string(x: &Robj) -> Option<String> {
    if let Some(s) = to_utf8(x)
        .as_str_vector()
        .and_then(|v| v.first().map(|s| s.to_string()))
    {
        return Some(s);
    }
    if let Some(i) = x.as_integer() {
        return Some(i.to_string());
    }
    if let Some(d) = x.as_real() {
        if d.fract() == 0.0 && d.abs() < 1e15 {
            return Some(format!("{}", d as i64));
        }
        return Some(d.to_string());
    }
    let b = bool::try_from(x).ok()?;
    Some(if b { "TRUE" } else { "FALSE" }.to_string())
}

/// The elements of a character vector, one per line.
fn join_lines(text: &[&str]) -> Bytes {
    match text {
        [one] => Bytes::copy_from_slice(one.as_bytes()),
        many => Bytes::from(many.join("\n")),
    }
}

/// A header value. Bytes over 127 are allowed, control characters are not.
pub fn header_value(value: &str) -> Option<HeaderValue> {
    HeaderValue::from_bytes(value.as_bytes()).ok()
}

impl ResponseSpec {
    pub fn error(status: u16, msg: &str) -> Self {
        ResponseSpec {
            status,
            headers: vec![("Content-Type".into(), "text/plain; charset=UTF-8".into())],
            body: BodySpec::Bytes(Bytes::from(format!("{msg}\n"))),
        }
    }

    fn ok(content_type: &str, body: Bytes) -> Self {
        ResponseSpec {
            status: 200,
            headers: vec![("Content-Type".into(), content_type.into())],
            body: BodySpec::Bytes(body),
        }
    }

    /// Parse a Rook-style response: `list(status, headers, body)`.
    pub fn from_robj(x: &Robj) -> Result<Self> {
        // Bare bodies from route handlers: a string or a raw vector.
        if !x.is_list() {
            if let Ok(raw) = Raw::try_from(x) {
                return Ok(Self::ok(
                    "application/octet-stream",
                    Bytes::copy_from_slice(raw.as_slice()),
                ));
            }
            if let Some(text) = to_utf8(x).as_str_vector() {
                return Ok(Self::ok("text/plain; charset=UTF-8", join_lines(&text)));
            }
        }
        let list = List::try_from(x)
            .map_err(|_| Error::Response("expected a list with `status`".into()))?;
        let null = Robj::from(());
        let (mut status, mut headers, mut body) = (null.clone(), null.clone(), null);
        for (name, value) in list.iter() {
            match name {
                "status" => status = value,
                "headers" => headers = value,
                "body" => body = value,
                _ => {}
            }
        }
        if status.is_null() {
            return Err(Error::Response("missing `status`".into()));
        }
        Self::from_parts(&status, &headers, &body)
    }

    pub fn from_parts(status: &Robj, headers: &Robj, body: &Robj) -> Result<Self> {
        let status = status
            .as_integer()
            .map(f64::from)
            .or_else(|| status.as_real())
            .ok_or_else(|| Error::Response("`status` must be a number".into()))?;
        if !(100.0..=999.0).contains(&status) {
            return Err(Error::Response(format!("invalid status code {status}")));
        }
        // From a named list or a named character vector. Entries without a name or
        // a scalar value are skipped.
        let named = headers
            .names()
            .into_iter()
            .flat_map(|names| names.enumerate())
            .filter(|(_, name)| !name.is_empty());
        let headers: Vec<(String, String)> = if let Ok(list) = List::try_from(headers) {
            named
                .filter_map(|(i, name)| {
                    let value = scalar_to_string(&list.elt(i).ok()?)?;
                    Some((name.to_string(), value))
                })
                .collect()
        } else if let Some(values) = to_utf8(headers).as_str_vector() {
            named
                .filter_map(|(i, name)| Some((name.to_string(), values.get(i)?.to_string())))
                .collect()
        } else {
            Vec::new()
        };
        check_headers(&headers)?;

        // A string, a raw vector, `NULL`, or `list(file =, owned =)`.
        let body = if body.is_null() {
            BodySpec::Empty
        } else if let Some(text) = to_utf8(body).as_str_vector() {
            BodySpec::Bytes(join_lines(&text))
        } else if let Ok(raw) = Raw::try_from(body) {
            BodySpec::Bytes(Bytes::copy_from_slice(raw.as_slice()))
        } else if let Ok(list) = List::try_from(body) {
            let mut path = None;
            let mut owned = false;
            for (name, value) in list.iter() {
                match name {
                    "file" => path = value.as_str().map(PathBuf::from),
                    "owned" => owned = bool::try_from(&value).unwrap_or(false),
                    _ => {}
                }
            }
            let path =
                path.ok_or_else(|| Error::Response("list `body` must contain `file`".into()))?;
            let remove = owned.then(|| RemoveOnDrop(path.clone()));
            BodySpec::File { path, remove }
        } else {
            return Err(Error::Response(
                "`body` must be a string, raw vector, NULL, or list(file = )".into(),
            ));
        };
        Ok(ResponseSpec {
            status: status as u16,
            headers,
            body,
        })
    }
}

pub fn check_headers(headers: &[(String, String)]) -> Result<()> {
    for (name, value) in headers {
        if HeaderName::from_bytes(name.as_bytes()).is_err() {
            return Err(Error::Response(format!("invalid header name `{name}`")));
        }
        if header_value(value).is_none() {
            return Err(Error::Response(format!(
                "header `{name}` contains a line break or control character"
            )));
        }
    }
    Ok(())
}

pub fn full(b: Bytes) -> Body {
    Full::new(b).map_err(|never| match never {}).boxed_unsync()
}

pub fn empty() -> Body {
    Empty::new().map_err(|never| match never {}).boxed_unsync()
}

/// Deletes a response file once its body stream is dropped.
pub struct RemoveOnDrop(PathBuf);

impl Drop for RemoveOnDrop {
    fn drop(&mut self) {
        let path = std::mem::take(&mut self.0);
        match tokio::runtime::Handle::try_current() {
            Ok(h) => {
                h.spawn(async move {
                    let _ = tokio::fs::remove_file(path).await;
                });
            }
            Err(_) => {
                let _ = std::fs::remove_file(path);
            }
        }
    }
}

impl ResponseSpec {
    /// Turn the spec into a hyper response. Runs on a tokio worker.
    pub async fn into_response(self) -> Response<Body> {
        let built = async {
            let status = StatusCode::from_u16(self.status)
                .map_err(|_| Error::Response(format!("invalid status code {}", self.status)))?;
            let mut builder = Response::builder().status(status);
            let mut user_length: Option<HeaderValue> = None;
            if let Some(h) = builder.headers_mut() {
                for (name, value) in &self.headers {
                    let (Ok(n), Some(v)) =
                        (HeaderName::from_bytes(name.as_bytes()), header_value(value))
                    else {
                        continue;
                    };
                    if n == CONTENT_LENGTH {
                        user_length = Some(v);
                        continue;
                    }
                    h.append(n, v);
                }
            }

            let streaming = matches!(self.body, BodySpec::Stream(_));
            let body = match self.body {
                BodySpec::Empty => {
                    // Keep an explicit Content-Length on bodyless replies, e.g. HEAD.
                    if let (Some(v), Some(h)) = (user_length, builder.headers_mut()) {
                        h.insert(CONTENT_LENGTH, v);
                    }
                    empty()
                }
                BodySpec::Bytes(b) => full(b),
                BodySpec::Stream(b) => b,
                BodySpec::File { path, remove } => {
                    let file = tokio::fs::File::open(&path).await?;
                    let len = file.metadata().await?.len();
                    if let Some(h) = builder.headers_mut() {
                        h.insert(CONTENT_LENGTH, HeaderValue::from(len));
                    }
                    let stream = ReaderStream::with_capacity(file, 64 * 1024).map(move |chunk| {
                        let _keep = &remove;
                        chunk.map(Frame::data)
                    });
                    BodyExt::boxed_unsync(StreamBody::new(stream))
                }
            };
            let mut resp = builder.body(body)?;
            if streaming {
                resp.extensions_mut().insert(Streaming);
            }
            Ok::<_, Error>(resp)
        };
        built
            .await
            .unwrap_or_else(|e| error_response(500, &e.to_string()))
    }
}

pub fn error_response(status: u16, msg: &str) -> Response<Body> {
    let status = StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
    let mut resp = Response::new(full(Bytes::from(format!("{msg}\n"))));
    *resp.status_mut() = status;
    resp.headers_mut().insert(
        CONTENT_TYPE,
        HeaderValue::from_static("text/plain; charset=UTF-8"),
    );
    resp
}

/// `"404 Not Found"` style body for errors generated without R.
pub fn status_response(status: u16) -> Response<Body> {
    let reason = StatusCode::from_u16(status)
        .ok()
        .and_then(|s| s.canonical_reason())
        .unwrap_or("Error");
    error_response(status, &format!("{status} {reason}"))
}
