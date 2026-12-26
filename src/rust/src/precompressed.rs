//! Gzip for responses in memory. The first client that accepts gzip pays for the
//! compression, and later ones reuse it.

use std::{io::Write, sync::OnceLock};

use bytes::Bytes;
use hyper::header::{HeaderMap, HeaderValue, ACCEPT_ENCODING};

/// Bodies smaller than this aren't worth compressing.
const MIN_BYTES: usize = 1024;

#[derive(Default)]
pub struct Gzipped(OnceLock<Option<Bytes>>);

impl Gzipped {
    /// The gzipped body, if compressing is worthwhile for this content.
    pub fn get(&self, body: &Bytes, content_type: Option<&str>) -> Option<&Bytes> {
        self.0
            .get_or_init(|| {
                if body.len() < MIN_BYTES {
                    return None;
                }
                let ct = content_type.unwrap_or_default().to_ascii_lowercase();
                let is_compressed = ct.starts_with("image/")
                    || ct.starts_with("video/")
                    || ct.starts_with("audio/")
                    || ct.starts_with("font/woff")
                    || ct.starts_with("text/event-stream")
                    || ct.contains("zip")
                    || ct.contains("compressed");
                if is_compressed && !ct.starts_with("image/svg") {
                    return None;
                }
                let mut enc = flate2::write::GzEncoder::new(
                    Vec::with_capacity(body.len() / 3),
                    flate2::Compression::default(),
                );
                enc.write_all(body).ok()?;
                enc.finish().ok().map(Bytes::from)
            })
            .as_ref()
    }
}

/// Does the request accept gzip?
pub fn accepts_gzip(headers: &HeaderMap) -> bool {
    headers.get_all(ACCEPT_ENCODING).iter().any(|v| {
        v.to_str().is_ok_and(|s| {
            s.split(',').any(|part| {
                let mut it = part.trim().split(';');
                let name = it.next().unwrap_or("").trim();
                let q0 = it.any(|p| p.trim().replace(' ', "") == "q=0");
                name.eq_ignore_ascii_case("gzip") && !q0
            })
        })
    })
}

/// Headers to add when serving the gzipped body.
pub fn gzip_headers(h: &mut HeaderMap) {
    h.insert(
        hyper::header::CONTENT_ENCODING,
        HeaderValue::from_static("gzip"),
    );
    h.append(
        hyper::header::VARY,
        HeaderValue::from_static("accept-encoding"),
    );
}
