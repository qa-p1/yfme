//! Folders: a small list of what is inside, and each file on its own. So one file can be fetched without
//! the rest, and a folder dropped again sends only what changed.
use crate::files::{pieces, safe_name, valid_root, Files, Got, How, COPY_UP_TO};
use crate::{CoreError, Result};
use rusqlite::params;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::{Duration, UNIX_EPOCH};

const MOST: usize = 1_000_000;

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Entry {
    /// The path inside the folder, with `/`.
    pub p: String,
    pub root: String,
    pub size: u64,
    /// When it was changed, in milliseconds.
    pub ms: u64,
    /// It may be run.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub x: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Tree {
    pub v: u32,
    pub files: Vec<Entry>,
    /// Links that point outside, and what could not be read.
    #[serde(skip_serializing_if = "zero")]
    pub skipped: u64,
}

fn zero(n: &u64) -> bool {
    *n == 0
}

impl Tree {
    pub fn size(&self) -> u64 {
        self.files.iter().map(|e| e.size).sum()
    }
}

/// A path from another device that would leave the folder is refused, and the whole list with it.
pub fn good_path(p: &str) -> bool {
    !p.is_empty()
        && p.len() < 4096
        && !p.starts_with('/')
        && !p.contains(['\0', '\\'])
        && p.split('/').all(|c| !c.is_empty() && c != "." && c != "..")
        && !(p.len() > 1
            && p.as_bytes()[1] == b':'
            && p.as_bytes()[0].is_ascii_alphabetic()
            && !p.contains('.'))
        && !p
            .get(..3)
            .is_some_and(|d| d.as_bytes()[0].is_ascii_alphabetic() && &d[1..] == ":/")
}

pub fn parse(bytes: &[u8]) -> Result<Tree> {
    let t: Tree = serde_json::from_slice(bytes).map_err(|_| CoreError::Damaged)?;
    if t.files.len() > MOST || t.files.iter().any(|e| !good_path(&e.p) || !valid_root(&e.root)) {
        return Err(CoreError::Damaged);
    }
    Ok(t)
}

/// The list of a folder that is here.
pub fn read(files: &Files, root: &str) -> Result<Tree> {
    if !files.whole(root)? {
        return Err(CoreError::Missing);
    }
    let k = files.known(root)?.ok_or(CoreError::Missing)?;
    parse(&std::fs::read(k.path)?)
}

/// Writes a list down in the table, so that its files are known to belong to something. All its pieces have to be here,
/// it needs no name yet.
pub fn learn(files: &Files, root: &str) -> Result<()> {
    let t = if files.whole(root)? {
        read(files, root)?
    } else {
        let k = files.known(root)?.ok_or(CoreError::Missing)?;
        let mut all = vec![];
        for i in 0..pieces(k.size) {
            all.extend(files.piece(root, i)?);
        }
        parse(&all)?
    };
    let mut db = files.log.lock();
    let tx = db.transaction()?;
    let known: bool = tx.query_row("SELECT EXISTS(SELECT 1 FROM trees WHERE tree=?1)", [root], |r| {
        r.get(0)
    })?;
    if !known {
        let mut q = tx.prepare_cached("INSERT OR IGNORE INTO trees VALUES(?1,?2,?3,?4,?5,?6)")?;
        for e in &t.files {
            q.execute(params![root, e.p, e.root, e.size, e.ms, e.x])?;
        }
    }
    tx.commit()?;
    Ok(())
}

struct Found {
    p: String,
    path: PathBuf,
    size: u64,
    ms: u64,
    x: bool,
}

/// Everything in a folder. Links to files inside it are read as files; links that lead out, and links to
/// folders, which can go in circles, are left out and counted.
fn walk(top: &Path) -> Result<(Vec<Found>, u64)> {
    let real = std::fs::canonicalize(top)?;
    let (mut out, mut skipped) = (vec![], 0u64);
    let mut todo = vec![(top.to_path_buf(), String::new())];
    while let Some((dir, at)) = todo.pop() {
        let entries = match std::fs::read_dir(&dir) {
            Ok(e) => e,
            Err(e) if at.is_empty() => return Err(e.into()),
            Err(_) => {
                skipped += 1;
                continue;
            }
        };
        for e in entries {
            let Ok(e) = e else {
                skipped += 1;
                continue;
            };
            let Some(name) = e.file_name().to_str().map(|n| n.replace('\\', "-")) else {
                skipped += 1;
                continue;
            };
            let p = if at.is_empty() {
                name
            } else {
                format!("{at}/{name}")
            };
            let path = e.path();
            let Ok(kind) = e.file_type() else {
                skipped += 1;
                continue;
            };
            if kind.is_dir() {
                todo.push((path, p));
                continue;
            }
            if kind.is_symlink() {
                let inside = std::fs::canonicalize(&path).is_ok_and(|t| t.starts_with(&real) && t.is_file());
                if !inside {
                    skipped += 1;
                    continue;
                }
            } else if !kind.is_file() {
                skipped += 1; // a socket or a device
                continue;
            }
            match std::fs::metadata(&path) {
                Ok(m) if good_path(&p) => out.push(Found {
                    p,
                    size: m.len(),
                    ms: changed(&m),
                    x: may_run(&m),
                    path,
                }),
                _ => skipped += 1,
            }
            if out.len() > MOST {
                return Err(CoreError::Refused("too many files"));
            }
        }
    }
    out.sort_by(|a, b| a.p.cmp(&b.p));
    Ok((out, skipped))
}

