//! A copy of the whole chat on a disk of the person's own, sealed. Only what is new is written, and the last
//! good backup stays usable whatever happens in the middle: `head.json` is replaced last.
//!
//! `<folder>/yfme-backup/`: `keys.json`, `head.json`, `log/<n>`, `files/<first two>/<name>`. Names are BLAKE3 with
//! the backup's key, so the disk shows nothing.
//!
//! One without a password is the copy that stays when yfme is deleted (`copy.rs`): its key lies in `keys.json`, and files that lie
//! next to it in yfme's own folder are named there and not written twice.
use crate::engine::Engine;
use crate::files::{Files, PIECE};
use crate::log::{Have, Log, Op, DAY};
use crate::seal::{seal, unseal, unwrap, wrap, write_private, Wrapped, PLAIN};
use crate::{folder, held, hex, link, unhex, CoreError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::Instant;

const FOLDER: &str = "yfme-backup";
/// After this many parts the log is written anew, so what is gone for good is gone here too.
const PARTS: usize = 40;
/// Parts below this size are put together.
const SMALL_PART: u64 = 100 * 1024;

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Keys {
    v: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    password: Option<Wrapped>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    words: Option<Wrapped>,
    /// The key as it is, of one without a password.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    open: Option<String>,
}

/// What `head.json` holds, sealed.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Head {
    pub at: u64,
    /// The parts of the log, oldest first.
    pub logs: Vec<String>,
    pub have: Have,
    /// Every file: its name on the disk, its root and its size.
    pub files: BTreeMap<String, (String, u64)>,
    pub things: u64,
    pub bytes: u64,
    /// Files that were not on this device, so they are not in here.
    pub away: u64,
    /// There are hidden things in it, which only its key opens.
    pub hides: bool,
    pub device: String,
    /// The chat's key, or the key as the PIN opens it.
    pub key: Option<String>,
    pub wrapped: Option<Wrapped>,
    /// Files that lie as they are next to `yfme-backup`: the root, the path from there and the size.
    pub beside: BTreeMap<String, (String, u64)>,
    /// The device that wrote it.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub who: Option<crate::place::Who>,
    /// When the log in it was written anew, and what was hidden or pinned then. Without a password no word may stay in it that
    /// is hidden by now.
    pub anew: u64,
    pub marks: (u64, u64),
}

/// What this device knows about its backup. In the data folder, readable by the owner only.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Own {
    pub folder: String,
    pub key: String,
    pub words: String,
    pub at: u64,
    pub bytes: u64,
    pub away: u64,
    pub nightly: bool,
    pub written: bool,
    pub problem: Option<String>,
}

#[derive(Default)]
pub struct Running {
    pub now: Mutex<Option<(u64, u64)>>,
    pub stop: AtomicBool,
}

/// The place of the backup in a folder or on a disk.
pub fn place(folder: &Path) -> PathBuf {
    if folder.ends_with(FOLDER) {
        folder.to_path_buf()
    } else {
        folder.join(FOLDER)
    }
}

pub struct Backup {
    at: PathBuf,
    key: [u8; 32],
    /// It has no password.
    pub open: bool,
}

/// Makes the keys of a new backup. Gives the twelve words, which are shown once and can be shown again here.
pub fn make(folder: &Path, password: &str) -> Result<(Backup, String)> {
    if password.chars().count() < 6 {
        return Err(CoreError::Refused("short password"));
    }
    let at = place(folder);
    if at.join("keys.json").exists() {
        return Err(CoreError::Refused("there is one already"));
    }
    std::fs::create_dir_all(at.join("log"))?;
    std::fs::create_dir_all(at.join("files"))?;
    let key: [u8; 32] = rand::random();
    let entropy: [u8; 16] = rand::random();
    let words = bip39::Mnemonic::from_entropy(&entropy)
        .map_err(|_| CoreError::Damaged)?
        .to_string();
    let k = Keys {
        v: 1,
        password: Some(wrap(&key, password)?),
        words: Some(wrap(&key, &words)?),
        open: None,
    };
    write_private(&at.join("keys.json"), &serde_json::to_vec_pretty(&k)?)?;
    Ok((Backup { at, key, open: false }, words))
}

/// Makes one without a password, for the copy that this device keeps by itself.
pub fn make_open(folder: &Path) -> Result<Backup> {
    let at = place(folder);
    std::fs::create_dir_all(at.join("log"))?;
    std::fs::create_dir_all(at.join("files"))?;
    let key: [u8; 32] = rand::random();
    let k = Keys {
        v: 1,
        password: None,
        words: None,
        open: Some(hex(&key)),
    };
    // Never over one that is there, also when this device was not allowed to see it.
    let mut f = File::options()
        .write(true)
        .create_new(true)
        .open(at.join("keys.json"))?;
    f.write_all(&serde_json::to_vec_pretty(&k)?)?;
    f.sync_all()?;
    Ok(Backup { at, key, open: true })
}

/// Opens one that has no password. `None` when it has one.
pub fn open_without(folder: &Path) -> Result<Option<Backup>> {
    let (at, k) = keys(folder)?;
    let Some(key) = k.open else {
        return Ok(None);
    };
    let key = unhex(&key)
        .and_then(|k| k.try_into().ok())
        .ok_or(CoreError::Damaged)?;
    Ok(Some(Backup { at, key, open: true }))
}

/// Which of twelve words cannot be right, counted from 0. Empty and `true` when they fit together.
pub fn check_words(text: &str) -> (Vec<usize>, bool) {
    let list = bip39::Language::English.word_list();
    let all: Vec<String> = text.split_whitespace().map(str::to_lowercase).collect();
    let bad: Vec<usize> = all
        .iter()
        .enumerate()
        .filter(|(_, w)| !list.contains(&w.as_str()))
        .map(|(i, _)| i)
        .collect();
    let ok = bad.is_empty() && all.len() == 12 && bip39::Mnemonic::parse_normalized(&all.join(" ")).is_ok();
    (bad, ok)
}

