//! Byte counters shared between download workers and the reporter.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use tokio_util::sync::CancellationToken;

#[derive(Clone, Default)]
pub struct Counter {
    pub done: Arc<AtomicU64>,
    pub total: Arc<AtomicU64>,
}

impl Counter {
    pub fn add(&self, n: u64) {
        self.done.fetch_add(n, Ordering::Relaxed);
    }
    pub fn sub(&self, n: u64) {
        self.done.fetch_sub(n, Ordering::Relaxed);
    }
    pub fn set_done(&self, n: u64) {
        self.done.store(n, Ordering::Relaxed);
    }
    pub fn set_total(&self, n: u64) {
        self.total.store(n, Ordering::Relaxed);
    }
    pub fn done(&self) -> u64 {
        self.done.load(Ordering::Relaxed)
    }
    pub fn total(&self) -> u64 {
        self.total.load(Ordering::Relaxed)
    }
}

#[derive(Clone)]
pub struct Ctl {
    pub cancel: CancellationToken,
    pub counter: Counter,
}

impl Ctl {
    pub fn new() -> Self {
        Self {
            cancel: CancellationToken::new(),
            counter: Counter::default(),
        }
    }
}

impl Default for Ctl {
    fn default() -> Self {
        Self::new()
    }
}
