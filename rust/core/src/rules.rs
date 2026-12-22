//! "When this arrives, do that." One device runs a rule: the one it names, else the one where the thing
//! arrived. It runs once for a thing, and what a rule does never sets off a rule.
use crate::engine::{phone, Engine};
use crate::files::{free_name, safe_name};
use crate::log::Log;
use crate::thing::{ext_of, truthy, Drop, DropFile, Rule, Thing};
use crate::{hidden, image_tools, keep, CoreError, Result};
use serde_json::{json, Map, Value};
use std::path::{Path, PathBuf};

/// Names of screenshots in the languages phones and computers give them.
const SHOTS: &[&str] = &[
    "screenshot",
    "screen shot",
    "bildschirmfoto",
    "captura",
    "capture d",
    "schermata",
    "skärm",
    "simulator screen",
    "img_shot",
    "स्क्रीनशॉट",
];

fn s<'a>(m: &'a Map<String, Value>, k: &str) -> &'a str {
    m.get(k).and_then(Value::as_str).unwrap_or("")
}

/// All rules, those that are on first.
pub fn all(log: &Log) -> Result<Vec<(Rule, Map<String, Value>)>> {
    let mut out = vec![];
    for (id, f) in log.items("rule")? {
        if truthy(f.get("removed")) {
            continue;
        }
        let Some(r) = f.get("rule") else { continue };
        let ran: u64 = {
            let db = log.lock();
            let n = db
                .prepare_cached("SELECT COUNT(*) FROM marks WHERE mark=?1")?
                .query_row([format!("ran/{id}")], |r| r.get(0))?;
            n
        };
        let rule = Rule {
            id,
            when: r["when"].as_object().cloned().unwrap_or_default(),
            then: serde_json::from_value(r["then"].clone()).unwrap_or_default(),
            on: truthy(f.get("on")),
        };
        let mut more = Map::new();
        more.insert("ran".into(), json!(ran));
        more.insert("since".into(), f.get("since").cloned().unwrap_or(json!(0)));
        if let Some(p) = f.get("problem") {
            more.insert("problem".into(), p.clone());
        }
        out.push((rule, more));
    }
    Ok(out)
}

/// Whether a thing is what the rule waits for.
pub fn fits(r: &Rule, t: &Thing, by_rule: &[String]) -> bool {
    let files = t.files();
    let main = files.iter().find(|f| f.role == "main");
    !r.when.is_empty()
        && r.when.iter().all(|(k, v)| match k.as_str() {
            "kind" => match v {
                Value::Array(a) => a.iter().any(|x| x.as_str() == Some(t.kind.as_str())),
                v => v.as_str() == Some(t.kind.as_str()) || v.as_str() == Some("any"),
            },
            "ext" => main.is_some_and(|f| v.as_str() == Some(ext_of(&f.name).as_str())),
            "device" => v.as_str() == Some(t.by.as_str()),
            "name" => {
                let want = v.as_str().unwrap_or("").trim().to_lowercase();
                !want.is_empty()
                    && (t.name().to_lowercase().contains(&want)
                        || files.iter().any(|f| f.name.to_lowercase().contains(&want)))
            }
            "larger" => {
                files.iter().map(|f| f.all.unwrap_or(f.size)).sum::<u64>() > v.as_u64().unwrap_or(u64::MAX)
            }
            "collection" => v
                .as_str()
                .is_some_and(|c| t.collections().contains(c) && !by_rule.iter().any(|x| x == c)),
            "site" => {
                let host =
                    t.f.get("link")
                        .and_then(|l| l["host"].as_str())
                        .unwrap_or("")
                        .trim_start_matches("www.");
                let want = v
                    .as_str()
                    .unwrap_or("")
                    .trim()
                    .trim_start_matches("www.")
                    .to_lowercase();
                !want.is_empty() && (host == want || host.ends_with(&format!(".{want}")))
            }
            "fact" => {
                t.f.get("facts")
                    .and_then(Value::as_array)
                    .is_some_and(|a| a.iter().any(|x| x["f"] == *v))
            }
            "shot" => {
                t.kind == "photo"
                    && main.is_some_and(|f| SHOTS.iter().any(|x| f.name.to_lowercase().contains(x)))
            }
            // A newer yfme may know more. A rule it cannot read does nothing.
            _ => false,
        })
}