pub fn open_with_password(folder: &Path, password: &str) -> Result<Backup> {
    let (at, k) = keys(folder)?;
    Ok(Backup {
        key: unwrap(k.password.as_ref().ok_or(CoreError::WrongPassword)?, password)?,
        at,
        open: false,
    })
}

pub fn open_with_words(folder: &Path, words: &str) -> Result<Backup> {
    let words: Vec<String> = words.split_whitespace().map(str::to_lowercase).collect();
    if !check_words(&words.join(" ")).1 {
        return Err(CoreError::WrongPassword);
    }
    let (at, k) = keys(folder)?;
    Ok(Backup {
        key: unwrap(
            k.words.as_ref().ok_or(CoreError::WrongPassword)?,
            &words.join(" "),
        )?,
        at,
        open: false,
    })
}

pub fn open_with_key(folder: &Path, key: &str) -> Result<Backup> {
    let at = place(folder);
    if !at.join("keys.json").is_file() {
        return Err(CoreError::Missing);
    }
    let key = unhex(key)
        .and_then(|k| k.try_into().ok())
        .ok_or(CoreError::Damaged)?;
    Ok(Backup { at, key, open: false })
}

/// The folder that holds the newest copy without a password: the one that was picked, or one that yfme made in it because another
/// backup lay there. The picked one, when there is none.
pub fn newest(folder: &Path) -> PathBuf {
    let made = (1..10).map(|n| {
        folder.join(if n == 1 {
            "yfme".into()
        } else {
            format!("yfme {n}")
        })
    });
    std::iter::once(folder.to_path_buf())
        .chain(made)
        .filter_map(|f| {
            let head = open_without(&f).ok().flatten()?.head().ok().flatten()?;
            Some((head.at, f))
        })
        .max_by_key(|x| x.0)
        .map_or_else(|| folder.to_path_buf(), |x| x.1)
}

fn keys(folder: &Path) -> Result<(PathBuf, Keys)> {
    let at = place(folder);
    let b = std::fs::read(at.join("keys.json")).map_err(|_| CoreError::Missing)?;
    let k: Keys = serde_json::from_slice(&b).map_err(|_| CoreError::Damaged)?;
    if k.v != 1 {
        return Err(CoreError::NotSupported("version"));
    }
    Ok((at, k))
}

/// Everything that belongs to the chat and is whole here, and the files that are not.
fn all_files(files: &Files) -> Result<(BTreeMap<String, u64>, HashSet<String>)> {
    let roots: Vec<(String, u64, bool)> = {
        let db = files.log.lock();
        let mut q = db.prepare_cached(
            "SELECT DISTINCT r.root, r.size, r.tree FROM roots r JOIN things t ON t.id=r.item WHERE t.removed=0 AND (t.kind<>'clip' OR t.pinned=1)",
        )?;
        let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
        rows.collect::<rusqlite::Result<_>>()?
    };
    let (mut out, mut away) = (BTreeMap::new(), HashSet::new());
    for (root, _, tree) in roots {
        match files.known(&root)?.filter(|k| k.whole) {
            Some(k) => {
                if tree {
                    // The list of a sealed folder is opened by nobody here; its files have rows of their own.
                    if let Ok(t) = folder::read(files, &root) {
                        for e in t.files {
                            match files.known(&e.root)?.filter(|k| k.whole) {
                                Some(k) => {
                                    out.insert(e.root, k.size);
                                }
                                None => {
                                    away.insert(e.root);
                                }
                            }
                        }
                    }
                }
                out.insert(root, k.size);
            }
            None => {
                away.insert(root);
            }
        }
    }
    Ok((out, away))
}

impl Backup {
    pub fn key(&self) -> String {
        hex(&self.key)
    }

    fn name(&self, what: &str) -> String {
        let k = blake3::derive_key("yfme backup names", &self.key);
        blake3::keyed_hash(&k, what.as_bytes()).to_hex()[..40].to_string()
    }

    fn file(&self, name: &str) -> PathBuf {
        self.at.join("files").join(&name[..2]).join(name)
    }

    /// The folder that `yfme-backup` lies in.
    pub fn beside(&self) -> PathBuf {
        self.at.parent().map(Path::to_path_buf).unwrap_or_default()
    }

    pub fn head(&self) -> Result<Option<Head>> {
        match std::fs::read(self.at.join("head.json")) {
            Ok(b) => Ok(Some(serde_json::from_slice(&unseal(&self.key, &b, b"head")?)?)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e.into()),
        }
    }

    /// Bytes that a backup now would write.
    pub fn fresh(&self, files: &Files) -> Result<u64> {
        let old = self.head()?.unwrap_or_default();
        let (all, _) = all_files(files)?;
        Ok(all
            .iter()
            .filter(|(r, _)| !old.files.contains_key(&self.name(r)))
            .map(|(_, s)| s)
            .sum())
    }

