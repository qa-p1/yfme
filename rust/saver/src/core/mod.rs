//! Saving from links: downloads, streams, joining, what a page holds. Moved from yfdm.
pub mod http_dl;
pub mod job;
pub mod js;
pub mod mp4mux;
pub mod names;
pub mod net;
pub mod progress;
pub mod scan;
pub mod segments;
#[cfg(test)]
pub mod testserver;
pub mod ts;

/// A lock that a panic elsewhere cannot poison for good.
pub(crate) fn lock<T>(m: &std::sync::Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}