/// The device that runs it.
fn runner<'a>(r: &'a Rule, t: &'a Thing) -> &'a str {
    r.then
        .iter()
        .filter(|a| matches!(s(a, "do"), "folder" | "print"))
        .map(|a| s(a, "device"))
        .find(|d| !d.is_empty())
        .unwrap_or(&t.by)
}

fn needs_file(r: &Rule) -> bool {
    r.then
        .iter()
        .any(|a| matches!(s(a, "do"), "folder" | "print" | "smaller" | "plugin"))
}

/// Prints with what the system has for it.
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub fn print(path: &Path) -> Result<()> {
    #[cfg(windows)]
    let mut c = {
        let mut c = std::process::Command::new("rundll32.exe");
        if matches!(
            ext_of(&path.to_string_lossy()).as_str(),
            "jpg" | "jpeg" | "png" | "bmp" | "gif" | "tif" | "tiff"
        ) {
            c.arg("shimgvw.dll,ImageView_PrintTo").arg("/pt").arg(path);
        } else {
            c = std::process::Command::new("powershell.exe");
            // The path goes in as a variable, so nothing in a name is ever read as a command.
            c.args([
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                "Start-Process -FilePath $env:YFME_PRINT -Verb Print",
            ])
            .env("YFME_PRINT", path);
        }
        c
    };
    #[cfg(not(windows))]
    let mut c = {
        let mut c = std::process::Command::new("lp");
        c.arg("--").arg(path);
        c
    };
    let out = c
        .stdin(std::process::Stdio::null())
        .output()
        .map_err(|_| CoreError::NotSupported("printer"))?;
    if out.status.success() {
        Ok(())
    } else {
        Err(CoreError::NotSupported("printer"))
    }
}

#[cfg(any(target_os = "android", target_os = "ios"))]
pub fn print(_: &Path) -> Result<()> {
    Err(CoreError::NotSupported("printer"))
}

impl Engine {
    /// Looks at these things: does a rule wait for one of them?
    pub fn arrived(&self, ids: &[String]) -> Result<()> {
        let rules: Vec<(Rule, u64)> = all(&self.log)?
            .into_iter()
            .filter(|(r, _)| r.on)
            .map(|(r, m)| (r, m["since"].as_u64().unwrap_or(0)))
            .collect();
        if rules.is_empty() {
            return Ok(());
        }
        let me = self.log.me.clone();
        for id in ids {
            for (r, since) in &rules {
                // Read again each time: a rule before may have changed it.
                let Some(t) = self.log.thing(id)? else { break };
                if t.yes("removed")
                    || t.yes("sealed")
                    || t.kind.is_empty()
                    || t.kind == "clip"
                    || t.f.contains_key("rule")
                {
                    break;
                }
                let arrived = self.arrived_at(id)?;
                if arrived < *since || t.yes(&format!("ran/{}", r.id)) || runner(r, &t) != me {
                    continue;
                }
                let put: Vec<String> = rules
                    .iter()
                    .filter(|(o, _)| t.yes(&format!("ran/{}", o.id)))
                    .flat_map(|(o, _)| &o.then)
                    .filter(|a| s(a, "do") == "collection")
                    .map(|a| s(a, "id").to_string())
                    .collect();
                if !fits(r, &t, &put) {
                    continue;
                }
                if needs_file(r) && self.whole_files(&t)?.is_none() {
                    // It comes here first, then the rule runs.
                    keep::tap(&self.files, id, None, false)?;
                    self.mover.poke();
                    self.log.set_local(&format!("rule_wait/{id}"), &json!(true))?;
                    continue;
                }
                self.do_rule(r, &t)?;
            }
        }
        Ok(())
    }