    /// Writes what is new. `go` hears how far it is, and stops it with `false`.
    pub fn run(&self, files: &Files, head: Head, mut go: impl FnMut(u64, u64) -> bool) -> Result<Head> {
        let stopped = || CoreError::Refused("stopped");
        let log = &files.log;
        let old = self.head()?.unwrap_or_default();
        let (all, missing) = all_files(files)?;
        // A file that is in there and not here any more stays in there: this device let it go because others had it, or its disk
        // damaged it. It goes only when no thing speaks of it, and only when this device knows all that the backup knows.
        let mine = log.have()?;
        let knows = old
            .have
            .iter()
            .all(|(d, n)| mine.get(d).copied().unwrap_or(0) >= *n);
        let apart = !old.have.is_empty() && old.have.keys().all(|d| !mine.contains_key(d));
        if self.open && !knows {
            // It lies beside the files of another chat. They are brought back first, or the new one goes somewhere else.
            return Err(CoreError::Refused("another chat"));
        }
        if apart && (old.key != head.key || old.wrapped != head.wrapped) && old.hides {
            // Another chat with another key. One backup cannot open the hidden things of both.
            return Err(CoreError::Refused("another chat"));
        }
        let mut stays: BTreeMap<String, (String, u64)> = BTreeMap::new();
        for (name, (root, size)) in &old.files {
            if !all.contains_key(root) && (!knows || files.speaks_of(root)?) && self.file(name).is_file() {
                stays.insert(name.clone(), (root.clone(), *size));
            }
        }
        let away = missing
            .iter()
            .filter(|r| !stays.contains_key(&self.name(r)))
            .count() as u64;
        let mut new = Head {
            at: log.now(),
            bytes: stays.values().map(|x| x.1).sum(),
            files: stays,
            away,
            hides: log.counts()?.hidden > 0 || (old.hides && !knows),
            ..head
        };
        let of: u64 = all.values().sum();
        if self.open {
            new.marks = marks(log)?;
        }
        let beside = self.beside();
        for (root, (path, size)) in &old.beside {
            // It still lies there, though this device does not count it as here, as after a bringing back that was stopped.
            let there = beside.join(path).metadata().is_ok_and(|m| m.len() == *size);
            if !all.contains_key(root) && there && files.speaks_of(root)? {
                new.beside.insert(root.clone(), (path.clone(), *size));
                new.bytes += size;
            }
        }
        let mut done = 0;
        // Files first: a log that speaks of files that are not there would be no backup.
        let mut written: Vec<String> = vec![];
        for (root, size) in &all {
            new.bytes += size;
            if self.open {
                let at = files.known(root)?.filter(|k| k.whole).map(|k| k.path);
                if let Some(p) = at.as_deref().and_then(|p| path_from(&beside, p)) {
                    new.beside.insert(root.clone(), (p, *size));
                    done += size;
                    continue;
                }
            }
            let name = self.name(root);
            new.files.insert(name.clone(), (root.clone(), *size));
            let to = self.file(&name);
            if to.metadata().is_ok_and(|m| m.len() == sealed_size(*size)) {
                done += size;
                if !go(done, of) {
                    return Err(stopped());
                }
                continue;
            }
            let k = files.known(root)?.filter(|k| k.whole).ok_or(CoreError::Missing)?;
            if let Some(d) = to.parent() {
                std::fs::create_dir_all(d)?;
            }
            let base = done;
            self.write(&k.path, &to, *size, name.as_bytes(), |n| go(base + n, of))?
                .then_some(())
                .ok_or_else(stopped)?;
            done += size;
            written.push(name);
        }
        // The log: only what came since, or all of it now and then.
        let anew = old.logs.is_empty()
            || if self.open {
                new.marks != old.marks || new.at.saturating_sub(old.anew) > 7 * DAY
            } else {
                old.logs.len() >= PARTS && knows
            };
        new.anew = if anew { new.at } else { old.anew };
        let clips = if self.open {
            loose_clips(log)?
        } else {
            HashSet::new()
        };
        let mut have = if anew { Have::new() } else { old.have.clone() };
        new.logs = if anew { vec![] } else { old.logs.clone() };
        let turn = old
            .logs
            .iter()
            .filter_map(|l| l.parse::<u64>().ok())
            .max()
            .unwrap_or(0);
        let mut n = turn;
        let mut fresh = vec![];
        loop {
            let mut ops = log.missing(&have, 2000)?;
            if ops.is_empty() {
                break;
            }
            for o in &ops {
                let h = have.entry(o.dev.clone()).or_default();
                *h = o.seq.max(*h);
            }
            // What was only copied goes by itself after some days. Nothing of it is written where no password protects it.
            for o in ops.iter_mut().filter(|o| clips.contains(&o.item)) {
                if !matches!(o.field.as_str(), "removed" | "until") {
                    o.value = Value::Null;
                }
            }
            n += 1;
            fresh.push(self.write_part(n, &ops)?);
            if !go(done, of) {
                return Err(stopped());
            }
        }
        if self.open && !anew {
            // It is written after every change. Many small parts become one.
            let small = |l: &String| {
                self.at
                    .join("log")
                    .join(l)
                    .metadata()
                    .is_ok_and(|m| m.len() < SMALL_PART)
            };
            let tail = new.logs.iter().rev().take_while(|l| small(l)).count();
            if tail >= PARTS {
                let mut all = vec![];
                for l in new.logs.split_off(new.logs.len() - tail) {
                    all.extend(self.log_part(&l)?);
                }
                n += 1;
                let name = self.write_part(n, &all)?;
                self.log_part(&name)?;
                new.logs.push(name);
            }
        }
        // Read back: the whole log, and one piece in 50 of what was written now. The copy that is written all day reads only what
        // is new, and all of it once a week.
        new.logs.extend(fresh.iter().cloned());
        new.have = have;
        new.things = log.counts()?.things;
        for l in if self.open && !anew { &fresh } else { &new.logs } {
            self.log_part(l)?;
        }
        let mut at = blake3::hash(new.at.to_string().as_bytes()).as_bytes()[0] as u64 % 50;
        let mut seen = 0u64;
        for name in &written {
            let Some((_, size)) = new.files.get(name) else {
                continue;
            };
            let pieces = size.div_ceil(PLAIN as u64).max(1);
            while at < seen + pieces {
                self.piece(name, at - seen)?;
                at += 50;
            }
            seen += pieces;
        }
        if !go(of, of) {
            return Err(stopped());
        }
        write_private(
            &self.at.join("head.json"),
            &seal(&self.key, &serde_json::to_vec(&new)?, b"head")?,
        )?;
        // Only now what nobody needs any more.
        for l in old.logs.iter().filter(|l| !new.logs.contains(l)) {
            let _ = std::fs::remove_file(self.at.join("log").join(l));
        }
        for name in old.files.keys().filter(|n| !new.files.contains_key(*n)) {
            let _ = std::fs::remove_file(self.file(name));
        }
        Ok(new)
    }

