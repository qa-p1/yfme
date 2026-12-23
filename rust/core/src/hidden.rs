//! Hiding a thing: its words become one sealed value and its files become sealed files, on every device.
//!
//! A thing's files are sealed with a key of their own, and that key lies in the sealed value. So when a
//! chat joins another one, only the small values are sealed again.
use crate::files::{Files, How};
use crate::folder::{self, Entry, Tree};
use crate::log::{is_thing, stays_plain, Log};
use crate::node::{b64, unb64};
use crate::seal::{plain_size, seal, seal_file, unseal, unseal_file, Seal};
use crate::thing::{files_of, FileRef, Thing};
use crate::{hex, unhex, CoreError, Result};
use serde_json::{json, Map, Value};
use std::path::PathBuf;

/// A sealed value longer than this lies in a file.
const INLINE: usize = 150 * 1024;
const KEY: &str = "_key";

type Change = (String, String, Value);

fn key_of(m: &Map<String, Value>) -> Result<[u8; 32]> {
    m.get(KEY)
        .and_then(Value::as_str)
        .and_then(unhex)
        .and_then(|k| k.try_into().ok())
        .ok_or(CoreError::Damaged)
}

fn close(
    files: &Files,
    id: &str,
    m: &Map<String, Value>,
    key: &[u8; 32],
) -> Result<(Value, Option<FileRef>)> {
    let blob = seal(key, &serde_json::to_vec(m)?, id.as_bytes())?;
    if blob.len() <= INLINE {
        return Ok((json!(b64(&blob)), None));
    }
    let got = files.keep_bytes(&blob, "sealed/words")?;
    let r = FileRef {
        role: "thumb".into(),
        name: String::new(),
        root: got.root.clone(),
        size: got.size,
        sealed: true,
        ..Default::default()
    };
    Ok((json!({ "root": got.root }), Some(r)))
}

fn open(files: &Files, id: &str, v: &Value, key: &[u8; 32]) -> Result<Map<String, Value>> {
    let blob = match v {
        Value::String(s) => unb64(s).ok_or(CoreError::Damaged)?,
        v => {
            let root = v["root"].as_str().ok_or(CoreError::Damaged)?;
            if !files.whole(root)? {
                return Err(CoreError::Missing);
            }
            let k = files.known(root)?.ok_or(CoreError::Missing)?;
            std::fs::read(k.path)?
        }
    };
    Ok(serde_json::from_slice(&unseal(key, &blob, id.as_bytes())?)?)
}

/// The changes that seal a hidden thing again, for a chat with another key.
pub fn again(files: &Files, id: &str, v: &Value, old: &[u8; 32], new: &[u8; 32]) -> Result<Vec<Change>> {
    let m = open(files, id, v, old)?;
    let (v, extra) = close(files, id, &m, new)?;
    let mut roots = files_of(files.log.get(id, "hroots")?.as_ref());
    roots.retain(|r| r.role != "thumb" || !r.name.is_empty());
    roots.extend(extra);
    Ok(vec![
        (id.into(), "hroots".into(), serde_json::to_value(roots)?),
        (id.into(), "sealed".into(), v),
    ])
}

/// A small file that belongs to a field, like the places of the words on a picture.
fn one(m: &Map<String, Value>, k: &str) -> Option<FileRef> {
    m.get(k)
        .and_then(|v| files_of(Some(&json!([v]))).pop())
        .filter(|x| !x.root.is_empty())
}

fn sealed_name(root: &str) -> String {
    format!("sealed/{}", root.get(..12).unwrap_or(root))
}

/// Seals one file that is here. Gives the reference to the sealed one.
fn seal_one(files: &Files, key: &[u8; 32], root: &str) -> Result<(String, u64)> {
    if !files.whole(root)? {
        return Err(CoreError::Missing);
    }
    let k = files.known(root)?.ok_or(CoreError::Missing)?;
    let tmp = files.scratch();
    let done = seal_file(key, &k.path, &tmp)
        .and_then(|_| files.keep(&tmp, &sealed_name(&crate::log::new_id()), How::Take));
    let _ = std::fs::remove_file(&tmp);
    done.map(|g| (g.root, g.size))
}

