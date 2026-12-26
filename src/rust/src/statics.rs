//! Static files with httpuv's path rules. [`crate::filecache`] answers small
//! files, and tower-http's `ServeFile` answers large files and range requests.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{Arc, RwLock},
};

use extendr_api::prelude::*;
use http_body_util::BodyExt;
use hyper::{
    header::{
        HeaderMap, HeaderName, HeaderValue, CONTENT_TYPE, ETAG, IF_MODIFIED_SINCE, IF_NONE_MATCH,
        IF_RANGE, RANGE,
    },
    http::request::Parts,
    Request, Response, StatusCode,
};
use tower::ServiceExt;
use tower_http::services::ServeFile;

use crate::{
    error::{Error, Result},
    filecache,
    response::{check_headers, empty, Body, BodySpec, ResponseSpec},
};

/// Options for a static path. `None` means "inherit the server default".
#[derive(Clone, Default, Debug)]
pub struct StaticOptions {
    pub indexhtml: Option<bool>,
    pub fallthrough: Option<bool>,
    pub html_charset: Option<String>,
    pub headers: Option<Vec<(String, String)>>,
    /// `(header, expected value)`; `Some(None)` means "explicitly no validation".
    pub validation: Option<Option<(String, String)>>,
    pub exclude: Option<bool>,
}

impl StaticOptions {
    /// Read from a normalized `staticPathOptions` list (see R/static_paths.R).
    pub fn from_robj(x: &Robj) -> Result<Self> {
        let mut o = StaticOptions::default();
        if x.is_null() {
            return Ok(o);
        }
        let list = List::try_from(x)
            .map_err(|_| Error::StaticPath("options must be a staticPathOptions list".into()))?;
        for (name, v) in list.iter() {
            if v.is_null() {
                continue;
            }
            match name {
                "indexhtml" => o.indexhtml = bool::try_from(&v).ok(),
                "fallthrough" => o.fallthrough = bool::try_from(&v).ok(),
                "exclude" => o.exclude = bool::try_from(&v).ok(),
                "html_charset" => {
                    o.html_charset = Some(
                        v.as_str_vector()
                            .and_then(|s| s.first().map(|s| s.to_string()))
                            .unwrap_or_default(),
                    )
                }
                "headers" => {
                    let names: Vec<&str> = v.names().map(|n| n.collect()).unwrap_or_default();
                    let vals = v.as_str_vector().unwrap_or_default();
                    let headers: Vec<_> = names
                        .into_iter()
                        .zip(vals)
                        .map(|(n, v)| (n.to_string(), v.to_string()))
                        .collect();
                    check_headers(&headers)?;
                    o.headers = Some(headers);
                }
                "validation" => {
                    let vals = v.as_str_vector().unwrap_or_default();
                    o.validation = Some(match vals.as_slice() {
                        [] => None,
                        ["==", h, val] => Some((h.to_string(), val.to_string())),
                        _ => {
                            return Err(Error::StaticPath(
                                "validation must be of the form '\"a\" == \"b\"'".into(),
                            ))
                        }
                    });
                }
                _ => {}
            }
        }
        Ok(o)
    }
}

#[derive(Clone, Debug)]
pub struct StaticPath {
    pub dir: PathBuf,
    pub options: StaticOptions,
}

#[derive(Clone, Default)]
pub struct StaticConfig {
    pub paths: HashMap<String, StaticPath>,
    pub defaults: StaticOptions,
}

/// Static configuration that can be swapped while requests are in flight.
/// Readers take a cheap `Arc` snapshot.
#[derive(Default)]
pub struct Statics(pub RwLock<Arc<StaticConfig>>);

impl Statics {
    pub fn modify(&self, f: impl FnOnce(&mut StaticConfig)) {
        let mut guard = self
            .0
            .write()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let mut cfg = (**guard).clone();
        f(&mut cfg);
        *guard = Arc::new(cfg);
    }
}

/// Does the file system usually ignore case?
pub const IGNORES_CASE: bool = cfg!(any(windows, target_os = "macos"));

