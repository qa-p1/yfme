//! Files of any size, in pieces of 4 MiB. The root is the hash of the list of piece hashes, so a
//! damaged or false piece is refused, and an interrupted file goes on where it stopped.
use crate::seal::fill;
use crate::{hex, log::Log, unhex, CoreError, Result};
use rusqlite::{params, OptionalExtension};
use std::collections::HashSet;
use std::fs::{File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

pub const PIECE: usize = 4 * 1024 * 1024;
/// Dropped files up to this size are copied. Larger ones stay where they are.
pub const COPY_UP_TO: u64 = 1024 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq)]
pub struct Got {
    pub root: String,
    pub size: u64,
}

/// How a file is taken in.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum How {
    /// Copied into yfme's folder (as a clone where the disk can).
    Copy,
    /// Moved into yfme's folder: it was made for yfme.
    Take,
    /// Left where it is and read from there.
    Stay,
}

/// What is known about one file.
#[derive(Clone, Debug, PartialEq)]
pub struct Known {
    pub size: u64,
    pub list: Vec<u8>,
    pub path: PathBuf,
    pub name: String,
    pub stays: bool,
    pub whole: bool,
    pub checked: u64,
}

pub fn pieces(size: u64) -> u64 {
    size.div_ceil(PIECE as u64)
}

pub fn root_of(list: &[u8]) -> String {
    hex(blake3::hash(list).as_bytes())
}

/// Used by the link: a root from another device is text we did not make.
pub fn valid_root(s: &str) -> bool {
    s.len() == 64
        && s.bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
        && unhex(s).is_some()
}

/// Hashes a file in little memory. `out` gets a copy at the same time.
fn hash(from: &mut impl Read, mut out: Option<&mut File>) -> Result<(Vec<u8>, u64)> {
    let (mut list, mut size, mut buf) = (Vec::new(), 0u64, vec![0u8; PIECE]);
    loop {
        let n = fill(from, &mut buf)?;
        if n == 0 {
            return Ok((list, size));
        }
        list.extend_from_slice(blake3::hash(&buf[..n]).as_bytes());
        if let Some(o) = out.as_deref_mut() {
            o.write_all(&buf[..n])?;
        }
        size += n as u64;
    }
}

fn stamp(path: &Path) -> Result<(u64, i64)> {
    let m = std::fs::metadata(path)?;
    let t = m
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as i64);
    Ok((m.len(), t.unwrap_or(0)))
}