fn unseal_one(files: &Files, key: &[u8; 32], root: &str, name: &str) -> Result<(String, u64)> {
    if !files.whole(root)? {
        return Err(CoreError::Missing);
    }
    let k = files.known(root)?.ok_or(CoreError::Missing)?;
    let tmp = files.scratch();
    let done = unseal_file(key, &k.path, &tmp).and_then(|_| files.keep(&tmp, name, How::Take));
    let _ = std::fs::remove_file(&tmp);
    done.map(|g| (g.root, g.size))
}

/// Seals one file or folder of a thing, and adds what the other devices need to fetch it.
fn close_file(
    files: &Files,
    own: &[u8; 32],
    x: &mut FileRef,
    role: &str,
    roots: &mut Vec<FileRef>,
) -> Result<()> {
    if !x.tree {
        let (root, size) = seal_one(files, own, &x.root)?;
        roots.push(FileRef {
            role: role.into(),
            name: "x".into(),
            root: root.clone(),
            size,
            sealed: true,
            ..Default::default()
        });
        (x.root, x.size, x.sealed) = (root, size, true);
        return Ok(());
    }
    let tree = folder::read(files, &x.root)?;
    let mut names = Tree {
        v: 1,
        ..Default::default()
    };
    let mut plain = Tree {
        v: 1,
        ..Default::default()
    };
    for (n, e) in tree.files.iter().enumerate() {
        let (root, size) = seal_one(files, own, &e.root)?;
        plain.files.push(Entry {
            p: n.to_string(),
            root: root.clone(),
            size,
            ..Default::default()
        });
        names.files.push(Entry {
            root,
            size: e.size,
            ..e.clone()
        });
    }
    let all: u64 = plain.files.iter().map(|e| e.size).sum();
    // Without a name in it.
    let open = files.keep_bytes(&serde_json::to_vec(&plain)?, "sealed/list")?;
    folder::learn(files, &open.root)?;
    let whole = files.keep_bytes(&serde_json::to_vec(&names)?, "sealed/names")?;
    let (root, size) = seal_one(files, own, &whole.root)?;
    files.forget(&whole.root)?;
    roots.push(FileRef {
        role: role.into(),
        name: "list".into(),
        root: open.root,
        size: open.size,
        tree: true,
        all: Some(all),
        ..Default::default()
    });
    roots.push(FileRef {
        role: "thumb".into(),
        name: "names".into(),
        root: root.clone(),
        size,
        sealed: true,
        ..Default::default()
    });
    (x.root, x.size, x.sealed) = (root, size, true);
    Ok(())
}

/// Whether the file of an older version is on no device at all, so that nothing is lost with it. When another device may have
/// it, it is fetched, and the person is told that it is not here yet.
fn elsewhere(files: &Files, x: &FileRef) -> Result<bool> {
    let missing = |r: &str| -> Result<bool> { Ok(!files.whole(r)?) };
    let mut gone = missing(&x.root)?;
    if !gone && x.tree && !x.sealed {
        for e in folder::read(files, &x.root)?.files {
            gone |= missing(&e.root)?;
        }
    }
    if !gone {
        return Ok(false);
    }
    if files.log.others()?.is_empty() {
        return Ok(true);
    }
    crate::keep::tap_root(files, &x.root)?;
    Err(CoreError::Missing)
}

