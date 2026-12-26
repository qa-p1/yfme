//! Folders on a computer that send themselves: what appears in them appears in the chat. A folder can also be
//! kept with its older versions.
use crate::bring::left_alone;
use crate::engine::{phone, Engine};
use crate::files::{How, COPY_UP_TO};
use crate::thing::{kind_of_file, mime_of, Drop, DropFile, FileRef};
use crate::{hex, CoreError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

/// One watched folder, as it stands in the setting `watched`.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Watched {
    pub path: String,
    pub on: bool,
    /// Send only to this device.
    pub to: Option<String>,
    /// All of it, with folders inside, and what a file was before.
    pub versions: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Seen {
    size: u64,
    ms: u64,
    /// The thing it became. Empty for what was there before.
    thing: String,
    root: String,
}

/// A file is taken when it did not change for this long.
const STILL: Duration = Duration::from_millis(1500);
const AT_ONCE: usize = 200;

fn stat(p: &Path) -> Option<(u64, u64)> {
    let m = p.symlink_metadata().ok().filter(|m| m.is_file())?;
    let ms = m
        .modified()
        .ok()?
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_millis() as u64;
    Some((m.len(), ms))
}

fn walk(top: &Path, deep: bool) -> BTreeMap<PathBuf, (u64, u64)> {
    let mut out = BTreeMap::new();
    let mut dirs = vec![top.to_path_buf()];
    while let Some(d) = dirs.pop() {
        for e in std::fs::read_dir(d).into_iter().flatten().flatten() {
            if left_alone(&e.file_name().to_string_lossy()) {
                continue;
            }
            match e.file_type() {
                Ok(t) if t.is_dir() && deep => dirs.push(e.path()),
                Ok(t) if t.is_file() => {
                    if let Some(s) = stat(&e.path()) {
                        out.insert(e.path(), s);
                    }
                }
                _ => {}
            }
        }
    }
    out
}

fn mark(top: &str) -> String {
    format!("seen/{}/", hex(&blake3::hash(top.as_bytes()).as_bytes()[..8]))
}

impl Engine {
    pub fn watched(&self) -> Vec<Watched> {
        serde_json::from_value(self.settings.get(&self.log, "watched")).unwrap_or_default()
    }

    /// Whether a folder may be watched: it is there, and yfme does not write into it itself.
    pub fn may_watch(&self, path: &Path) -> Result<()> {
        let p = path.canonicalize().map_err(|_| CoreError::Missing)?;
        if !p.is_dir() {
            return Err(CoreError::Missing);
        }
        let mut own = vec![self.dir.clone(), self.files.dir()];
        for (r, _) in crate::rules::all(&self.log)? {
            own.extend(
                r.then
                    .iter()
                    .filter(|a| a.get("device") == Some(&json!(self.log.me)))
                    .filter_map(|a| a.get("path")?.as_str().map(PathBuf::from)),
            );
        }
        for o in own.iter().filter_map(|o| o.canonicalize().ok()) {
            if p.starts_with(&o) || o.starts_with(&p) {
                return Err(CoreError::Refused("own folder"));
            }
        }
        Ok(())
    }

    fn seen(&self, top: &str) -> Result<BTreeMap<String, Seen>> {
        let m = mark(top);
        let db = self.log.lock();
        let mut q = db.prepare_cached("SELECT k, v FROM local WHERE k>=?1 AND k<?2")?;
        let rows = q.query_map([&m, &format!("{}0", m.trim_end_matches('/'))], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })?;
        let mut out = BTreeMap::new();
        for r in rows {
            let (k, v) = r?;
            if let Ok(v) = serde_json::from_str(&v) {
                out.insert(k[m.len()..].to_string(), v);
            }
        }
        Ok(out)
    }

    /// Looks through one folder and takes in what is new. Gives how many wait because they are still growing.
    pub fn look_through(&self, w: &Watched) -> Result<usize> {
        let top = PathBuf::from(&w.path);
        self.may_watch(&top)?;
        let first = self.log.local(&format!("watching/{}", w.path))?.is_none();
        let mut seen = self.seen(&w.path)?;
        let now = walk(&top, w.versions);
        let m = mark(&w.path);
        let rel = |p: &Path| {
            p.strip_prefix(&top)
                .unwrap_or(p)
                .to_string_lossy()
                .replace('\\', "/")
        };
        let mut new: Vec<(PathBuf, String, (u64, u64))> = vec![];
        for (p, s) in &now {
            let r = rel(p);
            match seen.get(&r) {
                Some(o) if (o.size, o.ms) == *s => {}
                _ if first && !w.versions => {
                    // What was there when watching began is not news.
                    self.log.set_local(
                        &format!("{m}{r}"),
                        &serde_json::to_value(Seen {
                            size: s.0,
                            ms: s.1,
                            thing: String::new(),
                            root: String::new(),
                        })?,
                    )?;
                }
                _ => new.push((p.clone(), r, *s)),
            }
        }
        if first {
            self.log
                .set_local(&format!("watching/{}", w.path), &json!(self.log.now()))?;
        }
        if new.is_empty() {
            return Ok(0);
        }
        std::thread::sleep(STILL);
        let mut waits = 0;
        for (n, (p, r, s)) in new.into_iter().enumerate() {
            // Still being written, or already gone again: next time.
            if n >= AT_ONCE || stat(&p) != Some(s) || std::fs::File::open(&p).is_err() {
                waits += stat(&p).is_some() as usize;
                continue;
            }
            let name = p
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            let how = if s.0 > COPY_UP_TO { How::Stay } else { How::Copy };
            let got = match self.files.keep(&p, &crate::files::safe_name(&name), how) {
                Ok(g) => g,
                Err(CoreError::Changed) => {
                    waits += 1;
                    continue;
                }
                Err(e) => return Err(e),
            };
            let file = FileRef {
                role: "main".into(),
                name: name.clone(),
                mime: mime_of(&name).into(),
                root: got.root.clone(),
                size: got.size,
                ..Default::default()
            };
            let before = seen.get(&r).cloned();
            let renamed = seen
                .iter()
                .find(|(o, x)| x.root == got.root && !x.thing.is_empty() && !top.join(o).exists())
                .map(|(o, x)| (o.clone(), x.clone()));
            let live = |id: &str| -> bool {
                !id.is_empty()
                    && self
                        .log
                        .thing(id)
                        .ok()
                        .flatten()
                        .is_some_and(|t| !t.yes("removed"))
            };
            let thing = if let Some((o, x)) = renamed.filter(|(_, x)| live(&x.thing)) {
                self.put(&x.thing, vec![("files".into(), json!([file]))])?;
                self.log
                    .lock()
                    .execute("DELETE FROM local WHERE k=?1", [format!("{m}{o}")])?;
                seen.remove(&o);
                x.thing
            } else if let Some(x) = before.filter(|x| w.versions && live(&x.thing)) {
                // Changed: the thing stays the same one and keeps what it was before.
                self.put(
                    &x.thing,
                    vec![
                        ("files".into(), json!([file])),
                        ("changed".into(), json!(self.log.now())),
                    ],
                )?;
                x.thing
            } else {
                let mut more = Map::new();
                more.insert("files".into(), json!([file]));
                more.insert(
                    "folder".into(),
                    json!(top
                        .file_name()
                        .map(|n| n.to_string_lossy().to_string())
                        .unwrap_or_default()),
                );
                let d = Drop {
                    kind: kind_of_file(&name).into(),
                    to: w.to.clone(),
                    more,
                    files: Vec::<DropFile>::new(),
                    ..Default::default()
                };
                let me = self.clone();
                let id = crate::api::runtime()?.block_on(async move { me.drop(d).await })?;
                crate::keep::count(&self.files, &id)?;
                self.told(&id);
                id
            };
            let x = Seen {
                size: s.0,
                ms: s.1,
                thing,
                root: got.root,
            };
            self.log
                .set_local(&format!("{m}{r}"), &serde_json::to_value(&x)?)?;
            seen.insert(r, x);
        }
        Ok(waits)
    }

    /// For the page Rules: what is watched, and whether it is there.
    pub fn watch_state(&self) -> Result<Value> {
        let mut out = vec![];
        for w in self.watched() {
            let n = self
                .seen(&w.path)?
                .values()
                .filter(|s| !s.thing.is_empty())
                .count();
            let there = Path::new(&w.path).is_dir();
            let mut v = serde_json::to_value(&w)?;
            v["there"] = json!(there);
            v["sent"] = json!(n);
            out.push(v);
        }
        if phone(self.node.kind()) {
            let on = self
                .settings
                .get(&self.log, "albums")
                .as_array()
                .is_some_and(|a| !a.is_empty());
            let n = self.log.local("roll_sent")?.and_then(|v| v.as_u64()).unwrap_or(0);
            if on || n > 0 {
                out.push(json!({ "path": "Camera", "on": on, "to": null, "versions": false, "there": true, "sent": n }));
            }
        }
        // Those of the other devices, as they told.
        for d in self.log.others()? {
            let theirs = self.log.get(&format!("device:{d}"), "watches")?;
            for w in theirs.iter().filter_map(Value::as_array).flatten() {
                let mut w = w.clone();
                w["device"] = json!(d);
                out.push(w);
            }
        }
        Ok(json!({ "folders": out }))
    }

    /// Tells the other devices which folders are watched here. How many files came is told once an hour at most.
    pub(crate) fn tell_watched(&self) -> Result<()> {
        let all = self.watch_state()?;
        let mine: Vec<Value> = all["folders"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|w| w["device"].is_null())
            .cloned()
            .collect();
        let item = format!("device:{}", self.log.me);
        let was = self.log.get(&item, "watches")?.unwrap_or_else(|| json!([]));
        if was == json!(mine) {
            return Ok(());
        }
        let plain = |v: &Value| -> Vec<Value> {
            let mut v: Vec<Value> = v.as_array().cloned().unwrap_or_default();
            for w in &mut v {
                w["sent"] = Value::Null;
            }
            v
        };
        let now = self.log.now();
        let last = self
            .log
            .local("watches_at")?
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        if plain(&was) == plain(&json!(mine)) && now.saturating_sub(last) < 3_600_000 {
            return Ok(());
        }
        self.log.set(&item, "watches", json!(mine))?;
        self.log.set_local("watches_at", &json!(now))?;
        self.lists();
        Ok(())
    }

    /// Forgets what was seen in folders that are not watched any more.
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    fn forget_watched(&self, all: &[Watched]) -> Result<()> {
        let db = self.log.lock();
        let old: Vec<String> = {
            let mut q =
                db.prepare("SELECT substr(k,10) FROM local WHERE k>='watching/' AND k<'watching0'")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for o in old.iter().filter(|o| !all.iter().any(|w| w.path == **o)) {
            let m = mark(o);
            db.execute(
                "DELETE FROM local WHERE k=?1 OR (k>=?2 AND k<?3)",
                [
                    format!("watching/{o}"),
                    m.clone(),
                    format!("{}0", m.trim_end_matches('/')),
                ],
            )?;
        }
        Ok(())
    }

    /// Watches until yfme stops. The system says when something changes; every ten minutes it looks by itself, for
    /// disks that do not say it.
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    pub fn watching(self) {
        use notify::{RecursiveMode, Watcher};
        use std::sync::atomic::Ordering;
        let (tx, rx) = std::sync::mpsc::channel::<()>();
        let t2 = tx.clone();
        let mut w = notify::recommended_watcher(move |e: notify::Result<notify::Event>| {
            if e.is_ok_and(|e| !matches!(e.kind, notify::EventKind::Access(_))) {
                let _ = t2.send(());
            }
        })
        .ok();
        let mut on: Vec<Watched> = vec![];
        let mut wait = Duration::from_secs(1);
        let mut idle = 0;
        loop {
            // Several changes in a row are one.
            if rx.recv_timeout(wait).is_ok() {
                idle = 0;
                while rx.recv_timeout(Duration::from_millis(400)).is_ok() {}
            }
            if self.is_stopping() {
                return;
            }
            let all: Vec<Watched> = self.watched();
            let now: Vec<Watched> = all.iter().filter(|w| w.on).cloned().collect();
            if now != on {
                if let Some(w) = &mut w {
                    for o in on.iter().filter(|o| !now.iter().any(|n| n.path == o.path)) {
                        let _ = w.unwatch(Path::new(&o.path));
                    }
                    for n in now.iter().filter(|n| !on.contains(n)) {
                        let _ = w.watch(
                            Path::new(&n.path),
                            if n.versions {
                                RecursiveMode::Recursive
                            } else {
                                RecursiveMode::NonRecursive
                            },
                        );
                    }
                }
                let _ = self.forget_watched(&all);
                on = now;
                idle = 0;
            }
            // Quiet: look again in ten minutes. The setting itself is asked for every two seconds.
            idle += 1;
            if idle > 1 && idle % 300 != 0 {
                wait = Duration::from_secs(2);
                continue;
            }
            let mut waits = 0;
            for w in &on {
                match self.look_through(w) {
                    Ok(n) => waits += n,
                    Err(e) if e.code() == "not_found" => {}
                    Err(e) => log::warn!("watch: {}", e.code()),
                }
                if self.stopping.load(Ordering::Relaxed) {
                    return;
                }
            }
            if waits > 0 {
                idle = 0;
                let _ = tx.send(());
            }
            wait = Duration::from_secs(2);
        }
    }
}