/// Names a file may have on every system, close to what it was called.
pub fn safe_name(name: &str) -> String {
    let base = name.rsplit(['/', '\\']).next().unwrap_or("");
    let mut s: String = base
        .chars()
        .filter(|c| {
            !c.is_control()
                && !matches!(*c, '\u{200e}' | '\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
        .map(|c| if "<>:\"|?*".contains(c) { '-' } else { c })
        .collect();
    s = s
        .trim_matches(|c: char| c == ' ')
        .trim_end_matches(['.', ' '])
        .to_string();
    let stem = s.split('.').next().unwrap_or("").trim().to_lowercase();
    let taken = ["con", "prn", "aux", "nul"].contains(&stem.as_str())
        || ((stem.starts_with("com") || stem.starts_with("lpt"))
            && stem.len() == 4
            && stem.ends_with(|c: char| c.is_ascii_digit()));
    if taken {
        s.insert(0, '_');
    }
    if s.is_empty() {
        s = "file".into();
    }
    // 255 bytes is the most a name may have. The end is kept: it says what the file is.
    if s.len() > 200 {
        let ext = s
            .rsplit_once('.')
            .map(|(_, e)| e.to_string())
            .filter(|e| e.len() <= 12);
        let keep = 200 - ext.as_ref().map(|e| e.len() + 1).unwrap_or(0);
        let mut cut = keep;
        while !s.is_char_boundary(cut) {
            cut -= 1;
        }
        s.truncate(cut);
        if let Some(e) = ext {
            s = format!("{}.{e}", s.trim_end());
        }
    }
    s
}

/// A free name in a folder: `a.txt`, `a (2).txt`.
pub fn free_name(dir: &Path, name: &str) -> PathBuf {
    let name = safe_name(name);
    let first = dir.join(&name);
    if std::fs::symlink_metadata(&first).is_err() {
        return first;
    }
    let (stem, ext) = match name.rsplit_once('.') {
        Some((s, e)) if !s.is_empty() => (s.to_string(), format!(".{e}")),
        _ => (name, String::new()),
    };
    (2..)
        .map(|n| dir.join(format!("{stem} ({n}){ext}")))
        .find(|p| std::fs::symlink_metadata(p).is_err())
        .unwrap_or(first)
}

/// Where the files of one chat are on this disk, and which pieces of them are here.
pub struct Files {
    pub log: std::sync::Arc<Log>,
    dir: std::sync::RwLock<PathBuf>,
    /// Two last pieces can arrive at the same moment. Only one of them gives the file its name.
    naming: std::sync::Mutex<()>,
}

impl Files {
    pub fn new(log: std::sync::Arc<Log>, dir: PathBuf) -> Result<Files> {
        std::fs::create_dir_all(dir.join("coming"))?;
        Ok(Files {
            log,
            dir: std::sync::RwLock::new(dir),
            naming: std::sync::Mutex::default(),
        })
    }

    pub fn dir(&self) -> PathBuf {
        self.dir.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn coming(&self, root: &str) -> PathBuf {
        self.dir().join("coming").join(format!("{root}.part"))
    }

    /// `files/2026-03/Rent contract.pdf`, so that a person can find it. An empty file holds the name until the real one
    /// takes its place: two files of one name that come at the same moment must not become one.
    fn home(&self, name: &str) -> Result<PathBuf> {
        let (y, m, _) = crate::time::civil((self.log.now() / crate::log::DAY) as i64);
        let mut d = self.dir().join(format!("{y:04}-{m:02}"));
        let (path, name) = name.rsplit_once('/').unwrap_or(("", name));
        for part in path.split('/').filter(|p| !p.is_empty()) {
            d = d.join(safe_name(part));
        }
        std::fs::create_dir_all(&d)?;
        loop {
            let to = free_name(&d, name);
            match OpenOptions::new().write(true).create_new(true).open(&to) {
                Ok(_) => return Ok(to),
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
                Err(e) => return Err(e.into()),
            }
        }
    }

    /// A place for a file that is being made. What is left there goes when yfme starts.
    pub fn scratch(&self) -> PathBuf {
        self.dir()
            .join("coming")
            .join(format!("{}.new", crate::log::new_id()))
    }

    /// Takes a file in. It counts as here only when it is whole on the disk.
    pub fn keep(&self, path: &Path, name: &str, how: How) -> Result<Got> {
        if how == How::Take && !path.exists() {
            // It was taken right before yfme stopped, and its thing did not hear of it any more.
            if let Some(g) = self.taken(path)? {
                return Ok(g);
            }
        }
        if how == How::Stay {
            for _ in 0..3 {
                let before = stamp(path)?;
                let (list, size) = hash(&mut File::open(path)?.take(before.0), None)?;
                if stamp(path)? == before && size == before.0 {
                    let at = std::path::absolute(path)?;
                    return self.note(&list, size, &at, name, true, before.1, None);
                }
            }
            return Err(CoreError::Changed); // it is still being written
        }
        let took = (how == How::Take).then_some(path);
        if took.is_some() {
            // On the same disk it only gets another place, and is where it was until then.
            let (list, size) = hash(&mut File::open(path)?, None)?;
            writable(path);
            match self.place(path, &list, size, name, took) {
                Err(CoreError::Io(e)) if e.kind() == std::io::ErrorKind::CrossesDevices => {}
                done => return done,
            }
        }
        let tmp = self.scratch();
        let done = (|| {
            // A clone takes no space where the disk can do it. What was copied is what is hashed.
            std::fs::copy(path, &tmp)?;
            let (list, size) = hash(&mut File::open(&tmp)?, None)?;
            writable(&tmp);
            self.place(&tmp, &list, size, name, took)
        })();
        if done.is_err() {
            let _ = std::fs::remove_file(&tmp);
        } else if took.is_some() {
            let _ = std::fs::remove_file(path);
        }
        done
    }

    /// What became of a file that was moved in and that no thing speaks of yet.
    fn taken(&self, path: &Path) -> Result<Option<Got>> {
        Ok(self
            .log
            .lock()
            .prepare_cached(
                "SELECT f.root, f.size FROM fresh n JOIN files f ON f.root=n.root WHERE n.path=?1 AND f.whole=1",
            )?
            .query_row([path.to_string_lossy()], |r| {
                Ok(Got {
                    root: r.get(0)?,
                    size: r.get(1)?,
                })
            })
            .optional()?)
    }

    /// Takes in bytes that come from somewhere else than a file, like an Android address.
    pub fn keep_from(&self, from: &mut impl Read, name: &str) -> Result<Got> {
        let tmp = self.scratch();
        let done = (|| {
            let mut out = File::create(&tmp)?;
            let (list, size) = hash(from, Some(&mut out))?;
            drop(out);
            self.place(&tmp, &list, size, name, None)
        })();
        if done.is_err() {
            let _ = std::fs::remove_file(&tmp);
        }
        done
    }

    pub fn keep_bytes(&self, bytes: &[u8], name: &str) -> Result<Got> {
        self.keep_from(&mut std::io::Cursor::new(bytes), name)
    }

    fn place(&self, tmp: &Path, list: &[u8], size: u64, name: &str, took: Option<&Path>) -> Result<Got> {
        let root = root_of(list);
        self.fresh(&root, took)?;
        if let Some(k) = self.known(&root)? {
            if k.whole && !k.stays && k.path.exists() {
                std::fs::remove_file(tmp)?; // the same file is here already
                return Ok(Got { root, size });
            }
        }
        OpenOptions::new().write(true).open(tmp)?.sync_all()?;
        let to = self.home(name)?;
        // Where it goes is written down first. A stop right after the rename is put right by `mend`.
        let coming = self.coming(&root);
        {
            let db = self.log.lock();
            db.execute(
                "INSERT INTO files VALUES(?1,?2,?3,?4,?5,0,0,0,0,?6) ON CONFLICT(root) DO UPDATE SET problem=?6",
                params![
                    root,
                    size,
                    list,
                    coming.to_string_lossy(),
                    name,
                    format!("to:{}", to.to_string_lossy())
                ],
            )?;
        }
        if let Err(e) = std::fs::rename(tmp, &to) {
            let _ = std::fs::remove_file(&to);
            self.log.lock().execute(
                "UPDATE files SET problem=NULL WHERE root=?1 AND problem LIKE 'to:%'",
                [&root],
            )?;
            return Err(e.into());
        }
        sync_dir(&to);
        let at = stamp(&to)?.1;
        let got = self.note(list, size, &to, name, false, at, took)?;
        // Half of it may have come from another device in the meantime.
        let _ = std::fs::remove_file(coming);
        Ok(got)
    }

    /// Until a thing speaks of it, nothing else says that this file is needed.
    fn fresh(&self, root: &str, took: Option<&Path>) -> Result<()> {
        self.log.lock().execute(
            "INSERT INTO fresh VALUES(?1,?2,?3) ON CONFLICT(root) DO UPDATE SET at=?2, path=COALESCE(?3, path)",
            params![root, self.log.now(), took.map(|p| p.to_string_lossy())],
        )?;
        Ok(())
    }

    /// Writes down a whole file.
    #[allow(clippy::too_many_arguments)]
    fn note(
        &self,
        list: &[u8],
        size: u64,
        path: &Path,
        name: &str,
        stays: bool,
        mtime: i64,
        took: Option<&Path>,
    ) -> Result<Got> {
        let root = root_of(list);
        self.fresh(&root, took)?;
        let mut db = self.log.lock();
        let tx = db.transaction()?;
        tx.execute(
            "INSERT INTO files VALUES(?1,?2,?3,?4,?5,?6,1,?7,?8,NULL) ON CONFLICT(root) DO UPDATE
               SET path=?4, name=?5, stays=?6, whole=1, checked=?7, mtime=?8, problem=NULL",
            params![
                root,
                size,
                list,
                path.to_string_lossy(),
                name,
                stays,
                self.log.now(),
                mtime
            ],
        )?;
        for i in 0..pieces(size) {
            tx.execute("INSERT OR IGNORE INTO pieces VALUES(?1,?2)", params![root, i])?;
        }
        tx.commit()?;
        Ok(Got { root, size })
    }

    pub fn known(&self, root: &str) -> Result<Option<Known>> {
        Ok(self
            .log
            .lock()
            .prepare_cached("SELECT size,list,path,name,stays,whole,checked FROM files WHERE root=?1")?
            .query_row([root], |r| {
                Ok(Known {
                    size: r.get(0)?,
                    list: r.get(1)?,
                    path: PathBuf::from(r.get::<_, String>(2)?),
                    name: r.get(3)?,
                    stays: r.get(4)?,
                    whole: r.get(5)?,
                    checked: r.get(6)?,
                })
            })
            .optional()?)
    }

    pub fn whole(&self, root: &str) -> Result<bool> {
        Ok(self
            .log
            .lock()
            .prepare_cached("SELECT EXISTS(SELECT 1 FROM files WHERE root=?1 AND whole=1)")?
            .query_row([root], |r| r.get(0))?)
    }

    /// How many pieces of it are here, of how many.
    pub fn progress(&self, root: &str) -> Result<(u64, u64)> {
        let db = self.log.lock();
        let size: Option<(u64, bool)> = db
            .prepare_cached("SELECT size, whole FROM files WHERE root=?1")?
            .query_row([root], |r| Ok((r.get(0)?, r.get(1)?)))
            .optional()?;
        Ok(match size {
            None => (0, 0),
            Some((s, true)) => (pieces(s), pieces(s)),
            Some((s, _)) => (
                db.prepare_cached("SELECT COUNT(*) FROM pieces WHERE root=?1")?
                    .query_row([root], |r| r.get(0))?,
                pieces(s),
            ),
        })
    }

    /// A file that is about to arrive: its list was checked against its root.
    pub fn expect(&self, root: &str, size: u64, list: &[u8], name: &str) -> Result<()> {
        if root_of(list) != root || list.len() as u64 != pieces(size) * 32 {
            return Err(CoreError::Damaged);
        }
        self.log.lock().execute(
            "INSERT INTO files VALUES(?1,?2,?3,?4,?5,0,0,0,0,NULL) ON CONFLICT(root) DO NOTHING",
            params![root, size, list, self.coming(root).to_string_lossy(), name],
        )?;
        Ok(())
    }

    /// The pieces still to fetch.
    pub fn wanted(&self, root: &str) -> Result<Vec<u64>> {
        let db = self.log.lock();
        let size: Option<u64> = db
            .prepare_cached("SELECT size FROM files WHERE root=?1")?
            .query_row([root], |r| r.get(0))
            .optional()?;
        let size = size.ok_or(CoreError::Missing)?;
        let mut q = db.prepare_cached("SELECT i FROM pieces WHERE root=?1")?;
        let have: HashSet<u64> = q
            .query_map([root], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok((0..pieces(size)).filter(|i| !have.contains(i)).collect())
    }

    pub fn has_piece(&self, root: &str, i: u64) -> Result<bool> {
        Ok(self
            .log
            .lock()
            .prepare_cached("SELECT EXISTS(SELECT 1 FROM pieces WHERE root=?1 AND i=?2)")?
            .query_row(params![root, i], |r| r.get(0))?)
    }

    /// A piece for another device or a player. The file may have changed since, so it is checked again.
    pub fn piece(&self, root: &str, i: u64) -> Result<Vec<u8>> {
        let k = self.known(root)?.ok_or(CoreError::Missing)?;
        if !self.has_piece(root, i)? {
            return Err(CoreError::Missing);
        }
        let at = i * PIECE as u64;
        let mut buf = vec![0u8; k.size.saturating_sub(at).min(PIECE as u64) as usize];
        let read = (|| -> Result<()> {
            let mut f = File::open(&k.path)?;
            f.seek(SeekFrom::Start(at))?;
            f.read_exact(&mut buf)?;
            check(&k.list, i, &buf)
        })();
        match read {
            Ok(()) => Ok(buf),
            Err(CoreError::Io(e))
                if !matches!(
                    e.kind(),
                    std::io::ErrorKind::NotFound | std::io::ErrorKind::UnexpectedEof
                ) =>
            {
                Err(CoreError::Io(e)) // the disk is busy or asleep: the file is not to blame
            }
            // It got its name, or moved to another folder, while it was read: once more from there.
            Err(_) if self.known(root)?.is_some_and(|n| n.path != k.path) => self.piece(root, i),
            Err(_) if self.problem(root)?.is_some_and(|p| p.starts_with("to:")) => {
                std::thread::sleep(std::time::Duration::from_millis(5)); // it is getting its name right now
                self.piece(root, i)
            }
            Err(_) => {
                self.lost(root)?;
                Err(CoreError::Changed)
            }
        }
    }

    /// The file is not what it was: it no longer counts as here, and another device may have it.
    pub fn lost(&self, root: &str) -> Result<()> {
        let db = self.log.lock();
        db.execute("DELETE FROM pieces WHERE root=?1", [root])?;
        db.execute(
            "UPDATE files SET whole=0, stays=0, problem='changed', path=?2 WHERE root=?1",
            params![root, self.coming(root).to_string_lossy()],
        )?;
        Ok(())
    }

    pub fn problem(&self, root: &str) -> Result<Option<String>> {
        Ok(self
            .log
            .lock()
            .prepare_cached("SELECT problem FROM files WHERE root=?1")?
            .query_row([root], |r| r.get(0))
            .optional()?
            .flatten())
    }

    /// Checks a piece, writes it at its place, and only then counts it as here.
    pub fn put_piece(&self, root: &str, i: u64, bytes: &[u8]) -> Result<()> {
        let k = self.known(root)?.ok_or(CoreError::Missing)?;
        check(&k.list, i, bytes)?;
        if k.whole {
            return Ok(());
        }
        if let Some(d) = k.path.parent() {
            std::fs::create_dir_all(d)?;
        }
        let mut f = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(false)
            .open(&k.path)?;
        f.seek(SeekFrom::Start(i * PIECE as u64))?;
        f.write_all(bytes)?;
        f.sync_data()?;
        let still = self.log.lock().execute(
            "INSERT OR IGNORE INTO pieces SELECT ?1, ?2 WHERE EXISTS(SELECT 1 FROM files WHERE root=?1)",
            params![root, i],
        )?;
        if still == 0 && self.known(root)?.is_none() {
            // Its thing went away while this piece was written.
            drop(f);
            let _ = std::fs::remove_file(&k.path);
            return Err(CoreError::Missing);
        }
        Ok(())
    }

    /// Removes half files that nothing speaks of.
    pub fn stray(&self) -> Result<()> {
        for e in std::fs::read_dir(self.dir().join("coming"))?.flatten() {
            let p = e.path();
            if p.extension().is_some_and(|x| x == "part") {
                let root = p.file_stem().and_then(|s| s.to_str()).unwrap_or("").to_string();
                if self.known(&root)?.is_none_or(|k| k.path != p) {
                    let _ = std::fs::remove_file(&p);
                }
            }
        }
        Ok(())
    }

    /// Gives a file its name when all of it is here.
    pub fn finish(&self, root: &str) -> Result<bool> {
        let _one = crate::held(&self.naming);
        let k = self.known(root)?.ok_or(CoreError::Missing)?;
        if k.whole {
            return Ok(true);
        }
        if !self.wanted(root)?.is_empty() {
            return Ok(false);
        }
        if k.size == 0 {
            File::create(&k.path)?;
        }
        let to = self.home(if k.name.is_empty() { "file" } else { &k.name })?;
        // The name is written down first. A stop in between is put right by `mend`.
        self.log.lock().execute(
            "UPDATE files SET problem=?2 WHERE root=?1",
            params![root, format!("to:{}", to.to_string_lossy())],
        )?;
        if let Err(e) = std::fs::rename(&k.path, &to) {
            let _ = std::fs::remove_file(&to);
            return Err(e.into());
        }
        sync_dir(&to);
        self.named(root, &to, k.size)?;
        Ok(true)
    }

    fn named(&self, root: &str, to: &Path, size: u64) -> Result<()> {
        let at = stamp(to)?.1;
        let mut db = self.log.lock();
        let tx = db.transaction()?;
        tx.execute(
            "UPDATE files SET path=?2, whole=1, stays=0, checked=?3, mtime=?4, problem=NULL WHERE root=?1",
            params![root, to.to_string_lossy(), self.log.now(), at],
        )?;
        for i in 0..pieces(size) {
            tx.execute("INSERT OR IGNORE INTO pieces VALUES(?1,?2)", params![root, i])?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Puts right what a sudden stop left behind: half renames, forgotten pieces, stray files.
    pub fn mend(&self) -> Result<()> {
        let half: Vec<(String, String, u64)> = {
            let db = self.log.lock();
            let mut q =
                db.prepare("SELECT root, substr(problem,4), size FROM files WHERE problem LIKE 'to:%'")?;
            let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for (root, to, size) in half {
            let to = PathBuf::from(to);
            let there = to.metadata().ok().map(|m| m.len());
            if there == Some(size) && !self.coming(&root).exists() {
                self.named(&root, &to, size)?;
            } else {
                if there == Some(0) {
                    let _ = std::fs::remove_file(&to); // only its name was taken
                }
                self.log
                    .lock()
                    .execute("UPDATE files SET problem=NULL WHERE root=?1", [&root])?;
            }
        }
        // A `.new` file was being copied in. Its original is where it was.
        for e in std::fs::read_dir(self.dir().join("coming"))?.flatten() {
            let p = e.path();
            if p.extension().is_some_and(|x| x == "new") {
                let _ = std::fs::remove_file(p);
            }
        }
        // Pieces written down for a file that is not there any more.
        let part: Vec<(String, String)> = {
            let db = self.log.lock();
            let mut q = db.prepare(
                "SELECT DISTINCT f.root, f.path FROM files f JOIN pieces p ON p.root=f.root WHERE f.whole=0",
            )?;
            let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for (root, path) in part {
            if !Path::new(&path).exists() {
                self.log
                    .lock()
                    .execute("DELETE FROM pieces WHERE root=?1", [&root])?;
            }
        }
        Ok(())
    }

    /// Reads all of a file again. True when it is whole and right.
    pub fn verify(&self, root: &str) -> Result<bool> {
        let Some(k) = self.known(root)? else {
            return Ok(false);
        };
        if !k.whole {
            return Ok(false);
        }
        let right = File::open(&k.path)
            .map_err(CoreError::from)
            .and_then(|mut f| hash(&mut f, None));
        match right {
            Ok((list, size)) if size == k.size && list == k.list => {
                self.log.lock().execute(
                    "UPDATE files SET checked=?2 WHERE root=?1",
                    params![root, self.log.now()],
                )?;
                Ok(true)
            }
            _ => {
                self.lost(root)?;
                Ok(false)
            }
        }
    }

    /// Removes the bytes from this disk. What the person left in its own place is not touched.
    pub fn forget(&self, root: &str) -> Result<u64> {
        let Some(k) = self.known(root)? else { return Ok(0) };
        {
            let db = self.log.lock();
            db.execute("DELETE FROM pieces WHERE root=?1", [root])?;
            db.execute("DELETE FROM files WHERE root=?1", [root])?;
            db.execute("DELETE FROM counted_on WHERE root=?1", [root])?;
            db.execute("DELETE FROM fresh WHERE root=?1", [root])?;
        }
        if k.stays {
            return Ok(0);
        }
        match std::fs::remove_file(&k.path) {
            Ok(()) => Ok(k.size),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(0),
            Err(e) => Err(e.into()),
        }
    }

    /// Roots on this disk that no thing speaks of any more. What is only being taken in is none of them.
    pub fn orphans(&self) -> Result<Vec<String>> {
        let old = self.log.now().saturating_sub(crate::log::DAY);
        let db = self.log.lock();
        db.execute("DELETE FROM fresh WHERE at<?1", [old])?;
        let mut q = db.prepare_cached(
            "SELECT root FROM files f WHERE NOT EXISTS(SELECT 1 FROM roots r WHERE r.root=f.root)
               AND NOT EXISTS(SELECT 1 FROM fresh n WHERE n.root=f.root)
               AND NOT EXISTS(SELECT 1 FROM trees t JOIN roots r ON r.root=t.tree WHERE t.root=f.root)",
        )?;
        let rows = q.query_map([], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn move_in(&self, path: &Path, _: &str) -> Result<PathBuf> {
        Ok(path.to_path_buf())
    }
    pub fn forget_orphan(&self, root: &str) -> Result<u64> {
        self.forget(root)
    }
    pub fn find_again(&self) -> Result<Vec<String>> {
        Ok(vec![])
    }

    /// Bytes of whole and half files in yfme's own folder.
    pub fn used(&self) -> Result<u64> {
        Ok(self.log.lock().prepare_cached(
            "SELECT COALESCE(SUM(CASE WHEN whole=1 THEN size ELSE (SELECT COUNT(*) FROM pieces p WHERE p.root=f.root)*4194304 END),0)
               FROM files f WHERE stays=0",
        )?.query_row([], |r| r.get(0))?)
    }

    /// Moves everything to another folder, file by file, and goes on after a stop.
    pub fn move_to(&self, to: &Path, mut said: impl FnMut(u64, u64)) -> Result<()> {
        let old = self.dir();
        if to.starts_with(&old) || old.starts_with(to) {
            return Err(CoreError::Refused("inside itself"));
        }
        std::fs::create_dir_all(to.join("coming"))?;
        let all: Vec<(String, String)> = {
            let db = self.log.lock();
            let mut q = db.prepare("SELECT root, path FROM files WHERE stays=0")?;
            let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let n = all.len() as u64;
        for (i, (root, path)) in all.into_iter().enumerate() {
            let from = PathBuf::from(&path);
            if let Ok(rest) = from.strip_prefix(&old) {
                let dest = to.join(rest);
                if from.exists() {
                    if let Some(d) = dest.parent() {
                        std::fs::create_dir_all(d)?;
                    }
                    if std::fs::rename(&from, &dest).is_err() {
                        let tmp = dest.with_extension("moving");
                        std::fs::copy(&from, &tmp)?;
                        OpenOptions::new().write(true).open(&tmp)?.sync_all()?;
                        std::fs::rename(&tmp, &dest)?;
                    }
                }
                self.log.lock().execute(
                    "UPDATE files SET path=?2 WHERE root=?1",
                    params![root, dest.to_string_lossy()],
                )?;
                let _ = std::fs::remove_file(&from);
            }
            said(i as u64 + 1, n);
        }
        *self.dir.write().unwrap_or_else(|e| e.into_inner()) = to.to_path_buf();
        Ok(())
    }
}

/// A copy of a read-only file must not stay read-only, or it can never be removed.
fn writable(path: &Path) {
    if let Ok(m) = std::fs::metadata(path) {
        let mut p = m.permissions();
        if p.readonly() {
            #[allow(clippy::permissions_set_readonly_false)]
            p.set_readonly(false);
            let _ = std::fs::set_permissions(path, p);
        }
    }
}

/// Makes a rename last through a power cut, where the system has a way.
fn sync_dir(path: &Path) {
    #[cfg(unix)]
    if let Some(d) = path.parent() {
        if let Ok(f) = File::open(d) {
            let _ = f.sync_all();
        }
    }
    #[cfg(not(unix))]
    let _ = path;
}

fn check(list: &[u8], i: u64, bytes: &[u8]) -> Result<()> {
    let at = i as usize * 32;
    let want = list.get(at..at + 32).ok_or(CoreError::Damaged)?;
    if blake3::hash(bytes).as_bytes() != want {
        return Err(CoreError::Damaged);
    }
    Ok(())
}

/// Free space on the disk that holds `path`.
pub fn free_space(path: &Path) -> Option<u64> {
    fs4::available_space(path).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_every_system_takes() {
        for (from, to) in [
            ("../../etc/passwd", "passwd"),
            ("C:\\Users\\x\\a:b?.txt", "a-b-.txt"),
            ("con.txt", "_con.txt"),
            ("LPT1", "_LPT1"),
            ("  .. ", "file"),
            ("photo\u{202e}gpj.exe", "photogpj.exe"),
            ("Größe 10 €.pdf", "Größe 10 €.pdf"),
            ("a\nb.txt", "ab.txt"),
        ] {
            assert_eq!(safe_name(from), to, "{from:?}");
        }
        let long = format!("{}.tar.gz", "ü".repeat(300));
        let s = safe_name(&long);
        assert!(s.len() <= 210 && s.ends_with(".gz"), "{s}");
    }
}