/// Hides things. Their files must be here: a device cannot seal what it does not have.
pub fn hide(files: &Files, seals: &Seal, ids: &[String]) -> Result<()> {
    let log = &files.log;
    let key = seals.key()?;
    for id in ids.iter().filter(|i| is_thing(i)) {
        let f = log.fields(id)?;
        if f.contains_key("sealed") {
            tuck(files, seals, id)?;
            continue;
        }
        if !f.contains_key("kind") {
            continue;
        }
        let own: [u8; 32] = rand::random();
        let mut m: Map<String, Value> = f
            .iter()
            .filter(|(k, _)| !stays_plain(k))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        m.remove("read_by");
        m.retain(|k, _| !k.starts_with("job/"));
        let mut list = files_of(m.get("files"));
        let mut roots: Vec<FileRef> = vec![];
        for x in list.iter_mut() {
            let role = x.role.clone();
            close_file(files, &own, x, &role, &mut roots)?;
        }
        for (k, x) in ["boxes", "lines"]
            .iter()
            .flat_map(|k| one(&m, k).map(|x| (*k, x)))
            .collect::<Vec<_>>()
        {
            if let Ok((root, size)) = seal_one(files, &own, &x.root) {
                let r = FileRef {
                    role: "thumb".into(),
                    name: k.into(),
                    root,
                    size,
                    sealed: true,
                    ..Default::default()
                };
                m.insert(k.into(), serde_json::to_value(&r)?);
                roots.push(r);
            }
        }
        // Older versions keep their words, and their files stay out of reach of a search.
        for (k, v) in m.iter_mut().filter(|(k, _)| k.starts_with("ver/")) {
            let _ = k;
            if let Some(list) = v.get("files").map(|f| files_of(Some(f))) {
                let mut out = vec![];
                for mut x in list {
                    if !elsewhere(files, &x)? {
                        close_file(files, &own, &mut x, "part", &mut roots)?;
                        out.push(x);
                    }
                }
                v["files"] = serde_json::to_value(out)?;
            }
        }
        if !list.is_empty() {
            m.insert("files".into(), serde_json::to_value(&list)?);
        }
        m.insert(KEY.into(), json!(hex(&own)));
        let (v, extra) = close(files, id, &m, &key)?;
        roots.extend(extra);
        let mut set: Vec<Change> = vec![];
        if !roots.is_empty() {
            set.push((id.clone(), "hroots".into(), serde_json::to_value(roots)?));
        }
        set.push((id.clone(), "hidden".into(), json!(log.now())));
        set.push((id.clone(), "sealed".into(), v));
        log.set_all(&set)?;
    }
    log.settle()
}

/// A device that did not know yet may have changed a hidden thing in the open. That goes in too.
fn tuck(files: &Files, seals: &Seal, id: &str) -> Result<()> {
    let log = &files.log;
    let f = log.fields(id)?;
    let new: Vec<(&String, &Value)> = f.iter().filter(|(k, _)| !stays_plain(k)).collect();
    if new.is_empty() {
        return Ok(());
    }
    let set: Vec<(String, Value)> = new
        .into_iter()
        .filter(|(k, _)| *k != "files")
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    let list = files_of(f.get("files"));
    if list.is_empty() {
        return change(files, seals, id, &set);
    }
    // Another file was put in there: it becomes the one of the thing, and the one before an older version.
    let v = f.get("sealed").ok_or(CoreError::Missing)?;
    let m = open(files, id, v, &seals.key()?)?;
    let own = key_of(&m)?;
    let mut roots = files_of(f.get("hroots"));
    for r in roots.iter_mut().filter(|r| r.role != "thumb") {
        r.role = "part".into();
    }
    let mut out = vec![];
    for mut x in list {
        let role = x.role.clone();
        close_file(files, &own, &mut x, &role, &mut roots)?;
        out.push(x);
    }
    let mut set = set;
    if let Some(old) = m.get("files") {
        set.push((
            format!("ver/{}", log.now() << 16),
            json!({ "files": old, "by": log.me }),
        ));
    }
    set.push(("files".into(), serde_json::to_value(out)?));
    log.set(id, "hroots", serde_json::to_value(roots)?)?;
    change(files, seals, id, &set)
}

/// Changes that other devices made in the open, because they did not know yet, to things that are hidden. While it is unlocked
/// they go in as well: nothing of a hidden thing may stay readable on a disk.
pub fn tuck_all(files: &Files, seals: &Seal) -> Result<Vec<String>> {
    if !seals.is_open() {
        return Ok(vec![]);
    }
    let ids: Vec<String> = {
        let db = files.log.lock();
        let mut q = db.prepare_cached(
            "SELECT DISTINCT f.item FROM things t JOIN fields f ON f.item=t.id WHERE t.hidden>0 AND f.value<>'null'
               AND f.field NOT IN ('removed','until','hidden','sealed','hroots','at','pinned') AND f.field NOT LIKE 'on/%' LIMIT 100",
        )?;
        let rows = q.query_map([], |r| r.get(0))?;
        rows.collect::<rusqlite::Result<_>>()?
    };
    let mut out = vec![];
    for id in ids {
        match tuck(files, seals, &id) {
            Ok(()) => out.push(id),
            // Its file is still on the way.
            Err(e) => log::info!("hidden: a change waits: {}", e.code()),
        }
    }
    if !out.is_empty() {
        files.log.settle()?;
    }
    Ok(out)
}

