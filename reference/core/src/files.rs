//! Files of any size, in pieces of 4 MiB. The root is the hash of the list of piece hashes, so a
//! damaged or false piece is refused, and an interrupted file goes on where it stopped.
use crate::{hex, log::Log, unhex, CoreError, Result};
use rusqlite::{params, OptionalExtension};
use std::fs::{File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

pub const PIECE: usize = 4 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq)]
pub struct Got {
    pub root: String,
    pub size: u64,
}

pub fn pieces(size: u64) -> u64 {
    size.div_ceil(PIECE as u64)
}

pub fn root_of(list: &[u8]) -> String {
    hex(blake3::hash(list).as_bytes())
}

impl Log {
    /// Reads a file once, in little memory, and remembers where it is. It is not copied.
    pub fn keep_file(&self, path: &Path) -> Result<Got> {
        let (mut f, mut list, mut size, mut buf) =
            (File::open(path)?, Vec::new(), 0u64, vec![0u8; PIECE]);
        loop {
            let mut n = 0;
            while n < PIECE {
                match f.read(&mut buf[n..])? {
                    0 => break,
                    k => n += k,
                }
            }
            if n == 0 {
                break;
            }
            list.extend_from_slice(blake3::hash(&buf[..n]).as_bytes());
            size += n as u64;
        }
        let root = root_of(&list);
        self.note_file(&root, size, &list, path)?;
        let mut db = self.lock();
        let tx = db.transaction()?;
        for i in 0..pieces(size) {
            tx.execute(
                "INSERT OR IGNORE INTO pieces VALUES(?1,?2)",
                params![root, i],
            )?;
        }
        tx.commit()?;
        Ok(Got { root, size })
    }

    pub(crate) fn note_file(&self, root: &str, size: u64, list: &[u8], path: &Path) -> Result<()> {
        if root_of(list) != root || list.len() as u64 != pieces(size) * 32 {
            return Err(CoreError::Damaged);
        }
        self.lock().execute(
            "INSERT INTO files VALUES(?1,?2,?3,?4) ON CONFLICT(root) DO UPDATE SET path=?4",
            params![root, size, list, path.to_string_lossy()],
        )?;
        Ok(())
    }

    pub(crate) fn file(&self, root: &str) -> Result<Option<(u64, Vec<u8>, PathBuf)>> {
        Ok(self
            .lock()
            .query_row(
                "SELECT size,list,path FROM files WHERE root=?1",
                [root],
                |r| Ok((r.get(0)?, r.get(1)?, PathBuf::from(r.get::<_, String>(2)?))),
            )
            .optional()?)
    }

    /// The pieces still to fetch.
    pub fn wanted(&self, root: &str) -> Result<Vec<u64>> {
        let Some((size, _, _)) = self.file(root)? else {
            return Err(CoreError::Missing);
        };
        let db = self.lock();
        let mut q = db.prepare("SELECT i FROM pieces WHERE root=?1")?;
        let have: std::collections::HashSet<u64> = q
            .query_map([root], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok((0..pieces(size)).filter(|i| !have.contains(i)).collect())
    }

    /// A piece for another device. The file may have changed since, so it is checked again.
    pub fn piece(&self, root: &str, i: u64) -> Result<Vec<u8>> {
        let (size, list, path) = self.file(root)?.ok_or(CoreError::Missing)?;
        let has: bool = self.lock().query_row(
            "SELECT EXISTS(SELECT 1 FROM pieces WHERE root=?1 AND i=?2)",
            params![root, i],
            |r| r.get(0),
        )?;
        if !has {
            return Err(CoreError::Missing);
        }
        let at = i * PIECE as u64;
        let mut buf = vec![0u8; (size - at).min(PIECE as u64) as usize];
        let mut f = File::open(path)?;
        f.seek(SeekFrom::Start(at))?;
        f.read_exact(&mut buf)?;
        check(&list, i, &buf)?;
        Ok(buf)
    }

    /// Checks a piece, writes it at its place, and only then counts it as here.
    pub fn put_piece(&self, root: &str, i: u64, bytes: &[u8]) -> Result<()> {
        let (_, list, path) = self.file(root)?.ok_or(CoreError::Missing)?;
        check(&list, i, bytes)?;
        let mut f = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(false)
            .open(path)?;
        f.seek(SeekFrom::Start(i * PIECE as u64))?;
        f.write_all(bytes)?;
        f.sync_data()?;
        self.lock().execute(
            "INSERT OR IGNORE INTO pieces VALUES(?1,?2)",
            params![root, i],
        )?;
        Ok(())
    }
}

fn check(list: &[u8], i: u64, bytes: &[u8]) -> Result<()> {
    let at = i as usize * 32;
    let want = list.get(at..at + 32).ok_or(CoreError::Damaged)?;
    if blake3::hash(bytes).as_bytes() != want {
        return Err(CoreError::Damaged);
    }
    Ok(())
}

/// Used by the link: a root from another device is text we did not make.
pub fn valid_root(s: &str) -> bool {
    s.len() == 64 && unhex(s).is_some()
}