    /// Seals one file piece by piece. Goes on with what a stopped backup left.
    fn write(
        &self,
        from: &Path,
        to: &Path,
        size: u64,
        name: &[u8],
        mut go: impl FnMut(u64) -> bool,
    ) -> Result<bool> {
        let part = to.with_extension("part");
        // Not `append`: Windows lets no file that was opened so be made shorter.
        let mut out = File::options()
            .create(true)
            .truncate(false)
            .write(true)
            .open(&part)?;
        // After a power cut the last pieces may have a length and no bytes. What cannot be opened is written again.
        let there = out.metadata()?.len() / PIECE as u64;
        let mut i = 0;
        {
            let mut old = File::open(&part)?;
            let mut b = vec![0; PIECE];
            while i < there {
                old.read_exact(&mut b)?;
                if unseal(&self.key, &b, &about(name, i)).is_err() {
                    break;
                }
                i += 1;
            }
        }
        out.set_len(i * PIECE as u64)?;
        out.seek(SeekFrom::End(0))?;
        let mut f = File::open(from)?;
        f.seek(SeekFrom::Start(i * PLAIN as u64))?;
        let mut buf = vec![0; PLAIN];
        loop {
            let from = i * PLAIN as u64;
            let n = (size.saturating_sub(from)).min(PLAIN as u64) as usize;
            f.read_exact(&mut buf[..n])?;
            out.write_all(&seal(&self.key, &buf[..n], &about(name, i))?)?;
            i += 1;
            if !go(from + n as u64) {
                return Ok(false);
            }
            if i * PLAIN as u64 >= size {
                break;
            }
        }
        out.sync_all()?;
        drop(out);
        std::fs::rename(part, to)?;
        Ok(true)
    }

    fn piece(&self, name: &str, i: u64) -> Result<Vec<u8>> {
        let mut f = File::open(self.file(name))?;
        f.seek(SeekFrom::Start(i * PIECE as u64))?;
        let mut b = vec![];
        f.take(PIECE as u64).read_to_end(&mut b)?;
        unseal(&self.key, &b, &about(name.as_bytes(), i))
    }

    fn write_part(&self, n: u64, ops: &[Op]) -> Result<String> {
        let name = n.to_string();
        std::fs::create_dir_all(self.at.join("log"))?;
        write_private(
            &self.at.join("log").join(&name),
            &seal(&self.key, &serde_json::to_vec(ops)?, name.as_bytes())?,
        )?;
        Ok(name)
    }

    pub fn log_part(&self, name: &str) -> Result<Vec<Op>> {
        let b = std::fs::read(self.at.join("log").join(name))?;
        Ok(serde_json::from_slice(&unseal(&self.key, &b, name.as_bytes())?)?)
    }

    /// Reads all of it. Gives the names of what is damaged, as the person knows them.
    pub fn check(&self) -> Result<Vec<String>> {
        let head = self.head()?.ok_or(CoreError::Missing)?;
        let mut bad = vec![];
        for l in &head.logs {
            if self.log_part(l).is_err() {
                bad.push(format!("log/{l}"));
            }
        }
        for (name, (root, size)) in &head.files {
            let pieces = size.div_ceil(PLAIN as u64).max(1);
            if (0..pieces).any(|i| self.piece(name, i).is_err()) {
                bad.push(root.clone());
            }
        }
        Ok(bad)
    }

    /// Puts the whole chat into this log, and its files into this folder. What is damaged is left out and named.
    pub fn restore(
        &self,
        files: &Files,
        mut go: impl FnMut(u64, u64) -> bool,
    ) -> Result<(Head, Vec<String>)> {
        let head = self.head()?.ok_or(CoreError::Missing)?;
        for l in &head.logs {
            files.log.apply(&self.log_part(l)?)?;
        }
        let names = names_of(&files.log)?;
        let (mut done, mut bad) = (0, vec![]);
        let beside = self.beside();
        for (root, (path, size)) in &head.beside {
            if !files.whole(root)? {
                let from = beside.join(path);
                let name = names.get(root).cloned().unwrap_or_else(|| {
                    let own = from.file_name().map(|n| n.to_string_lossy().into_owned());
                    own.unwrap_or_else(|| "file".into())
                });
                let there = if path.split('/').any(|p| p == "..") {
                    false
                } else if from.starts_with(files.dir()) {
                    files.adopt(root, &from, *size, &name)?
                } else if from.metadata().is_ok_and(|m| m.len() == *size) {
                    // It was carried to another device, and stays whole there.
                    files.keep(&from, &name, crate::files::How::Copy)?.root == *root
                } else {
                    false
                };
                if !there {
                    bad.push(root.clone());
                }
            }
            done += size;
            if !go(done, head.bytes) {
                return Err(CoreError::Refused("stopped"));
            }
        }
        for (name, (root, size)) in &head.files {
            if !files.whole(root)? {
                let tmp = files.scratch();
                let made: Result<bool> = (|| {
                    let mut out = File::create(&tmp)?;
                    for i in 0..size.div_ceil(PLAIN as u64).max(1) {
                        out.write_all(&self.piece(name, i)?)?;
                        if !go(done + i * PLAIN as u64, head.bytes) {
                            return Ok(false);
                        }
                    }
                    Ok(true)
                })();
                match made {
                    Ok(true) => {
                        let as_name = names
                            .get(root)
                            .cloned()
                            .unwrap_or_else(|| format!("small/{}", &root[..12]));
                        let got = files.keep(&tmp, &as_name, crate::files::How::Take)?;
                        if got.root != *root {
                            bad.push(root.clone());
                        }
                    }
                    Ok(false) => {
                        let _ = std::fs::remove_file(&tmp);
                        return Err(CoreError::Refused("stopped"));
                    }
                    Err(e) => {
                        let _ = std::fs::remove_file(&tmp);
                        if e.code() == "disk_full" {
                            return Err(e);
                        }
                        bad.push(root.clone());
                    }
                }
            }
            done += size;
        }
        go(head.bytes, head.bytes);
        Ok((head, bad))
    }
}