/// How many files and bytes a folder has, before it is taken in.
pub fn measure(top: &Path) -> Result<(u64, u64)> {
    let (f, _) = walk(top)?;
    Ok((f.len() as u64, f.iter().map(|x| x.size).sum()))
}

fn changed(m: &std::fs::Metadata) -> u64 {
    m.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(unix)]
fn may_run(m: &std::fs::Metadata) -> bool {
    use std::os::unix::fs::PermissionsExt;
    m.permissions().mode() & 0o100 != 0
}
#[cfg(not(unix))]
fn may_run(_: &std::fs::Metadata) -> bool {
    false
}

/// Takes a folder in: its files, and the list of them.
pub fn pack(
    files: &Files,
    top: &Path,
    name: &str,
    old: Option<&Tree>,
    said: impl Fn(u64, u64) + Sync,
) -> Result<(Tree, Got)> {
    pack_as(files, top, name, old, None, said)
}

/// As [pack], with a word on how its files are taken in. Without one, a large folder stays where the person has it.
pub fn pack_as(
    files: &Files,
    top: &Path,
    name: &str,
    old: Option<&Tree>,
    how: Option<How>,
    said: impl Fn(u64, u64) + Sync,
) -> Result<(Tree, Got)> {
    let (found, mut skipped) = walk(top)?;
    let size: u64 = found.iter().map(|f| f.size).sum();
    let how = how.unwrap_or(if size > COPY_UP_TO { How::Stay } else { How::Copy });
    let folder = safe_name(name);
    let before: HashMap<&str, &Entry> = old
        .map(|t| t.files.iter().map(|e| (e.p.as_str(), e)).collect())
        .unwrap_or_default();
    let (next, done, stop) = (AtomicUsize::new(0), AtomicUsize::new(0), AtomicBool::new(false));
    let out: Mutex<Vec<Option<Entry>>> = Mutex::new(vec![None; found.len()]);
    let error: Mutex<Option<CoreError>> = Mutex::new(None);
    std::thread::scope(|s| {
        for _ in 0..found.len().clamp(1, 8) {
            s.spawn(|| {
                while !stop.load(Ordering::Relaxed) {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    let Some(f) = found.get(i) else { break };
                    // Unchanged since the last time: it is here already and need not be read again.
                    let same = before.get(f.p.as_str()).filter(|e| {
                        e.size == f.size && e.ms == f.ms && files.whole(&e.root).unwrap_or(false)
                    });
                    let got = match same {
                        Some(e) => Ok(Got {
                            root: e.root.clone(),
                            size: e.size,
                        }),
                        None => files.keep(&f.path, &format!("{folder}/{}", f.p), how),
                    };
                    match got {
                        Ok(g) => {
                            let x = f.x || (cfg!(not(unix)) && before.get(f.p.as_str()).is_some_and(|e| e.x));
                            crate::held(&out)[i] = Some(Entry {
                                p: f.p.clone(),
                                root: g.root,
                                size: g.size,
                                ms: f.ms,
                                x,
                            });
                        }
                        // One file that is in use or gone does not stop the rest. A full disk does.
                        Err(CoreError::Changed) => {}
                        Err(CoreError::Io(e))
                            if matches!(
                                e.kind(),
                                std::io::ErrorKind::NotFound | std::io::ErrorKind::PermissionDenied
                            ) => {}
                        Err(e) => {
                            stop.store(true, Ordering::Relaxed);
                            *crate::held(&error) = Some(e);
                        }
                    }
                    said(
                        done.fetch_add(1, Ordering::Relaxed) as u64 + 1,
                        found.len() as u64,
                    );
                }
            });
        }
    });
    if let Some(e) = error.into_inner().unwrap_or_else(|e| e.into_inner()) {
        return Err(e);
    }
    let out = out.into_inner().unwrap_or_else(|e| e.into_inner());
    skipped += out.iter().filter(|e| e.is_none()).count() as u64;
    let tree = Tree {
        v: 1,
        files: out.into_iter().flatten().collect(),
        skipped,
    };
    let got = files.keep_bytes(&serde_json::to_vec(&tree)?, &format!("lists/{folder}.json"))?;
    learn(files, &got.root)?;
    Ok((tree, got))
}