    /// When a device wrote the first change of a thing: also right for things with an old date.
    fn arrived_at(&self, id: &str) -> Result<u64> {
        let db = self.log.lock();
        let hlc: u64 = db
            .prepare_cached("SELECT COALESCE(MIN(hlc),0) FROM ops WHERE item=?1")?
            .query_row([id], |r| r.get(0))?;
        Ok(hlc >> 16)
    }

    /// Rules that waited for a file.
    pub fn rules_waiting(&self) -> Result<()> {
        let ids: Vec<String> = {
            let db = self.log.lock();
            let mut q =
                db.prepare_cached("SELECT substr(k,11) FROM local WHERE k>='rule_wait/' AND k<'rule_wait0'")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for id in ids {
            let here = match self.log.thing(&id)? {
                Some(t) => self.whole_files(&t)?.is_some(),
                None => true,
            };
            if here {
                self.log
                    .lock()
                    .execute("DELETE FROM local WHERE k=?1", [format!("rule_wait/{id}")])?;
                self.arrived(&[id])?;
            }
        }
        Ok(())
    }

    /// The paths of the main files, when all are here.
    fn whole_files(&self, t: &Thing) -> Result<Option<Vec<(PathBuf, String, bool)>>> {
        let mut out = vec![];
        for f in t.files().into_iter().filter(|f| f.role == "main") {
            match self.files.known(&f.root)?.filter(|k| k.whole) {
                Some(k)
                    if !f.tree
                        || crate::folder::read(&self.files, &f.root)?
                            .files
                            .iter()
                            .all(|e| self.files.whole(&e.root).unwrap_or(false)) =>
                {
                    out.push((k.path, if f.tree { f.root } else { f.name }, f.tree))
                }
                _ => return Ok(None),
            }
        }
        Ok(Some(out))
    }

    fn do_rule(&self, r: &Rule, t: &Thing) -> Result<()> {
        // Written down first: two starts at the same moment, or a crash in the middle, never do it twice.
        self.log.set(&t.id, &format!("ran/{}", r.id), json!(true))?;
        let mut problem = Value::Null;
        for a in &r.then {
            if let Err(e) = self.act(r, a, t) {
                log::warn!("rules: {}: {}", s(a, "do"), e.code());
                problem = json!({ "code": e.code(), "do": s(a, "do"), "at": self.log.now() });
            }
        }
        let item = format!("rule:{}", r.id);
        if self.log.get(&item, "problem")?.unwrap_or_default() != problem {
            self.log.set(&item, "problem", problem)?;
        }
        self.told(&t.id);
        self.emit(json!({ "e": "lists" }));
        Ok(())
    }

    fn act(&self, r: &Rule, a: &Map<String, Value>, t: &Thing) -> Result<()> {
        let log = &self.log;
        match s(a, "do") {
            "folder" => {
                let to = PathBuf::from(s(a, "path"));
                if !to.is_dir() {
                    return Err(CoreError::Missing);
                }
                for (path, name, tree) in self.whole_files(t)?.ok_or(CoreError::Missing)? {
                    if tree {
                        let list = crate::folder::read(&self.files, &name)?;
                        crate::folder::unpack(&self.files, &list, &free_name(&to, &safe_name(&t.name())))?;
                    } else {
                        // Under another name until it is whole, so no other program reads half of it.
                        let part = to.join(format!(".{}.yfme", &t.id[..8]));
                        let done = std::fs::copy(&path, &part)
                            .and_then(|_| std::fs::rename(&part, free_name(&to, &safe_name(&name))));
                        if done.is_err() {
                            let _ = std::fs::remove_file(&part);
                        }
                        done?;
                    }
                }
            }
            "collection" => {
                let c = s(a, "id");
                let f = log.fields(&format!("coll:{c}"))?;
                if c.is_empty() || !f.contains_key("name") || truthy(f.get("removed")) {
                    return Err(CoreError::Missing);
                }
                log.set(&t.id, &format!("in/{c}"), json!(true))?;
            }
            "tag" => {
                let tag: String = s(a, "tag")
                    .trim()
                    .trim_start_matches('#')
                    .chars()
                    .take(40)
                    .collect();
                if !tag.is_empty() {
                    log.set(&t.id, &format!("tag/{tag}"), json!(true))?;
                }
            }
            "pin" => {
                log.set(&t.id, "pinned", json!(true))?;
            }
            "remove" => {
                let ms = a.get("ms").and_then(Value::as_u64).unwrap_or(7 * crate::log::DAY);
                log.set(&t.id, "until", json!(log.now() + ms))?;
            }
            "remind" => {
                let ms = a.get("ms").and_then(Value::as_u64).unwrap_or(crate::log::DAY);
                log.set(
                    &t.id,
                    "remind",
                    json!({ "at": log.now() + ms, "text": s(a, "text") }),
                )?;
            }
            "smaller" => {
                let most = a.get("most").and_then(Value::as_u64).unwrap_or(1600) as u32;
                for (path, name, tree) in self.whole_files(t)?.ok_or(CoreError::Missing)? {
                    if tree {
                        continue;
                    }
                    let i = image_tools::load(&path)?;
                    let i = if i.width().max(i.height()) > most {
                        i.resize(most, most, image::imageops::FilterType::Lanczos3)
                    } else {
                        i
                    };
                    let b = image_tools::encode(&i, image_tools::Type::Jpeg, 82)?;
                    let tmp = self.files.scratch();
                    std::fs::write(&tmp, b)?;
                    let stem = Path::new(&name)
                        .file_stem()
                        .map(|n| n.to_string_lossy().to_string())
                        .unwrap_or_default();
                    let mut more = Map::new();
                    more.insert("rule".into(), json!(r.id));
                    more.insert("of".into(), json!(t.id));
                    let d = Drop {
                        kind: "photo".into(),
                        to: Some(s(a, "device").to_string()).filter(|d| !d.is_empty()),
                        files: vec![DropFile {
                            path: Some(tmp.to_string_lossy().into()),
                            name: Some(format!("{stem}.jpg")),
                            take: true,
                            ..Default::default()
                        }],
                        more,
                        ..Default::default()
                    };
                    let me = self.clone();
                    crate::api::runtime()?.spawn(async move { me.drop(d).await });
                }
            }
            "print" => {
                for (path, name, tree) in self.whole_files(t)?.ok_or(CoreError::Missing)? {
                    if !tree {
                        self.print_copy(&path, &name)?;
                    }
                }
            }
            "plugin" => {
                self.plugins.step(self, s(a, "plugin"), s(a, "step"), t)?;
            }
            _ => return Err(CoreError::NotSupported("rule")),
        }
        Ok(())
    }

    /// Programs that print go by the name of a file, which kept files may not have.
    pub fn print_copy(&self, path: &Path, name: &str) -> Result<()> {
        if phone(self.node.kind()) {
            return Err(CoreError::NotSupported("printer"));
        }
        let dir = self.files.scratch();
        std::fs::create_dir_all(&dir)?;
        let to = dir.join(safe_name(name));
        std::fs::copy(path, &to)?;
        let out = print(&to);
        // The printer's own queue may still read it.
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_secs(120));
            let _ = std::fs::remove_dir_all(dir);
        });
        out
    }

    /// Prints a thing here because a person said so.
    pub fn print_thing(&self, id: &str) -> Result<()> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let mut any = false;
        for f in t.files().iter().filter(|f| f.role == "main" && !f.tree) {
            let k = self.files.known(&f.root)?.filter(|k| k.whole);
            if k.is_none() {
                keep::tap(&self.files, id, None, false)?;
                self.mover.poke();
                return Err(CoreError::Missing);
            }
            let path = if f.sealed {
                hidden::open_for_now(&self.files, &self.seal, &f.root)?
            } else {
                k.map(|k| k.path).unwrap_or_default()
            };
            self.print_copy(&path, &f.name)?;
            any = true;
        }
        if !any {
            let text = [t.text("title"), t.text("text"), &crate::versions::note_text(&t.f)]
                .iter()
                .filter(|x| !x.is_empty())
                .map(|x| x.to_string())
                .collect::<Vec<_>>();
            if text.is_empty() {
                return Err(CoreError::NotSupported("print"));
            }
            let tmp = self.files.scratch();
            std::fs::write(&tmp, text.join("\n\n"))?;
            let done = self.print_copy(&tmp, "yfme.txt");
            let _ = std::fs::remove_file(tmp);
            done?;
        }
        Ok(())
    }

    /// What the rule would do to the last 50 things.
    pub fn try_rule(&self, r: &Rule) -> Result<Value> {
        let q = crate::thing::Query::default();
        let mut out = vec![];
        let all = self.things(&q, None, 50)?.things;
        let of = all.len();
        for t in all {
            // The list has only the start of long words, so read it whole.
            let Some(t) = self.log.thing(&t.id)? else { continue };
            if !t.f.contains_key("rule") && fits(r, &t, &[]) {
                out.push(json!({ "thing": t.id, "name": t.name(), "kind": t.kind, "at": t.at }));
            }
        }
        Ok(json!({ "things": out, "of": of }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn thing(v: Value) -> Thing {
        serde_json::from_value(v).unwrap()
    }
    fn rule(when: Value) -> Rule {
        Rule {
            id: "r".into(),
            when: when.as_object().unwrap().clone(),
            ..Default::default()
        }
    }

    #[test]
    fn each_when() {
        let pdf = thing(
            json!({ "id": "1", "kind": "file", "by": "phone", "f": { "in/tax": true, "files": [{ "role": "main", "name": "Invoice 12.PDF", "size": 5000 }],
            "facts": [{ "f": "total", "v": "12.00" }] } }),
        );
        let reel = thing(
            json!({ "id": "2", "kind": "reel", "by": "phone", "f": { "link": { "host": "www.instagram.com" } } }),
        );
        let shot = thing(
            json!({ "id": "3", "kind": "photo", "by": "pc", "f": { "files": [{ "role": "main", "name": "Screenshot_20260312.png", "size": 9 }] } }),
        );
        for (when, hits) in [
            (json!({ "kind": "file" }), [1, 0, 0]),
            (json!({ "kind": ["reel", "photo"] }), [0, 1, 1]),
            (json!({ "ext": "pdf", "device": "phone" }), [1, 0, 0]),
            (json!({ "ext": "pdf", "device": "pc" }), [0, 0, 0]),
            (json!({ "name": "invoice" }), [1, 0, 0]),
            (json!({ "larger": 4999 }), [1, 0, 0]),
            (json!({ "larger": 5000 }), [0, 0, 0]),
            (json!({ "collection": "tax" }), [1, 0, 0]),
            (json!({ "site": "instagram.com" }), [0, 1, 0]),
            (json!({ "site": "gram.com" }), [0, 0, 0]),
            (json!({ "fact": "total" }), [1, 0, 0]),
            (json!({ "shot": true }), [0, 0, 1]),
            (json!({ "name": "" }), [0, 0, 0]),
            (json!({ "moon": "full" }), [0, 0, 0]),
            (json!({}), [0, 0, 0]),
        ] {
            let got = [&pdf, &reel, &shot].map(|t| fits(&rule(when.clone()), t, &[]) as i32);
            assert_eq!(got, hits, "{when}");
        }
        // Put there by a rule: that never sets off another one.
        assert!(!fits(
            &rule(json!({ "collection": "tax" })),
            &pdf,
            &["tax".into()]
        ));
    }

    #[test]
    fn the_named_device_runs_it() {
        let t = thing(json!({ "id": "1", "kind": "file", "by": "phone" }));
        let mut r = rule(json!({ "kind": "file" }));
        assert_eq!(runner(&r, &t), "phone");
        r.then = serde_json::from_value(
            json!([{ "do": "tag", "tag": "x" }, { "do": "folder", "device": "pc", "path": "/x" }]),
        )
        .unwrap();
        assert_eq!(runner(&r, &t), "pc");
        r.then = serde_json::from_value(json!([{ "do": "smaller", "device": "ipad" }])).unwrap();
        assert_eq!(runner(&r, &t), "phone");
    }
}