/// Like `2026-03/Rent contract.pdf`, for a file that lies in `folder` or below.
fn path_from(folder: &Path, file: &Path) -> Option<String> {
    let rest = file.strip_prefix(folder).ok()?;
    let parts: Option<Vec<&str>> = rest.iter().map(|p| p.to_str()).collect();
    parts.map(|p| p.join("/"))
}

/// How many things are hidden, and how many copies are pinned.
fn marks(log: &Log) -> Result<(u64, u64)> {
    Ok(log.lock().query_row(
        "SELECT (SELECT COUNT(*) FROM things WHERE hidden>0), (SELECT COUNT(*) FROM things WHERE kind='clip' AND pinned=1)",
        [],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?)
}

/// Copies that nobody pinned.
fn loose_clips(log: &Log) -> Result<HashSet<String>> {
    let db = log.lock();
    let mut q = db.prepare("SELECT id FROM things WHERE kind='clip' AND pinned=0")?;
    let rows = q.query_map([], |r| r.get(0))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

fn about(name: &[u8], i: u64) -> Vec<u8> {
    [name, b"/", i.to_string().as_bytes()].concat()
}

fn sealed_size(size: u64) -> u64 {
    size + size.div_ceil(PLAIN as u64).max(1) * crate::seal::EXTRA as u64
}

/// The names files had, so that a restored folder looks as before.
fn names_of(log: &Log) -> Result<BTreeMap<String, String>> {
    let mut out = BTreeMap::new();
    let db = log.lock();
    let mut q = db.prepare("SELECT value FROM fields WHERE field='files' AND value<>'null'")?;
    let mut rows = q.query([])?;
    while let Some(r) = rows.next()? {
        for f in crate::thing::files_of(Some(&serde_json::from_str(&r.get::<_, String>(0)?)?)) {
            if !f.name.is_empty() && f.role == "main" && !f.tree {
                out.insert(f.root, crate::files::safe_name(&f.name));
            }
        }
    }
    Ok(out)
}

impl Engine {
    fn own_backup(&self) -> Own {
        std::fs::read(self.dir.join("backup.json"))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    fn keep_own(&self, o: &Own) -> Result<()> {
        write_private(&self.dir.join("backup.json"), &serde_json::to_vec_pretty(o)?)
    }

    /// Says four things about copies, each until the person took note of it (the setting `note`): that the last backup is more
    /// than 14 days old; that the copy outside of the app does not go on; once, as soon as there is something to lose, that there is one copy of everything; and once, after a
    /// week, that the chat and its copy are on the same phone.
    pub fn backup_note(&self, now: u64) -> Result<()> {
        let number = |k: &str| self.settings.get(&self.log, k).as_u64().unwrap_or(0);
        let (seen, told) = (number("backup_seen"), number("note_at"));
        let alone = self.log.others()?.is_empty();
        let says = self.settings.get(&self.log, "note");
        let mut copy = self.own_copy();
        let copied = copy.at > 0 && copy.problem.is_none();
        let still = match says.as_str() {
            Some("old_backup") => now.saturating_sub(seen) > 14 * DAY,
            Some("one_copy") => alone && seen == 0 && !copied,
            Some("one_phone") => alone && seen == 0,
            Some("copy_stands") => self.copy_stands(),
            // The app said this one: a chat from before lies on this phone.
            Some("old_chat") => true,
            _ => false,
        };
        if still {
            return Ok(());
        }
        let first: u64 = self
            .log
            .lock()
            .query_row("SELECT COALESCE(MIN(hlc),0)>>16 FROM ops WHERE item IN (SELECT id FROM things WHERE kind<>'clip' AND removed=0)", [], |r| r.get(0))?;
        let new = if self.copy_stands() && !copy.said {
            copy.said = true;
            self.keep_copy(&copy)?;
            Some("copy_stands")
        } else if seen > 0 && now.saturating_sub(seen.max(told)) > 14 * DAY {
            Some("old_backup")
        } else if seen == 0 && told == 0 && alone && first > 0 && !copied {
            Some("one_copy")
        } else if seen == 0
            && copy.told == 0
            && alone
            && first > 0
            && copied
            && now.saturating_sub(first) > 7 * DAY
        {
            // The copy on the phone stays when yfme is deleted. It does not when the phone is lost.
            copy.told = now;
            self.keep_copy(&copy)?;
            Some("one_phone")
        } else {
            None
        };
        if new.is_none() && says.is_null() {
            return Ok(());
        }
        self.settings.set(&self.log, "note", json!(new))?;
        if new.is_some() {
            self.settings.set(&self.log, "note_at", json!(now))?;
        }
        self.refresh();
        Ok(())
    }

    /// For the page Backup.
    pub fn backup_state(&self) -> Result<Value> {
        let o = self.own_backup();
        if o.folder.is_empty() {
            return Ok(json!({ "folder": null, "running": Value::Null, "copy": self.copy_state() }));
        }
        let there = place(Path::new(&o.folder)).join("keys.json").is_file();
        let fresh = if there {
            open_with_key(Path::new(&o.folder), &o.key)
                .and_then(|b| b.fresh(&self.files))
                .unwrap_or(0)
        } else {
            0
        };
        let running = held(&self.backup.now).map(|(a, b)| json!({ "done": a, "of": b }));
        Ok(json!({
            "folder": o.folder, "there": there, "at": if o.at > 0 { Some(o.at) } else { None }, "bytes": o.bytes, "away": o.away, "fresh": fresh,
            "nightly": o.nightly, "words": o.words, "written": o.written, "problem": o.problem, "running": running,
            "copy": self.copy_state(),
        }))
    }

    pub fn backup_set(
        &self,
        nightly: Option<bool>,
        written: Option<bool>,
        folder: Option<&str>,
    ) -> Result<()> {
        let mut o = self.own_backup();
        o.nightly = nightly.unwrap_or(o.nightly);
        o.written = written.unwrap_or(o.written);
        if let Some(at) = folder {
            open_with_key(Path::new(at), &o.key)?;
            o.folder = at.into();
        }
        self.keep_own(&o)
    }

    /// Starts a backup and comes back at once. The first time it makes the keys and gives the words.
    pub fn backup_run(&self, folder: &str, password: Option<&str>) -> Result<Value> {
        let mut o = self.own_backup();
        let mut now = held(&self.backup.now);
        if now.is_some() {
            return Ok(json!({ "running": true }));
        }
        let at = PathBuf::from(if folder.is_empty() { &o.folder } else { folder });
        if at.as_os_str().is_empty() || !at.is_dir() {
            return Err(CoreError::Missing);
        }
        if at.starts_with(&self.dir) || at.starts_with(self.files.dir()) {
            return Err(CoreError::Refused("inside yfme"));
        }
        let same = Path::new(&o.folder) == at && !o.key.is_empty();
        let mut words = None;
        let b = if same {
            open_with_key(&at, &o.key)?
        } else if place(&at).join("keys.json").exists() {
            // A disk that holds a backup already, of this chat or of an older one.
            open_with_password(&at, password.unwrap_or(""))?
        } else {
            let (b, w) = make(&at, password.unwrap_or(""))?;
            words = Some(w.clone());
            o.words = w;
            b
        };
        if !same {
            o = Own {
                folder: at.to_string_lossy().into(),
                key: b.key(),
                nightly: true,
                words: if words.is_some() { o.words } else { String::new() },
                ..Default::default()
            };
        }
        o.problem = None;
        self.keep_own(&o)?;
        *now = Some((0, 0));
        drop(now);
        self.backup.stop.store(false, Ordering::SeqCst);
        let me = self.clone();
        std::thread::Builder::new()
            .name("backup".into())
            .spawn(move || me.backup_now(b, o))?;
        self.refresh();
        Ok(json!({ "running": true, "words": words }))
    }

    /// What a backup says about this chat before anything is in it.
    pub(crate) fn head_now(&self) -> Head {
        let wrapped = self.seal.wrapped(&self.log).ok().flatten();
        Head {
            device: self.node.name(),
            who: Some(self.who()),
            key: if wrapped.is_none() {
                self.seal.key().ok().map(|k| hex(&k))
            } else {
                None
            },
            wrapped,
            ..Default::default()
        }
    }

    fn backup_now(&self, b: Backup, mut o: Own) {
        let head = self.head_now();
        let mut told = Instant::now();
        let out = b.run(&self.files, head, |a, of| {
            *held(&self.backup.now) = Some((a, of));
            if told.elapsed().as_millis() > 400 {
                told = Instant::now();
                self.refresh();
            }
            !self.backup.stop.load(Ordering::Relaxed)
        });
        match out {
            Ok(h) => {
                (o.at, o.bytes, o.away, o.problem) = (h.at, h.bytes, h.away, None);
                let _ = self.settings.set(&self.log, "backup_seen", json!(h.at));
            }
            Err(e) => {
                log::warn!("backup: {}", e.code());
                o.problem = Some(if e.why() == "stopped" {
                    "stopped".into()
                } else {
                    e.code().into()
                });
            }
        }
        // What was changed on the page meanwhile stays.
        let now = self.own_backup();
        let _ = self.keep_own(&Own {
            nightly: now.nightly,
            written: now.written,
            ..o
        });
        *held(&self.backup.now) = None;
        self.event(json!({ "t": "backed_up", "problem": self.own_backup().problem }));
        self.refresh();
    }

    /// Asked every ten minutes: at night, when the disk is there and the last one is from another day.
    pub fn backup_nightly(&self) -> Result<()> {
        let o = self.own_backup();
        if !o.nightly || o.key.is_empty() || held(&self.backup.now).is_some() {
            return Ok(());
        }
        let now = self.log.now();
        let z = self.habits.read().unwrap_or_else(|e| e.into_inner()).1.clone();
        let local = z.local(now);
        let hour = local.rem_euclid(DAY as i64) / 3_600_000;
        let days = local.div_euclid(DAY as i64) - z.local(o.at).div_euclid(DAY as i64);
        let due = days >= 1 && (hour < 6 || days >= 2);
        if due && place(Path::new(&o.folder)).join("keys.json").is_file() {
            self.backup_run("", None)?;
        }
        Ok(())
    }

    fn open_backup(&self, folder: &str, password: Option<&str>, words: Option<&str>) -> Result<Backup> {
        let at = &newest(Path::new(folder));
        if let Some(b) = open_without(at)? {
            return Ok(b);
        }
        match (password, words) {
            (_, Some(w)) if !w.trim().is_empty() => open_with_words(at, w),
            (Some(p), _) => open_with_password(at, p),
            _ => Err(CoreError::WrongPassword),
        }
    }

    /// What a backup holds, before anything is brought back.
    pub fn restore_look(&self, folder: &str, password: Option<&str>, words: Option<&str>) -> Result<Value> {
        let h = self
            .open_backup(folder, password, words)?
            .head()?
            .ok_or(CoreError::Missing)?;
        // Whether this can be the device that wrote it: surely, or only the person knows.
        let same = match &h.who {
            Some(w) if w.kind != self.node.kind() => None,
            Some(w) if !w.phone.is_empty() && w.phone == self.phone => Some("yes"),
            _ => Some("ask"),
        };
        let free = crate::files::free_space(&self.files.dir());
        Ok(
            json!({ "at": h.at, "things": h.things, "bytes": h.bytes, "files": h.files.len() + h.beside.len(), "device": h.device, "away": h.away, "free": free,
                "same": same }),
        )
    }

    /// Brings a chat back from a disk. When this is the device that wrote it, installed again, it goes on as that one. Otherwise it is
    /// a new one, and the others wait on the list for "remove or keep".
    /// `here`: the folder is the one this phone keeps its copy in. Its files stay where they lie, and the copy goes on.
    /// `stays`: the copy goes on there too, but its files are only for reading back, as on an iPhone. `same`: the person said whether
    /// this is the device that wrote it. Without that it is, when it lies in this phone's own folder or the phone knows itself.
    pub async fn restore(
        &self,
        folder: &str,
        password: Option<&str>,
        words: Option<&str>,
        here: bool,
        stays: bool,
        same: Option<bool>,
    ) -> Result<Value> {
        let b = self.open_backup(folder, password, words)?;
        let own_hidden = self.log.counts()?.hidden;
        let me = self.clone();
        let (head, bad) = tokio::task::spawn_blocking(move || {
            let h = b.head()?.ok_or(CoreError::Missing)?;
            // The same backup again, after a stop: what is hidden here came out of it.
            let same = match (&h.key, &h.wrapped) {
                (Some(k), _) => me.seal.key().is_ok_and(|x| hex(&x) == *k),
                (_, w) => w.is_some() && me.seal.wrapped(&me.log)? == *w,
            };
            if own_hidden > 0 && !same {
                // Two keys for one chat cannot be. Hidden things here are shown first.
                return Err(CoreError::Refused("hidden things here"));
            }
            if !same {
                // Before the first hidden thing comes, so that a stop on the way leaves none that nobody can open.
                match h
                    .key
                    .as_deref()
                    .and_then(unhex)
                    .and_then(|k| <[u8; 32]>::try_from(k).ok())
                {
                    Some(k) => me.seal.take(k, true)?,
                    // The PIN of the old chat opens it, as before.
                    None if h.wrapped.is_some() => me.seal.forget(),
                    None => {}
                }
            }
            // What lies in this phone's own folder stays where it is and takes no room.
            let here = here && b.open;
            if here {
                me.files_to(&b.beside())?;
            }
            let more: u64 = if here {
                h.files.values().map(|f| f.1).sum()
            } else {
                h.bytes
            };
            if crate::files::free_space(&me.files.dir()).is_some_and(|f| f < more) {
                return Err(std::io::Error::from(std::io::ErrorKind::StorageFull).into());
            }
            let mut told = Instant::now();
            let out = b.restore(&me.files, |a, of| {
                if told.elapsed().as_millis() > 300 || a == of {
                    told = Instant::now();
                    me.event(json!({ "t": "restoring", "done": a, "of": of }));
                }
                !me.backup.stop.load(Ordering::Relaxed)
            })?;
            if here {
                me.copy_goes_on(&b)?;
            }
            Ok(out)
        })
        .await
        .map_err(link)??;
        let same = self
            .once(head.who.as_ref(), &head.device)?
            .filter(|(_, sure)| same.unwrap_or(*sure || here))
            .map(|(id, _)| id);
        let others = self.came_anew(same.as_deref(), head.who.as_ref())?;
        if stays {
            // Whatever keeps it from going on is said on the page Backup. The chat is back all the same.
            if let Err(e) = self.copy_on(folder, false, true, false, true) {
                log::warn!("copy: {}", e.code());
            }
        }
        let me = self.clone();
        tokio::task::spawn_blocking(move || crate::keep::sweep(&me.files).and_then(|_| me.count_all()))
            .await
            .map_err(link)??;
        self.emit(json!({ "e": "lists" }));
        self.changed(vec!["all".into()]);
        Ok(json!({ "things": head.things, "damaged": bad.len(), "devices": others, "same": same.is_some() }))
    }

    /// This device takes its place in a chat that was here before it: as `same`, when it was that one. Gives how many old devices wait
    /// for "remove or keep".
    pub(crate) fn came_anew(&self, same: Option<&str>, who: Option<&crate::place::Who>) -> Result<usize> {
        self.log.add_device(&self.log.me, &self.node.name())?;
        self.log.set(
            &format!("device:{}", self.log.me),
            "kind",
            json!(self.node.kind()),
        )?;
        if let Some(old) = same {
            self.take_place(old, who)?;
        }
        let mut others = self.log.others()?;
        if same.is_some() && who.is_some() {
            // They take this one in by themselves.
            others.clear();
        }
        self.settings.set(&self.log, "old_devices", json!(others))?;
        Ok(others.len())
    }

    /// Writes down anew how much of each thing is here.
    pub fn count_all(&self) -> Result<()> {
        let ids: Vec<String> = {
            let db = self.log.lock();
            let mut q = db.prepare("SELECT id FROM things WHERE files>0")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for id in ids {
            crate::keep::count(&self.files, &id)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;

    fn chat(dir: &Path, n: usize) -> Arc<Files> {
        let log = Arc::new(Log::open(&dir.join("log.db"), &format!("dev{n}")).unwrap());
        Arc::new(Files::new(log, dir.join("files")).unwrap())
    }
    fn put(f: &Files, i: usize, bytes: &[u8]) -> String {
        let id = format!("{i:032x}");
        let g = f.keep_bytes(bytes, &format!("f{i}.bin")).unwrap();
        f.log
            .set_all(&[
                (id.clone(), "kind".into(), json!("file")),
                (id.clone(), "at".into(), json!(i + 1)),
                (id.clone(), "text".into(), json!(format!("walrus {i}"))),
                (
                    id.clone(),
                    "files".into(),
                    json!([{ "role": "main", "name": format!("f{i}.bin"), "root": g.root, "size": g.size }]),
                ),
            ])
            .unwrap();
        g.root
    }

    #[test]
    fn it_comes_back_as_it_was() {
        let (d, disk, e) = (
            tempfile::tempdir().unwrap(),
            tempfile::tempdir().unwrap(),
            tempfile::tempdir().unwrap(),
        );
        let a = chat(d.path(), 1);
        for i in 0..30 {
            put(&a, i, &vec![i as u8; i * 1000]);
        }
        let big = put(
            &a,
            99,
            &(0..PIECE + 777).map(|i| (i % 251) as u8).collect::<Vec<_>>(),
        );
        let (b, words) = make(disk.path(), "blue disk").unwrap();
        assert_eq!(b.fresh(&a).unwrap(), b.fresh(&a).unwrap());
        b.run(&a, Head::default(), |_, _| true).unwrap();
        assert_eq!(b.fresh(&a).unwrap(), 0);
        // Only what is new.
        put(&a, 200, b"new one");
        assert_eq!(b.fresh(&a).unwrap(), 7);
        a.log.set(&format!("{:032x}", 3), "note", json!("later")).unwrap();
        let h = b.run(&a, Head::default(), |_, _| true).unwrap();
        assert_eq!((h.logs.len(), h.files.len()), (2, 32));
        // The disk shows no name and no word.
        let mut all = vec![];
        fn walk(d: &Path, all: &mut Vec<PathBuf>) {
            for x in std::fs::read_dir(d).unwrap().flatten() {
                if x.path().is_dir() {
                    walk(&x.path(), all)
                } else {
                    all.push(x.path())
                }
            }
        }
        walk(disk.path(), &mut all);
        for p in &all {
            let bytes = std::fs::read(p).unwrap();
            assert!(
                !p.to_string_lossy().contains(&big[..12]) && !bytes.windows(6).any(|w| w == b"walrus"),
                "{p:?}"
            );
        }
        // By password, by words, and not by anything else.
        assert!(matches!(
            open_with_password(disk.path(), "Blue disk"),
            Err(CoreError::WrongPassword)
        ));
        assert_eq!(check_words(&words), (vec![], true));
        let mut typo: Vec<&str> = words.split(' ').collect();
        typo[4] = "wlrus";
        assert_eq!(check_words(&typo.join(" ")), (vec![4], false));
        assert!(matches!(
            open_with_words(disk.path(), &typo.join(" ")),
            Err(CoreError::WrongPassword)
        ));
        let r = open_with_words(disk.path(), &words.to_uppercase()).unwrap();
        let n = chat(e.path(), 2);
        let (_, bad) = r.restore(&n, |_, _| true).unwrap();
        assert_eq!(
            (bad.len(), n.log.picture().unwrap() == a.log.picture().unwrap()),
            (0, true)
        );
        assert!(n.whole(&big).unwrap());
        assert!(n.dir().read_dir().unwrap().count() > 0);
        // One flipped byte is found and named, and the rest still comes back.
        let p = b.file(&b.name(&big));
        let mut x = std::fs::read(&p).unwrap();
        x[PIECE + 50] ^= 1;
        std::fs::write(&p, x).unwrap();
        assert_eq!(b.check().unwrap(), vec![big.clone()]);
        let f = tempfile::tempdir().unwrap();
        let n = chat(f.path(), 3);
        assert_eq!(
            open_with_password(disk.path(), "blue disk")
                .unwrap()
                .restore(&n, |_, _| true)
                .unwrap()
                .1,
            vec![big]
        );
        assert!(n.log.picture().unwrap() == a.log.picture().unwrap());
    }

    #[test]
    fn stopped_anywhere_the_last_good_one_opens() {
        let (d, disk) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let a = chat(d.path(), 1);
        for i in 0..6 {
            put(&a, i, &vec![i as u8; 20_000]);
        }
        let (b, _) = make(disk.path(), "blue disk").unwrap();
        b.run(&a, Head::default(), |_, _| true).unwrap();
        let mut last = a.log.picture().unwrap();
        for turn in 0..100u64 {
            put(&a, 100 + turn as usize, &vec![turn as u8; 5000 + turn as usize]);
            let mut left = turn * 7 % 23;
            let done = b.run(&a, Head::default(), |_, _| {
                left = left.wrapping_sub(1);
                left != 0
            });
            if done.is_ok() {
                last = a.log.picture().unwrap();
            }
            let t = tempfile::tempdir().unwrap();
            let n = chat(t.path(), 2);
            let (_, bad) = b.restore(&n, |_, _| true).unwrap();
            assert!(bad.is_empty() && n.log.picture().unwrap() == last, "turn {turn}");
        }
    }
}
