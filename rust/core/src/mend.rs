//! A file that lies in yfme's own folder and is not what it was. When another device has it right it comes from there. When none has,
//! this one is all there is, so the thing takes it as it is now: rather a file that somebody changed than none.
use crate::engine::Engine;
use crate::files::{safe_name, How};
use crate::thing::files_of;
use crate::{keep, Result};
use rusqlite::params;
use serde_json::json;
use std::path::{Path, PathBuf};

/// A recorder that was not done yet, or a program that writes a few words more into it. Beyond this a file of the same name is another.
const LIKE: u64 = 64 * 1024;

impl Engine {
    /// Gives how many came back. With `only` it looks at that file alone.
    pub fn mend_files(&self, only: Option<&str>) -> Result<usize> {
        if self.files.away() {
            return Ok(0);
        }
        let lost: Vec<(String, u64, String)> = {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT f.root, f.size, f.name FROM files f WHERE f.whole=0 AND f.problem='changed' AND (?1 IS NULL OR f.root=?1)
                   AND EXISTS(SELECT 1 FROM roots r JOIN things t ON t.id=r.item WHERE r.root=f.root AND r.tree=0 AND t.removed=0)",
            )?;
            let rows = q.query_map(params![only], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let mut n = 0;
        for (root, size, name) in lost {
            match self.mend_one(&root, size, &name) {
                Ok(true) => n += 1,
                Ok(false) => {}
                Err(e) => log::warn!("mend: {}", e.code()),
            }
        }
        Ok(n)
    }

    fn mend_one(&self, root: &str, size: u64, name: &str) -> Result<bool> {
        let things = self.log.things_of(root)?;
        for t in &things {
            let f = self.log.fields(t)?;
            // Sealed bytes that are not right open nothing.
            if f.get("sealed").is_some_and(|v| !v.is_null()) {
                return Ok(false);
            }
            let me = format!("on/{}", self.log.me);
            let elsewhere = f
                .iter()
                .any(|(k, v)| k.starts_with("on/") && *k != me && v["all"] == json!(true));
            if elsewhere {
                return Ok(false);
            }
        }
        let was = self.log.local(&format!("changed/{root}"))?;
        let was = was
            .and_then(|v| v.as_str().map(PathBuf::from))
            .filter(|p| p.is_file());
        let Some(at) = was.or_else(|| self.nameless(&safe_name(name), size)) else {
            return Ok(false);
        };
        if at.metadata()?.len() == 0 {
            return Ok(false);
        }
        let got = self.files.keep(&at, name, How::Here)?;
        if got.root != root {
            for t in &things {
                let Some(files) = self.log.get(t, "files")? else {
                    continue;
                };
                let mut all = files_of(Some(&files));
                for f in all.iter_mut().filter(|f| f.root == root && !f.tree) {
                    f.root = got.root.clone();
                    f.size = got.size;
                }
                self.log.set(t, "files", json!(all))?;
                self.jobs.again(t);
                keep::count(&self.files, t)?;
                self.told(t);
            }
            self.log.lock().execute(
                "DELETE FROM files WHERE root=?1 AND whole=0 AND NOT EXISTS(SELECT 1 FROM roots WHERE root=?1)",
                [root],
            )?;
        }
        self.log
            .lock()
            .execute("DELETE FROM local WHERE k=?1", [format!("changed/{root}")])?;
        log::info!("mend: a file is back");
        Ok(true)
    }

    /// A file of this name in yfme's folder that belongs to nothing. An earlier yfme did not write down where it was.
    fn nameless(&self, name: &str, size: u64) -> Option<PathBuf> {
        let dir = self.files.dir();
        let folders = std::fs::read_dir(&dir).ok()?.flatten().map(|e| e.path());
        folders
            .filter(|p| p.is_dir())
            .map(|p| p.join(name))
            .filter(|p| {
                p.metadata()
                    .is_ok_and(|m| m.is_file() && m.len().abs_diff(size) <= LIKE)
            })
            .find(|p| !self.is_known(p))
    }

    fn is_known(&self, p: &Path) -> bool {
        self.log
            .lock()
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM files WHERE path=?1 AND whole=1)",
                [p.to_string_lossy()],
                |r| r.get(0),
            )
            // When it cannot be told, it is left alone.
            .unwrap_or(true)
    }
}
