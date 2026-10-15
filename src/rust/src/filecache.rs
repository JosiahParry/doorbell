//! In-memory cache of small static files.
//!
//! A hit costs one hash lookup: no file system calls and no trip to tokio's
//! blocking pool. Entries are revalidated with a single `metadata()` call
//! at most once per [`REVALIDATE`], so edits to served files show up within
//! that window.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant, SystemTime};

use bytes::Bytes;
use hyper::header::HeaderValue;

use crate::precompressed::Gzipped;
use crate::runtime::lock;

const REVALIDATE: Duration = Duration::from_secs(1);
/// Files larger than this are always streamed from disk.
const MAX_FILE: u64 = 1024 * 1024;
/// Total bytes kept in memory across all cached files.
const MAX_TOTAL: usize = 64 * 1024 * 1024;

pub struct CachedFile {
    pub path: PathBuf,
    pub bytes: Bytes,
    pub content_type: &'static str,
    pub last_modified: HeaderValue,
    pub mtime: SystemTime,
    pub gzipped: Gzipped,
}

/// Where a request's file lives, and its contents if they are cached.
pub enum Found {
    Cached(Arc<CachedFile>),
    OnDisk(PathBuf),
}

struct Entry {
    path: PathBuf,
    len: u64,
    mtime: SystemTime,
    file: Option<Arc<CachedFile>>,
    checked: Mutex<Instant>,
}

#[derive(Hash, PartialEq, Eq)]
struct Key {
    path: PathBuf,
    indexhtml: bool,
}

#[derive(Default)]
struct Cache {
    entries: RwLock<HashMap<Key, Arc<Entry>>>,
    total: AtomicUsize,
}

fn cache() -> &'static Cache {
    static CACHE: OnceLock<Cache> = OnceLock::new();
    CACHE.get_or_init(Cache::default)
}

/// Find the file for `dir/rest` (or its `index.html` when `indexhtml`).
/// `None` means there is no such file.
pub async fn find(dir: &Path, rest: &str, indexhtml: bool) -> Option<Found> {
    let mut path = dir.to_path_buf();
    if !rest.is_empty() {
        path.push(rest);
    }
    let key = Key { path, indexhtml };
    let c = cache();

    let existing = c
        .entries
        .read()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
        .get(&key)
        .cloned();
    if let Some(e) = &existing {
        let mut checked = lock(&e.checked);
        if checked.elapsed() < REVALIDATE {
            return Some(found(e));
        }
        *checked = Instant::now();
    }

    let Some((path, meta)) = resolve(&key.path, indexhtml).await else {
        if let Some(old) = c.write_remove(&key) {
            c.release(&old);
        }
        return None;
    };
    let len = meta.len();
    let mtime = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
    if let Some(e) = &existing {
        if e.path == path && e.len == len && e.mtime == mtime {
            return Some(found(e));
        }
    }

    let file = c.load(&path, len, mtime).await;
    let entry = Arc::new(Entry {
        path,
        len,
        mtime,
        file,
        checked: Mutex::new(Instant::now()),
    });
    let result = found(&entry);
    let old = c
        .entries
        .write()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
        .insert(key, entry);
    if let Some(old) = old {
        c.release(&old);
    }
    Some(result)
}

fn found(e: &Entry) -> Found {
    match &e.file {
        Some(f) => Found::Cached(f.clone()),
        None => Found::OnDisk(e.path.clone()),
    }
}

impl Cache {
    async fn load(&self, path: &Path, len: u64, mtime: SystemTime) -> Option<Arc<CachedFile>> {
        if len > MAX_FILE {
            return None;
        }
        let n = len as usize;
        if self.total.fetch_add(n, Ordering::AcqRel) + n > MAX_TOTAL {
            self.total.fetch_sub(n, Ordering::AcqRel);
            return None;
        }
        let Ok(bytes) = tokio::fs::read(path).await else {
            self.total.fetch_sub(n, Ordering::AcqRel);
            return None;
        };
        let content_type = mime_guess::from_path(path)
            .first_raw()
            .unwrap_or("application/octet-stream");
        let last_modified = HeaderValue::from_str(&httpdate::fmt_http_date(mtime)).ok()?;
        Some(Arc::new(CachedFile {
            path: path.to_path_buf(),
            bytes: Bytes::from(bytes),
            content_type,
            last_modified,
            mtime,
            gzipped: Gzipped::default(),
        }))
    }

    fn write_remove(&self, key: &Key) -> Option<Arc<Entry>> {
        self.entries
            .write()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .remove(key)
    }

    fn release(&self, e: &Entry) {
        if let Some(f) = &e.file {
            self.total.fetch_sub(f.bytes.len(), Ordering::AcqRel);
        }
    }
}

async fn resolve(path: &Path, indexhtml: bool) -> Option<(PathBuf, std::fs::Metadata)> {
    let meta = tokio::fs::metadata(path).await.ok()?;
    if meta.is_file() {
        return Some((path.to_path_buf(), meta));
    }
    if meta.is_dir() && indexhtml {
        let index = path.join("index.html");
        let meta = tokio::fs::metadata(&index).await.ok()?;
        return meta.is_file().then_some((index, meta));
    }
    None
}