/// Changes fields of a hidden thing while it is open.
pub fn change(files: &Files, seals: &Seal, id: &str, set: &[(String, Value)]) -> Result<()> {
    let log = &files.log;
    let key = seals.key()?;
    let v = log
        .get(id, "sealed")?
        .filter(|v| !v.is_null())
        .ok_or(CoreError::Missing)?;
    let mut m = open(files, id, &v, &key)?;
    let mut plain: Vec<Change> = vec![];
    for (k, v) in set {
        if stays_plain(k) {
            plain.push((id.into(), k.clone(), v.clone()));
        } else if v.is_null() {
            m.remove(k);
        } else {
            m.insert(k.clone(), v.clone());
        }
    }
    let (v, extra) = close(files, id, &m, &key)?;
    if let Some(x) = extra {
        let mut roots = files_of(log.get(id, "hroots")?.as_ref());
        roots.retain(|r| r.role != "thumb" || !r.name.is_empty());
        roots.push(x);
        plain.push((id.into(), "hroots".into(), serde_json::to_value(roots)?));
    }
    plain.push((id.into(), "sealed".into(), v));
    log.set_all(&plain)?;
    Ok(())
}

/// A hidden thing as it is, for the page behind the lock.
pub fn look(files: &Files, seals: &Seal, id: &str) -> Result<Option<Thing>> {
    let Some(mut t) = files.log.thing(id)? else {
        return Ok(None);
    };
    let Some(v) = t.f.get("sealed").cloned() else {
        return Ok(Some(t));
    };
    let mut m = open(files, id, &v, &seals.key()?)?;
    m.remove(KEY);
    let mut list = files_of(m.get("files"));
    for x in list.iter_mut().filter(|x| !x.tree) {
        x.size = plain_size(x.size);
    }
    if !list.is_empty() {
        m.insert("files".into(), serde_json::to_value(list)?);
    }
    for k in ["sealed", "hroots"] {
        t.f.remove(k);
    }
    for (k, v) in m {
        t.f.entry(k).or_insert(v);
    }
    t.kind = crate::thing::known_kind(t.text("kind")).to_string();
    Ok(Some(t))
}

/// The key of a sealed file, to open its pieces in memory.
pub fn key_for(files: &Files, seals: &Seal, root: &str) -> Result<[u8; 32]> {
    let key = seals.key()?;
    for id in files.log.things_of(root)? {
        if let Some(v) = files.log.get(&id, "sealed")?.filter(|v| !v.is_null()) {
            return key_of(&open(files, &id, &v, &key)?);
        }
    }
    Err(CoreError::Missing)
}

/// The list of a hidden folder, with its names.
pub fn tree(files: &Files, seals: &Seal, root: &str) -> Result<Tree> {
    let key = key_for(files, seals, root)?;
    let k = files.known(root)?.filter(|k| k.whole).ok_or(CoreError::Missing)?;
    let bytes = std::fs::read(k.path)?;
    let mut plain = vec![];
    for (i, part) in bytes.chunks(crate::files::PIECE).enumerate() {
        plain.extend(unseal(&key, part, &(i as u64).to_be_bytes())?);
    }
    folder::parse(&plain)
}

