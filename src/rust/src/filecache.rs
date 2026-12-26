//! In-memory cache of small static files. A hit makes no file system calls. The
//! first request after [`REVALIDATE`] checks the file for changes.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicUsize, Ordering},
        Arc, LazyLock, Mutex, RwLock,
    },
    time::{Duration, Instant, SystemTime},
};

use bytes::Bytes;
use hyper::header::HeaderValue;

use crate::precompressed::Gzipped;

pub const REVALIDATE: Duration = Duration::from_secs(1);
/// Files larger than this are always streamed from disk.
pub const MAX_FILE: u64 = 1024 * 1024;
/// Total bytes kept in memory across all cached files.
pub const MAX_TOTAL: usize = 64 * 1024 * 1024;

pub struct CachedFile {
    pub path: PathBuf,
    pub bytes: Bytes,
    pub content_type: &'static str,
    /// `None` for a date that HTTP can't express.
    pub last_modified: Option<HeaderValue>,
    pub mtime: SystemTime,
    pub gzipped: Gzipped,
}

pub fn media_type(path: &Path) -> &'static str {
    mime_guess::from_path(path)
        .first_raw()
        .unwrap_or("application/octet-stream")
}

/// `httpdate` panics on dates before 1970 and after 9999.
pub fn http_date(time: SystemTime) -> Option<HeaderValue> {
    const YEAR_10000: u64 = 253_402_300_800;
    let since = time.duration_since(SystemTime::UNIX_EPOCH).ok()?;
    if since.as_secs() >= YEAR_10000 {
        return None;
    }
    HeaderValue::from_str(&httpdate::fmt_http_date(time)).ok()
}

/// Where a request's file lives, and its contents if they are cached.
pub enum Found {
    Cached(Arc<CachedFile>),
    OnDisk(PathBuf),
}

pub struct Entry {
    pub path: PathBuf,
    pub len: u64,
    pub mtime: SystemTime,
    pub file: Option<Arc<CachedFile>>,
    pub checked: Mutex<Instant>,
}

#[derive(Hash, PartialEq, Eq)]
pub struct Key {
    pub path: PathBuf,
    pub indexhtml: bool,
}

#[derive(Default)]
pub struct Cache {
    pub entries: RwLock<HashMap<Key, Arc<Entry>>>,
    pub total: AtomicUsize,
}

pub static CACHE: LazyLock<Cache> = LazyLock::new(Cache::default);

pub fn found(e: &Entry) -> Found {
    match &e.file {
        Some(f) => Found::Cached(f.clone()),
        None => Found::OnDisk(e.path.clone()),
    }
}

impl Cache {
    pub fn release(&self, e: &Entry) {
        if let Some(f) = &e.file {
            self.total.fetch_sub(f.bytes.len(), Ordering::AcqRel);
        }
    }
}
