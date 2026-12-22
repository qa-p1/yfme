//! One core for each data folder. The file `core.lock` is held while one runs; the system lets go of it
//! even when the program is killed.
use crate::{CoreError, Result};
use std::fs::{File, OpenOptions, TryLockError};
use std::path::Path;

pub struct Lock(#[allow(dead_code)] File);

impl Lock {
    pub fn take(dir: &Path) -> Result<Lock> {
        std::fs::create_dir_all(dir)?;
        let f = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(false)
            .open(dir.join("core.lock"))?;
        match f.try_lock() {
            Ok(()) => Ok(Lock(f)),
            Err(TryLockError::WouldBlock) => Err(CoreError::Locked),
            Err(TryLockError::Error(e)) => Err(e.into()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_second_core_on_one_folder_is_refused() {
        let d = tempfile::tempdir().unwrap();
        let first = Lock::take(d.path()).unwrap();
        assert!(matches!(Lock::take(d.path()), Err(CoreError::Locked)));
        drop(first);
        Lock::take(d.path()).unwrap();
    }
}