/// Does `If-None-Match` name the `ETag` from the path's `headers`? `None` without
/// that header. With it, `If-Modified-Since` doesn't count (RFC 9110 §13.1.3).
pub fn matches_etag(headers: &HeaderMap, o: &StaticOptions) -> Option<bool> {
    let mut wanted = headers.get_all(IF_NONE_MATCH).iter().peekable();
    wanted.peek()?;
    let strong = |tag: &str| tag.trim().trim_start_matches("W/").to_string();
    let etag = o
        .headers
        .iter()
        .flatten()
        .find(|(name, _)| ETAG == name.to_ascii_lowercase().as_str())
        .map(|(_, value)| strong(value));
    Some(
        wanted
            .filter_map(|v| v.to_str().ok())
            .flat_map(|v| v.split(','))
            .any(|tag| tag.trim() == "*" || etag.as_ref() == Some(&strong(tag))),
    )
}

pub async fn serve_file(path: &Path, o: &StaticOptions, parts: &Parts) -> Response<Body> {
    // `ServeFile` panics if a header can't express the file's date.
    let mtime = tokio::fs::metadata(path).await.and_then(|m| m.modified());
    let modified = mtime.map(filecache::http_date);
    if matches!(modified, Ok(None)) {
        let spec = ResponseSpec {
            status: 200,
            headers: vec![("Content-Type".into(), filecache::media_type(path).into())],
            body: BodySpec::File {
                path: path.to_path_buf(),
                remove: None,
            },
        };
        return decorate(spec.into_response().await, o);
    }
    let mut req = Request::new(());
    *req.method_mut() = parts.method.clone();
    *req.headers_mut() = parts.headers.clone();
    let etag = matches_etag(&parts.headers, o);
    if etag == Some(true) {
        let mut resp = Response::new(empty());
        *resp.status_mut() = StatusCode::NOT_MODIFIED;
        return decorate(resp, o);
    }
    if etag.is_some() {
        req.headers_mut().remove(IF_MODIFIED_SINCE);
    }
    // `ServeFile` fails on range units it doesn't know and on several ranges, and
    // it ignores `If-Range`. RFC 9110 §14.2 asks for the whole file instead.
    let modified = modified.ok().flatten();
    let headers = &parts.headers;
    let one_range = headers
        .get(RANGE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split_once('='))
        .is_some_and(|(unit, ranges)| {
            unit.trim().eq_ignore_ascii_case("bytes") && !ranges.contains(',')
        });
    if !one_range
        || headers
            .get(IF_RANGE)
            .is_some_and(|v| Some(v) != modified.as_ref())
    {
        req.headers_mut().remove(RANGE);
    }
    let resp = match ServeFile::new(path).oneshot(req).await {
        Ok(r) => r,
        Err(never) => match never {},
    };
    decorate(
        resp.map(|b| b.map_err(std::io::Error::other).boxed_unsync()),
        o,
    )
}

/// Headers allowed on a 304 (RFC 9110 §15.4.5).
const NOT_MODIFIED_HEADERS: [&str; 5] = [
    "cache-control",
    "content-location",
    "etag",
    "expires",
    "vary",
];

/// Apply a static path's `html_charset` and extra `headers`.
pub fn decorate(mut resp: Response<Body>, o: &StaticOptions) -> Response<Body> {
    let not_modified = resp.status() == StatusCode::NOT_MODIFIED;
    let h = resp.headers_mut();
    if let Some(cs) = o.html_charset.as_deref().filter(|cs| !cs.is_empty()) {
        let is_html = h
            .get(CONTENT_TYPE)
            .is_some_and(|v| v.as_bytes() == b"text/html");
        if is_html {
            if let Ok(v) = HeaderValue::from_str(&format!("text/html; charset={cs}")) {
                h.insert(CONTENT_TYPE, v);
            }
        }
    }
    for (n, v) in o.headers.as_deref().unwrap_or(&[]) {
        if not_modified
            && !NOT_MODIFIED_HEADERS
                .iter()
                .any(|k| n.eq_ignore_ascii_case(k))
        {
            continue;
        }
        if let (Ok(n), Ok(v)) = (
            HeaderName::from_bytes(n.as_bytes()),
            HeaderValue::from_str(v),
        ) {
            h.append(n, v);
        }
    }
    resp
}