/// The names to write on this system: those it refuses are changed, and no two may fall together.
pub fn names(tree: &Tree, strict: bool, one_case: bool) -> Vec<PathBuf> {
    let mut dirs: HashMap<String, String> = HashMap::new();
    let mut taken: HashSet<String> = HashSet::new();
    let fold = |s: &str| if one_case { s.to_lowercase() } else { s.to_string() };
    let mut out = vec![];
    for e in &tree.files {
        let parts: Vec<&str> = e.p.split('/').collect();
        let (mut from, mut to) = (String::new(), String::new());
        for (i, part) in parts.iter().enumerate() {
            from = if from.is_empty() {
                part.to_string()
            } else {
                format!("{from}/{part}")
            };
            let last = i + 1 == parts.len();
            if !last {
                if let Some(d) = dirs.get(&from) {
                    to.clone_from(d);
                    continue;
                }
            }
            let good = if strict { safe_name(part) } else { part.to_string() };
            let (stem, ext) = match good.rsplit_once('.') {
                Some((s, x)) if last && !s.is_empty() => (s.to_string(), format!(".{x}")),
                _ => (good.clone(), String::new()),
            };
            let mut n = 1;
            to = loop {
                let name = if n == 1 {
                    good.clone()
                } else {
                    format!("{stem} ({n}){ext}")
                };
                let full = if to.is_empty() {
                    name
                } else {
                    format!("{to}/{name}")
                };
                if taken.insert(fold(&full)) {
                    break full;
                }
                n += 1;
            };
            if !last {
                dirs.insert(from.clone(), to.clone());
            }
        }
        out.push(PathBuf::from(to));
    }
    out
}

/// Writes a folder out as it was, with dates and the run mark. All its files must be here.
pub fn unpack(files: &Files, tree: &Tree, to: &Path) -> Result<()> {
    for (e, rel) in tree.files.iter().zip(names(
        tree,
        cfg!(windows),
        cfg!(any(windows, target_os = "macos")),
    )) {
        let k = files
            .known(&e.root)?
            .filter(|k| k.whole)
            .ok_or(CoreError::Missing)?;
        let dest = to.join(rel);
        if let Some(d) = dest.parent() {
            std::fs::create_dir_all(d)?;
        }
        std::fs::copy(&k.path, &dest)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = if e.x { 0o755 } else { 0o644 };
            std::fs::set_permissions(&dest, std::fs::Permissions::from_mode(mode))?;
        }
        let f = File::options().write(true).open(&dest)?;
        if e.ms > 0 {
            f.set_modified(UNIX_EPOCH + Duration::from_millis(e.ms))?;
        }
    }
    Ok(())
}

/// What is in one part of the folder: folders first, each with the size of all in it.
pub fn list(tree: &Tree, at: &str) -> Vec<(String, u64, u64, Option<Entry>)> {
    let pre = if at.is_empty() {
        String::new()
    } else {
        format!("{}/", at.trim_end_matches('/'))
    };
    let mut dirs: std::collections::BTreeMap<String, (u64, u64)> = Default::default();
    let mut own = vec![];
    for e in &tree.files {
        let Some(rest) = e.p.strip_prefix(&pre) else {
            continue;
        };
        match rest.split_once('/') {
            Some((d, _)) => {
                let x = dirs.entry(d.to_string()).or_default();
                x.0 += 1;
                x.1 += e.size;
            }
            None => own.push((rest.to_string(), 1, e.size, Some(e.clone()))),
        }
    }
    dirs.into_iter()
        .map(|(d, (n, s))| (d, n, s, None))
        .chain(own)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(p: &[&str]) -> Tree {
        Tree {
            v: 1,
            files: p
                .iter()
                .map(|p| Entry {
                    p: p.to_string(),
                    root: "0".repeat(64),
                    ..Default::default()
                })
                .collect(),
            skipped: 0,
        }
    }

    #[test]
    fn a_list_that_leaves_the_folder_is_refused() {
        for p in [
            "../x",
            "a/../../x",
            "/etc/x",
            "C:/x",
            "a//b",
            "",
            "a/./b",
            "a\\..\\b",
            "a\0",
        ] {
            assert!(parse(&serde_json::to_vec(&t(&[p])).unwrap()).is_err(), "{p:?}");
        }
        assert!(parse(&serde_json::to_vec(&t(&["a/b..c", "con", "a:b.txt", ".x"])).unwrap()).is_ok());
    }

    #[test]
    fn names_that_a_system_refuses_are_changed() {
        let n = names(
            &t(&["A/x.txt", "a/x.txt", "a/X.txt", "con", "b:c.txt", "b-c.txt"]),
            true,
            true,
        );
        let n: Vec<_> = n.iter().map(|p| p.to_string_lossy().replace('\\', "/")).collect();
        assert_eq!(
            n,
            [
                "A/x.txt",
                "a (2)/x.txt",
                "a (2)/X (2).txt",
                "_con",
                "b-c.txt",
                "b-c (2).txt"
            ]
        );
        assert_eq!(
            names(&t(&["A/x", "a/x"]), false, false),
            [PathBuf::from("A/x"), PathBuf::from("a/x")]
        );
    }
}
