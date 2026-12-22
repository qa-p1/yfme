//! Everything as normal files: folders by month, notes as text, and one page that opens in any browser and
//! searches without a connection. yfme is not needed to read it.
use crate::engine::Engine;
use crate::files::{free_name, safe_name};
use crate::log::DAY;
use crate::thing::{Query, Thing};
use crate::time::civil;
use crate::{folder, hidden, CoreError, Result};
use serde_json::{json, Map, Value};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::time::Instant;

fn month(local: i64) -> String {
    let (y, m, _) = civil(local.div_euclid(DAY as i64));
    format!("{y:04}-{m:02}")
}

/// A note as Markdown, from its lines.
fn as_text(t: &Thing) -> String {
    let mut out = String::new();
    if !t.text("title").is_empty() {
        out.push_str(&format!("# {}\n\n", t.text("title")));
    }
    if t.kind == "list" {
        for (k, l) in crate::remind::ticks(t.text("text")) {
            out.push_str(&format!("- [{}] {l}\n", if t.yes(&k) { "x" } else { " " }));
        }
    } else {
        let note = crate::versions::note_text(&t.f);
        let text = t.text("text");
        out.push_str(if note.is_empty() { text } else { &note });
        out.push('\n');
    }
    if !t.text("note").is_empty() {
        out.push_str(&format!("\n> {}\n", t.text("note")));
    }
    out
}

impl Engine {
    /// Writes all of it to a new folder in `to`. Hidden things only when the person asked for them, unlocked.
    pub fn take_out(&self, to: &Path, with_hidden: bool) -> Result<Value> {
        if !to.is_dir() {
            return Err(CoreError::Missing);
        }
        if with_hidden && !self.seal.is_open() {
            return Err(CoreError::Locked);
        }
        let z = self.habits.read().unwrap_or_else(|e| e.into_inner()).1.clone();
        let (y, m, d) = civil(z.local(self.log.now()).div_euclid(DAY as i64));
        let top = free_name(to, &format!("yfme {y:04}-{m:02}-{d:02}"));
        std::fs::create_dir_all(&top)?;
        let (mut all, mut away, mut n) = (vec![], 0u64, 0u64);
        let of = self.log.counts()?.things;
        let mut told = Instant::now();
        let names: Map<String, Value> = self
            .log
            .collections()?
            .into_iter()
            .filter_map(|c| Some((c["id"].as_str()?.to_string(), c["name"].clone())))
            .collect();
        self.backup.stop.store(false, Ordering::SeqCst);
        for secret in [false, true] {
            if secret && !with_hidden {
                continue;
            }
            let q = Query {
                sort: "old".into(),
                hidden: secret,
                ..Default::default()
            };
            let mut before: Option<String> = None;
            loop {
                let page = self.log.things(&q, before.as_deref(), 200)?;
                for t in page.things {
                    let t = if secret {
                        hidden::look(&self.files, &self.seal, &t.id)?.ok_or(CoreError::Locked)?
                    } else {
                        t
                    };
                    let dir = month(z.local(t.at));
                    let v = self.write_out(&top, &dir, &t, &names, &mut away)?;
                    all.push(v);
                    n += 1;
                    if told.elapsed().as_millis() > 300 {
                        told = Instant::now();
                        self.event(json!({ "t": "taking_out", "done": n, "of": of }));
                    }
                    if self.backup.stop.load(Ordering::Relaxed) {
                        return Err(CoreError::Refused("stopped"));
                    }
                }
                before = page.before;
                if before.is_none() {
                    break;
                }
            }
        }
        let data = json!({ "yfme": 1, "things": all });
        std::fs::write(top.join("things.json"), serde_json::to_vec_pretty(&data)?)?;
        // A page opened from a disk may not read a file beside it, but it may run one.
        let safe = data["things"]
            .to_string()
            .replace('<', "\\u003c")
            .replace('\u{2028}', "\\u2028")
            .replace('\u{2029}', "\\u2029");
        std::fs::write(top.join("things.js"), format!("const things = {safe};\n"))?;
        std::fs::write(
            top.join("index.html"),
            include_str!("../../../assets/web/take_out.html"),
        )?;
        self.event(json!({ "t": "taking_out", "done": n, "of": n }));
        Ok(json!({ "folder": top, "things": n, "away": away }))
    }

