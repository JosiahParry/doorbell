//! In-memory cache of small static files. A hit makes no file system calls. The
//! first request after [`REVALIDATE`] checks the file for changes.

use std::collections::HashMap;
use std::ffi::OsStr;
use std::path::{Component, Path, PathBuf};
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

/// Windows ignores a final dot or space, and reads `file::$DATA` as `file`.
fn is_alias(name: &OsStr) -> bool {
    let name = name.to_string_lossy();
    cfg!(windows) && (name.ends_with(['.', ' ']) || name.contains(':'))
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
    // Pushing an absolute path would replace `dir`.
    let inside = Path::new(rest)
        .components()
        .all(|c| matches!(c, Component::Normal(name) if !is_alias(name)));
    if !inside {
        return None;
    }
    let path = if rest.is_empty() {
        dir.to_path_buf()
    } else {
        dir.join(rest)
    };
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
        Some(Arc::new(CachedFile {
            path: path.to_path_buf(),
            bytes: Bytes::from(bytes),
            content_type: media_type(path),
            last_modified: http_date(mtime),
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
