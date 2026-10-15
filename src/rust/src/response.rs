use std::path::PathBuf;

use bytes::Bytes;
use extendr_api::prelude::*;
use futures_util::StreamExt;
use http_body_util::{combinators::UnsyncBoxBody, BodyExt, Empty, Full, StreamBody};
use hyper::body::Frame;
use hyper::header::{HeaderName, HeaderValue, CONTENT_LENGTH, CONTENT_TYPE};
use hyper::{Response, StatusCode};
use tokio_util::io::ReaderStream;

use crate::error::{Error, Result};
use crate::stream::Streaming;

pub type Body = UnsyncBoxBody<Bytes, std::io::Error>;

pub enum BodySpec {
    Empty,
    Bytes(Bytes),
    File {
        path: PathBuf,
        owned: bool,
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

fn scalar_to_string(x: &Robj) -> Option<String> {
    if let Some(s) = x
        .as_str_vector()
        .and_then(|v| v.first().map(|s| s.to_string()))
    {
        return Some(s);
    }
    if let Some(i) = x.as_integer_slice().and_then(|v| v.first().copied()) {
        return Some(i.to_string());
    }
    if let Some(d) = x.as_real_slice().and_then(|v| v.first().copied()) {
        if d.fract() == 0.0 && d.abs() < 1e15 {
            return Some(format!("{}", d as i64));
        }
        return Some(d.to_string());
    }
    if let Some(b) = x.as_logical_slice().and_then(|v| v.first().copied()) {
        return Some(if b.is_true() { "TRUE" } else { "FALSE" }.to_string());
    }
    None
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
    ///
    /// `body` may be a string, a raw vector, `NULL`, or `list(file =, owned =)`.
    pub fn from_robj(x: &Robj) -> Result<Self> {
        // Bare bodies from route handlers: a string or a raw vector.
        if !x.is_list() {
            if let Some(raw) = x.as_raw_slice() {
                return Ok(Self::ok(
                    "application/octet-stream",
                    Bytes::copy_from_slice(raw),
                ));
            }
            if let Some(s) = x.as_str_vector().and_then(|v| v.first().copied()) {
                return Ok(Self::ok(
                    "text/plain; charset=UTF-8",
                    Bytes::copy_from_slice(s.as_bytes()),
                ));
            }
        }
        let list = List::try_from(x)
            .map_err(|_| Error::Response("expected a list with `status`".into()))?;
        let mut status: Option<u16> = None;
        let mut headers = Vec::new();
        let mut body = BodySpec::Empty;
        let mut body_file: Option<PathBuf> = None;
        let mut body_file_owned = false;

        for (name, value) in list.iter() {
            match name {
                "status" => {
                    let code = value
                        .as_integer()
                        .map(|i| i as f64)
                        .or_else(|| value.as_real())
                        .ok_or_else(|| Error::Response("`status` must be a number".into()))?;
                    if !(100.0..=999.0).contains(&code) {
                        return Err(Error::Response(format!("invalid status code {code}")));
                    }
                    status = Some(code as u16);
                }
                "headers" => {
                    if value.is_null() {
                        continue;
                    }
                    let names = value
                        .names()
                        .map(|n| n.collect::<Vec<_>>())
                        .unwrap_or_default();
                    if let Ok(hl) = List::try_from(&value) {
                        for (i, v) in hl.values().enumerate() {
                            let n = names.get(i).copied().unwrap_or("");
                            if let (false, Some(s)) = (n.is_empty(), scalar_to_string(&v)) {
                                headers.push((n.to_string(), s));
                            }
                        }
                    } else if let Some(vals) = value.as_str_vector() {
                        for (n, v) in names.iter().zip(vals) {
                            if !n.is_empty() {
                                headers.push((n.to_string(), v.to_string()));
                            }
                        }
                    }
                }
                "body" => {
                    if value.is_null() {
                        body = BodySpec::Empty;
                    } else if let Some(raw) = value.as_raw_slice() {
                        body = BodySpec::Bytes(Bytes::copy_from_slice(raw));
                    } else if let Some(s) = value.as_str_vector().and_then(|v| v.first().copied()) {
                        body = BodySpec::Bytes(Bytes::copy_from_slice(s.as_bytes()));
                    } else if let Ok(bl) = List::try_from(&value) {
                        for (n, v) in bl.iter() {
                            match n {
                                "file" => body_file = v.as_str().map(PathBuf::from),
                                "owned" => body_file_owned = v.as_bool().unwrap_or(false),
                                _ => {}
                            }
                        }
                        if body_file.is_none() {
                            return Err(Error::Response("list `body` must contain `file`".into()));
                        }
                    } else {
                        return Err(Error::Response(
                            "`body` must be a string, raw vector, NULL, or list(file = )".into(),
                        ));
                    }
                }
                _ => {}
            }
        }

        if let Some(path) = body_file {
            body = BodySpec::File {
                path,
                owned: body_file_owned,
            };
        }

        Ok(ResponseSpec {
            status: status.ok_or_else(|| Error::Response("missing `status`".into()))?,
            headers,
            body,
        })
    }
}

pub fn full(b: Bytes) -> Body {
    Full::new(b).map_err(|never| match never {}).boxed_unsync()
}

pub fn empty() -> Body {
    Empty::new().map_err(|never| match never {}).boxed_unsync()
}

/// Deletes a response file once its body stream is dropped.
pub(crate) struct RemoveOnDrop(PathBuf);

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

pub(crate) fn stream_body<R>(reader: R, guard: Option<RemoveOnDrop>) -> Body
where
    R: tokio::io::AsyncRead + Send + Sync + 'static,
{
    let stream = ReaderStream::with_capacity(reader, 64 * 1024).map(move |chunk| {
        let _keep = &guard;
        chunk.map(Frame::data)
    });
    BodyExt::boxed_unsync(StreamBody::new(stream))
}

impl ResponseSpec {
    /// Turn the spec into a hyper response. Runs on a tokio worker.
    pub async fn into_response(self) -> Response<Body> {
        match self.build().await {
            Ok(r) => r,
            Err(e) => error_response(500, &e.to_string()),
        }
    }

    async fn build(self) -> Result<Response<Body>> {
        let status = StatusCode::from_u16(self.status)
            .map_err(|_| Error::Response(format!("invalid status code {}", self.status)))?;
        let mut builder = Response::builder().status(status);
        let mut user_length: Option<HeaderValue> = None;
        if let Some(h) = builder.headers_mut() {
            for (name, value) in &self.headers {
                let (Ok(n), Ok(v)) = (
                    HeaderName::from_bytes(name.as_bytes()),
                    HeaderValue::from_str(value),
                ) else {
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
            BodySpec::File { path, owned } => {
                let file = tokio::fs::File::open(&path).await?;
                let len = file.metadata().await?.len();
                if let Some(h) = builder.headers_mut() {
                    h.insert(CONTENT_LENGTH, HeaderValue::from(len));
                }
                stream_body(file, owned.then(|| RemoveOnDrop(path)))
            }
        };
        let mut resp = builder.body(body)?;
        if streaming {
            resp.extensions_mut().insert(Streaming);
        }
        Ok(resp)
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
