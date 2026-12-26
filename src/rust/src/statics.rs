//! Static files with httpuv's path rules. [`crate::filecache`] answers small
//! files, and tower-http's `ServeFile` answers large files and range requests.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{Arc, RwLock},
    time::Duration,
};

use extendr_api::prelude::*;
use http_body_util::BodyExt;
use hyper::{
    header::{
        HeaderMap, HeaderName, HeaderValue, ACCEPT_RANGES, CONTENT_LENGTH, CONTENT_TYPE, ETAG,
        IF_MODIFIED_SINCE, IF_NONE_MATCH, IF_RANGE, LAST_MODIFIED, RANGE, TRANSFER_ENCODING,
    },
    http::request::Parts,
    Method, Request, Response, StatusCode,
};
use tower::ServiceExt;
use tower_http::services::ServeFile;

use crate::{
    error::{Error, Result},
    filecache::{self, CachedFile, Found},
    precompressed::gzip_headers,
    response::{check_headers, empty, full, status_response, Body, BodySpec, ResponseSpec},
    ws,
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
    fn or(&self, d: &StaticOptions) -> StaticOptions {
        StaticOptions {
            indexhtml: self.indexhtml.or(d.indexhtml),
            fallthrough: self.fallthrough.or(d.fallthrough),
            html_charset: self.html_charset.clone().or_else(|| d.html_charset.clone()),
            headers: self.headers.clone().or_else(|| d.headers.clone()),
            validation: self.validation.clone().or_else(|| d.validation.clone()),
            exclude: self.exclude.or(d.exclude),
        }
    }

    /// Overwrite fields that are set in `other`.
    pub fn update(&mut self, other: &StaticOptions) {
        if other.indexhtml.is_some() {
            self.indexhtml = other.indexhtml;
        }
        if other.fallthrough.is_some() {
            self.fallthrough = other.fallthrough;
        }
        if other.html_charset.is_some() {
            self.html_charset = other.html_charset.clone();
        }
        if other.headers.is_some() {
            self.headers = other.headers.clone();
        }
        if other.validation.is_some() {
            self.validation = other.validation.clone();
        }
        if other.exclude.is_some() {
            self.exclude = other.exclude;
        }
    }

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

impl StaticPath {
    /// Read from a `staticPath` object: `list(path = , options = )`.
    pub fn from_robj(x: &Robj) -> Result<Self> {
        let list = List::try_from(x)
            .map_err(|_| Error::StaticPath("expected a staticPath object".into()))?;
        let mut dir = None;
        let mut options = StaticOptions::default();
        for (name, v) in list.iter() {
            match name {
                "path" => dir = v.as_str().map(PathBuf::from),
                "options" => options = StaticOptions::from_robj(&v)?,
                _ => {}
            }
        }
        let dir = dir.ok_or_else(|| Error::StaticPath("staticPath needs a `path`".into()))?;
        if dir.as_os_str().is_empty() && options.exclude != Some(true) {
            return Err(Error::StaticPath("static path must not be empty".into()));
        }
        Ok(StaticPath { dir, options })
    }
}

#[derive(Clone, Default)]
pub struct StaticConfig {
    pub paths: HashMap<String, StaticPath>,
    pub defaults: StaticOptions,
}

/// Static configuration that can be swapped while requests are in flight.
/// Readers take a cheap `Arc` snapshot.
#[derive(Default)]
pub struct Statics(RwLock<Arc<StaticConfig>>);

impl Statics {
    pub fn new(cfg: StaticConfig) -> Self {
        Statics(RwLock::new(Arc::new(cfg)))
    }

    pub fn snapshot(&self) -> Arc<StaticConfig> {
        self.0
            .read()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone()
    }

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

impl StaticConfig {
    /// Find the static path with the longest URL prefix (on `/` boundaries)
    /// matching `url_path`. Returns the merged options and the remainder.
    fn lookup<'a>(&self, url_path: &'a str) -> Option<(StaticPath, &'a str)> {
        if self.paths.is_empty() || url_path.is_empty() || url_path.contains('\\') {
            return None;
        }
        let trimmed = if url_path.len() > 1 {
            url_path.strip_suffix('/').unwrap_or(url_path)
        } else {
            url_path
        };
        let mut prefix = trimmed;
        let mut rest = "";
        loop {
            let key = if prefix.is_empty() { "/" } else { prefix };
            if let Some(sp) = self.paths.get(key).or_else(|| self.guard(key)) {
                return Some((
                    StaticPath {
                        dir: sp.dir.clone(),
                        options: sp.options.or(&self.defaults),
                    },
                    rest,
                ));
            }
            if prefix.is_empty() {
                return None;
            }
            let idx = prefix.rfind('/')?;
            rest = &trimmed[idx + 1..];
            prefix = &prefix[..idx];
        }
    }
}

/// Does the file system usually ignore case?
const IGNORES_CASE: bool = cfg!(any(windows, target_os = "macos"));

impl StaticConfig {
    /// An excluded or validated path that is `key` in another case. The file
    /// system would find the files behind it.
    fn guard(&self, key: &str) -> Option<&StaticPath> {
        if !IGNORES_CASE {
            return None;
        }
        let is_guard =
            |o: &StaticOptions| o.exclude == Some(true) || matches!(o.validation, Some(Some(_)));
        self.paths
            .iter()
            .find(|(path, sp)| is_guard(&sp.options) && path.to_lowercase() == key.to_lowercase())
            .map(|(_, sp)| sp)
    }
}

/// `path` without empty and `.` segments, so that every spelling of a path
/// finds the same static path. `None` if it has a `..` segment.
fn normalize(path: &str) -> Option<String> {
    let mut out = String::with_capacity(path.len());
    for segment in path.split('/') {
        match segment {
            "" | "." => {}
            ".." => return None,
            _ => {
                out.push('/');
                out.push_str(segment);
            }
        }
    }
    if out.is_empty() {
        out.push('/');
    }
    Some(out)
}

/// Try to answer from a static path. `None` means the request belongs to R.
pub async fn serve(cfg: &StaticConfig, parts: &Parts, gzip: bool) -> Option<Response<Body>> {
    if cfg.paths.is_empty() || ws::is_upgrade(&parts.headers) {
        return None;
    }
    let decoded = percent_encoding::percent_decode_str(parts.uri.path()).decode_utf8_lossy();
    let path = normalize(&decoded);
    let (sp, rest) = cfg.lookup(path.as_deref().unwrap_or(&decoded))?;
    let o = &sp.options;
    if o.exclude == Some(true) {
        return None;
    }
    let fallthrough = o.fallthrough == Some(true);

    if let Some(Some((name, expected))) = &o.validation {
        let ok = parts
            .headers
            .get(name.as_str())
            .is_some_and(|v| constant_time_eq::constant_time_eq(v.as_bytes(), expected.as_bytes()));
        if !ok {
            return Some(status_response(403));
        }
    }
    if parts.method != Method::GET && parts.method != Method::HEAD {
        return (!fallthrough).then(|| status_response(400));
    }
    let has_body = parts
        .headers
        .get(CONTENT_LENGTH)
        .is_some_and(|v| v.as_bytes() != b"0")
        || parts.headers.contains_key(TRANSFER_ENCODING);
    if has_body || path.is_none() {
        return (!fallthrough).then(|| status_response(400));
    }

    match filecache::find(&sp.dir, rest, o.indexhtml == Some(true)).await {
        Some(Found::Cached(f)) if !parts.headers.contains_key(RANGE) => {
            Some(cached_response(&f, o, parts, gzip))
        }
        Some(Found::Cached(f)) => Some(serve_file(&f.path, o, parts).await),
        Some(Found::OnDisk(path)) => Some(serve_file(&path, o, parts).await),
        None if fallthrough => None,
        None => Some(status_response(404)),
    }
}

/// Does `If-None-Match` name the `ETag` from the path's `headers`? `None` without
/// that header. With it, `If-Modified-Since` doesn't count (RFC 9110 §13.1.3).
fn matches_etag(headers: &HeaderMap, o: &StaticOptions) -> Option<bool> {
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

/// Can `ServeFile` answer the `Range` header? It fails on units it doesn't know
/// and on several ranges, and it ignores `If-Range`. RFC 9110 §14.2 asks for the
/// whole file instead.
fn wants_range(headers: &HeaderMap, modified: Option<&HeaderValue>) -> bool {
    let one_range = headers
        .get(RANGE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split_once('='))
        .is_some_and(|(unit, ranges)| {
            unit.trim().eq_ignore_ascii_case("bytes") && !ranges.contains(',')
        });
    one_range && headers.get(IF_RANGE).is_none_or(|v| Some(v) == modified)
}

/// Answer from memory. Conditional requests are honoured; range requests
/// never get here.
fn cached_response(f: &CachedFile, o: &StaticOptions, parts: &Parts, gzip: bool) -> Response<Body> {
    let is_current = || {
        parts
            .headers
            .get(IF_MODIFIED_SINCE)
            .and_then(|v| v.to_str().ok())
            .and_then(|s| httpdate::parse_http_date(s).ok())
            // HTTP dates have whole-second precision.
            .is_some_and(|since| match f.mtime.duration_since(since) {
                Ok(newer) => newer < Duration::from_secs(1),
                Err(_) => true,
            })
    };
    let not_modified = matches_etag(&parts.headers, o).unwrap_or_else(is_current);

    let mut resp = Response::new(empty());
    let h = resp.headers_mut();
    if let Some(date) = &f.last_modified {
        h.insert(LAST_MODIFIED, date.clone());
    }
    if not_modified {
        *resp.status_mut() = StatusCode::NOT_MODIFIED;
    } else {
        let gz = if gzip {
            f.gzipped.get(&f.bytes, Some(f.content_type))
        } else {
            None
        };
        let bytes = gz.unwrap_or(&f.bytes);
        h.insert(CONTENT_TYPE, HeaderValue::from_static(f.content_type));
        h.insert(ACCEPT_RANGES, HeaderValue::from_static("bytes"));
        h.insert(CONTENT_LENGTH, HeaderValue::from(bytes.len()));
        if gz.is_some() {
            gzip_headers(h);
        }
        if parts.method != Method::HEAD {
            *resp.body_mut() = full(bytes.clone());
        }
    }
    decorate(resp, o)
}

async fn serve_file(path: &Path, o: &StaticOptions, parts: &Parts) -> Response<Body> {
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
    if !wants_range(&parts.headers, modified.ok().flatten().as_ref()) {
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
fn decorate(mut resp: Response<Body>, o: &StaticOptions) -> Response<Body> {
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