/// Puts things back in the open, with their files. Those must be here.
pub fn show(files: &Files, seals: &Seal, ids: &[String]) -> Result<()> {
    let log = &files.log;
    let key = seals.key()?;
    for id in ids {
        let Some(v) = log.get(id, "sealed")?.filter(|v| !v.is_null()) else {
            if log.get(id, "hidden")?.is_some_and(|v| !v.is_null()) {
                log.set(id, "hidden", Value::Null)?;
            }
            continue;
        };
        let mut m = open(files, id, &v, &key)?;
        let own = key_of(&m)?;
        m.remove(KEY);
        let back = |x: &mut FileRef| -> Result<()> {
            let name = if x.name.is_empty() {
                "file".to_string()
            } else {
                x.name.clone()
            };
            if x.tree {
                let mut names = tree(files, seals, &x.root)?;
                for e in names.files.iter_mut() {
                    (e.root, e.size) = unseal_one(
                        files,
                        &own,
                        &e.root,
                        &format!("{}/{}", crate::files::safe_name(&name), e.p),
                    )?;
                }
                let got = files.keep_bytes(&serde_json::to_vec(&names)?, &format!("lists/{name}.json"))?;
                folder::learn(files, &got.root)?;
                (x.root, x.size, x.sealed) = (got.root, got.size, false);
            } else {
                let (root, size) = unseal_one(files, &own, &x.root, &crate::files::safe_name(&name))?;
                (x.root, x.size, x.sealed) = (root, size, false);
            }
            Ok(())
        };
        let mut list = files_of(m.get("files"));
        for x in list.iter_mut() {
            back(x)?;
        }
        if !list.is_empty() {
            m.insert("files".into(), serde_json::to_value(&list)?);
        }
        for (k, x) in ["boxes", "lines"]
            .iter()
            .flat_map(|k| one(&m, k).map(|x| (*k, x)))
            .collect::<Vec<_>>()
        {
            match unseal_one(files, &own, &x.root, &format!("words/{k}.json")) {
                Ok((root, size)) => m.insert(
                    k.into(),
                    serde_json::to_value(FileRef {
                        root,
                        size,
                        sealed: false,
                        ..x
                    })?,
                ),
                Err(_) => m.remove(k),
            };
        }
        for (_, v) in m.iter_mut().filter(|(k, _)| k.starts_with("ver/")) {
            if let Some(list) = v.get("files").map(|f| files_of(Some(f))) {
                let mut out = vec![];
                for mut x in list {
                    if !elsewhere(files, &x)? {
                        back(&mut x)?;
                        out.push(x);
                    }
                }
                v["files"] = serde_json::to_value(out)?;
            }
        }
        let mut set: Vec<Change> = vec![
            (id.clone(), "sealed".into(), Value::Null),
            (id.clone(), "hroots".into(), Value::Null),
            (id.clone(), "hidden".into(), Value::Null),
        ];
        set.extend(m.into_iter().map(|(k, v)| (id.clone(), k, v)));
        log.set_all(&set)?;
    }
    Ok(())
}

/// Where a sealed file is opened for a moment, for something that can only read files. In yfme's own folder,
/// and removed when yfme starts.
pub fn open_for_now(files: &Files, seals: &Seal, root: &str) -> Result<PathBuf> {
    let key = key_for(files, seals, root)?;
    let k = files.known(root)?.filter(|k| k.whole).ok_or(CoreError::Missing)?;
    let to = files.scratch_open();
    unseal_file(&key, &k.path, &to)?;
    Ok(to)
}

impl Log {
    /// Hidden things and what is sealed of them.
    pub fn sealed(&self) -> Result<Vec<(String, Value)>> {
        let ids: Vec<String> = {
            let db = self.lock();
            let mut q = db.prepare_cached("SELECT id FROM things WHERE hidden>0 ORDER BY at, id")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let mut out = vec![];
        for id in ids {
            if let Some(v) = self.get(&id, "sealed")?.filter(|v| !v.is_null()) {
                out.push((id, v));
            }
        }
        Ok(out)
    }

    /// The things that a file belongs to, folders included.
    pub fn things_of(&self, root: &str) -> Result<Vec<String>> {
        let db = self.lock();
        let mut q = db.prepare_cached(
            "SELECT item FROM roots WHERE root=?1 UNION SELECT r.item FROM trees t JOIN roots r ON r.root=t.tree WHERE t.root=?1",
        )?;
        let rows = q.query_map([root], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }
}