    fn write_out(
        &self,
        top: &Path,
        dir: &str,
        t: &Thing,
        names: &Map<String, Value>,
        away: &mut u64,
    ) -> Result<Value> {
        let at = top.join(dir);
        std::fs::create_dir_all(&at)?;
        let mut files: Vec<Value> = vec![];
        let rel = |p: &Path| {
            p.strip_prefix(top)
                .unwrap_or(p)
                .to_string_lossy()
                .replace('\\', "/")
        };
        for f in t
            .files()
            .into_iter()
            .filter(|f| matches!(f.role.as_str(), "main" | "sound"))
        {
            if f.tree {
                let tree = if f.sealed {
                    hidden::tree(&self.files, &self.seal, &f.root)
                } else {
                    folder::read(&self.files, &f.root)
                };
                let to = free_name(&at, &safe_name(&t.name()));
                match tree {
                    Ok(tree) if !f.sealed && folder::unpack(&self.files, &tree, &to).is_ok() => {
                        files.push(json!({ "path": rel(&to), "folder": true }))
                    }
                    _ => *away += 1,
                }
                continue;
            }
            let from: Option<(PathBuf, bool)> = match self.files.known(&f.root)?.filter(|k| k.whole) {
                Some(_) if f.sealed => Some((hidden::open_for_now(&self.files, &self.seal, &f.root)?, true)),
                Some(k) => Some((k.path, false)),
                None => None,
            };
            let Some((from, tmp)) = from else {
                *away += 1;
                continue;
            };
            let to = free_name(&at, &safe_name(&f.name));
            let done = std::fs::copy(&from, &to);
            if tmp {
                let _ = std::fs::remove_file(&from);
            }
            done?;
            if let Ok(x) = std::fs::File::options().write(true).open(&to) {
                let _ = x.set_modified(std::time::UNIX_EPOCH + std::time::Duration::from_millis(t.at));
            }
            files.push(json!({ "path": rel(&to), "name": f.name, "size": f.size }));
        }
        if matches!(t.kind.as_str(), "note" | "list") {
            let name = t.name();
            let to = free_name(
                &at,
                &safe_name(&format!("{}.md", if name.is_empty() { "Note" } else { &name })),
            );
            std::fs::write(&to, as_text(t))?;
            files.push(json!({ "path": rel(&to), "note": true }));
        }
        let mut f = Map::new();
        for (k, v) in &t.f {
            // What only devices need stays out: where copies are, jobs, old versions.
            let mine = matches!(
                k.as_str(),
                "text"
                    | "title"
                    | "note"
                    | "link"
                    | "said"
                    | "read"
                    | "facts"
                    | "place"
                    | "contact"
                    | "pinned"
                    | "starred"
                    | "remind"
                    | "page"
            ) || k.starts_with("tag/")
                || k.starts_with("tick/")
                || k.starts_with("p/")
                || k.starts_with("say/");
            if mine {
                f.insert(k.clone(), v.clone());
            }
        }
        let colls: Vec<&Value> = t.collections().iter().filter_map(|c| names.get(c)).collect();
        Ok(
            json!({ "id": t.id, "kind": t.kind, "at": t.at, "name": t.name(), "files": files, "collections": colls, "f": f }),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn notes_as_text() {
        let t: Thing = serde_json::from_value(json!({ "id": "1", "kind": "list", "f": { "title": "Shopping", "text": "Basil\nFirewood", "note": "for Friday" } })).unwrap();
        let mut t = t;
        let (k, _) = crate::remind::ticks("Basil\nFirewood").swap_remove(1);
        t.f.insert(k, json!(true));
        assert_eq!(
            as_text(&t),
            "# Shopping\n\n- [ ] Basil\n- [x] Firewood\n\n> for Friday\n"
        );
        assert_eq!(month(1_773_300_000_000), "2026-03");
    }
}
