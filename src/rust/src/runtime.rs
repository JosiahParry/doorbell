use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use tokio::runtime::Runtime;

static RUNTIME: OnceLock<Runtime> = OnceLock::new();

/// The process-wide tokio runtime shared by all servers.
///
/// Worker count comes from `DOORBELL_THREADS`, defaulting to the number of
/// cores capped at 4: R is single threaded, so beyond a few threads the
/// extra workers only help static files and WebSocket framing.
pub fn runtime() -> std::io::Result<&'static Runtime> {
    if let Some(rt) = RUNTIME.get() {
        return Ok(rt);
    }
    let threads = std::env::var("DOORBELL_THREADS")
        .ok()
        .and_then(|s| s.parse::<usize>().ok())
        .filter(|n| *n > 0)
        .unwrap_or_else(|| {
            std::thread::available_parallelism()
                .map(|n| n.get().min(4))
                .unwrap_or(2)
        });
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(threads)
        .thread_name("doorbell-worker")
        .enable_all()
        .build()?;
    // Another thread may have won the race; theirs is kept and ours dropped.
    let _ = RUNTIME.set(rt);
    RUNTIME
        .get()
        .ok_or_else(|| std::io::Error::other("tokio runtime unavailable"))
}

/// Lock a mutex, recovering the data if a previous holder panicked.
pub fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(PoisonError::into_inner)
}
