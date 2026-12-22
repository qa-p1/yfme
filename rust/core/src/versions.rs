//! What was removed, and what things were before they changed.
use crate::log::{fields, Log, DAY, KEEP_REMOVED};
use crate::{CoreError, Result};
use rusqlite::params;
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// What was read, seen and heard in a thing's file. With another file it is worth nothing and is done again.
pub(crate) const OF_THE_FILE: &[&str] = &[
    "job/words",
    "job/speech",
    "job/picture",
    "boxes",
    "read",
    "said",
    "vec/picture",
];

/// Changes to a note this close together, made on one device, are one version.
const SITTING: u64 = 5 * 60 * 1000;

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Version {
    /// Handed back to `restore`.
    pub id: String,
    pub at: u64,
    pub by: String,
    pub text: String,
    pub files: Value,
}

fn is_body(f: &str) -> bool {
    f == "text" || f == "title" || f.starts_with("p/")
}

/// The plain text of a note, from its paragraphs in their order.
pub fn note_text(f: &BTreeMap<String, Value>) -> String {
    let mut parts: Vec<(&str, &str, &Value)> = f
        .iter()
        .filter(|(k, v)| k.starts_with("p/") && v.is_object())
        .map(|(k, v)| (v["o"].as_str().unwrap_or(""), k.as_str(), v))
        .collect();
    if parts.is_empty() {
        return f.get("text").and_then(Value::as_str).unwrap_or("").to_string();
    }
    parts.sort_by_key(|(o, k, _)| (*o, *k));
    let mut out = String::new();
    for (_, _, v) in parts {
        let s = v["s"].as_str().unwrap_or("");
        let line = match v["t"].as_str().unwrap_or("p") {
            "h" => format!("# {s}"),
            "check" => format!("- [{}] {s}", if v["done"] == json!(true) { "x" } else { " " }),
            "bullet" => format!("- {s}"),
            "num" => format!("1. {s}"),
            "quote" => format!("> {s}"),
            "code" => format!("```\n{s}\n```"),
            "img" | "file" | "draw" => format!("[{}]", v["file"]["name"].as_str().unwrap_or("file")),
            "table" => v["rows"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|r| {
                    let cells: Vec<&str> = r
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(Value::as_str)
                        .collect();
                    format!("| {} |", cells.join(" | "))
                })
                .collect::<Vec<_>>()
                .join("\n"),
            _ => s.to_string(),
        };
        if !out.is_empty() {
            out.push('\n');
        }
        out.push_str(&line);
    }
    out
}

impl Log {
    /// What a thing was before, newest first. The present is not in it.
    pub fn versions(&self, id: &str) -> Result<Vec<Version>> {
        let db = self.lock();
        let mut out: Vec<Version> = vec![];
        // Files keep a version each time they are replaced.
        for (k, v) in fields(&db, id)?.iter().filter(|(k, _)| k.starts_with("ver/")) {
            let hlc: u64 = k[4..].parse().unwrap_or(0);
            out.push(Version {
                id: k[4..].to_string(),
                at: hlc >> 16,
                by: v["by"].as_str().unwrap_or("").into(),
                text: v["text"].as_str().unwrap_or("").into(),
                files: v["files"].clone(),
            });
        }
        // Notes are told again from their changes.
        let mut q =
            db.prepare_cached("SELECT hlc, dev, field, value FROM ops WHERE item=?1 ORDER BY hlc, dev")?;
        let mut rows = q.query([id])?;
        let mut state: BTreeMap<String, Value> = BTreeMap::new();
        let mut last: Option<(u64, String)> = None;
        let mut seen: Vec<(u64, String, String)> = vec![];
        while let Some(r) = rows.next()? {
            let (hlc, dev, field, value): (u64, String, String, String) =
                (r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?);
            if !is_body(&field) {
                continue;
            }
            if let Some((h, d)) = &last {
                if (hlc >> 16).saturating_sub(h >> 16) > SITTING || *d != dev {
                    seen.push((*h, d.clone(), note_text(&state)));
                }
            }
            state.insert(field, serde_json::from_str(&value)?);
            last = Some((hlc, dev));
        }
        let now = note_text(&state);
        seen.dedup_by(|b, a| a.2 == b.2);
        out.extend(
            seen.into_iter()
                .filter(|(_, _, t)| !t.trim().is_empty() && *t != now)
                .map(|(h, by, text)| Version {
                    id: h.to_string(),
                    at: h >> 16,
                    by,
                    text,
                    files: Value::Null,
                }),
        );
        out.sort_by_key(|v| std::cmp::Reverse(v.at));
        Ok(out)
    }

    /// All things that have older versions, the one that changed last first: how many, and when the last was made.
    pub fn versioned(&self) -> Result<Vec<Value>> {
        let ids: Vec<String> = {
            let db = self.lock();
            // Of the notes only those whose words were written on more than one occasion.
            let mut q = db.prepare_cached(
                "SELECT m.item FROM marks m JOIN things t ON t.id=m.item WHERE m.mark='versions' AND t.removed=0 AND t.hidden=0
                 UNION
                 SELECT t.id FROM things t WHERE t.kind IN ('note','text','list') AND t.removed=0 AND t.hidden=0 AND t.opens<=?1 AND (
                   SELECT COUNT(DISTINCT o.dev)>1 OR (MAX(o.hlc)>>16)-(MIN(o.hlc)>>16)>?2 FROM ops o
                     WHERE o.item=t.id AND (o.field IN ('text','title') OR (o.field>='p/' AND o.field<'p0')))",
            )?;
            let rows = q.query_map(params![self.now(), SITTING], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let mut out = vec![];
        for id in ids {
            let v = self.versions(&id)?;
            if let Some(last) = v.first() {
                out.push(json!({ "thing": id, "count": v.len(), "last": last.at }));
            }
        }
        out.sort_by_key(|v| std::cmp::Reverse(v["last"].as_u64()));
        Ok(out)
    }

    /// Makes an older version the present one. What is there now becomes a version itself.
    pub fn restore(&self, id: &str, version: &str) -> Result<()> {
        let hlc: u64 = version.parse().map_err(|_| CoreError::Missing)?;
        let now = self.fields(id)?;
        let mut set: Vec<(String, String, Value)> = vec![];
        if let Some(v) = now.get(&format!("ver/{version}")) {
            let key = format!("ver/{}", (self.now() << 16) | 1);
            set.push((
                id.into(),
                key,
                json!({ "by": self.me, "files": now.get("files"), "text": now.get("text") }),
            ));
            for f in ["files", "text"] {
                if !v[f].is_null() {
                    set.push((id.into(), f.into(), v[f].clone()));
                }
            }
            if !v["files"].is_null() {
                set.extend(
                    OF_THE_FILE
                        .iter()
                        .map(|f| (id.to_string(), f.to_string(), Value::Null)),
                );
            }
        } else {
            let then: BTreeMap<String, Value> = {
                let db = self.lock();
                let mut q = db.prepare_cached(
                    "SELECT field, value FROM ops WHERE item=?1 AND hlc<=?2 ORDER BY hlc, dev",
                )?;
                let mut rows = q.query(params![id, hlc])?;
                let mut m = BTreeMap::new();
                while let Some(r) = rows.next()? {
                    let f: String = r.get(0)?;
                    if is_body(&f) {
                        m.insert(f, serde_json::from_str(&r.get::<_, String>(1)?)?);
                    }
                }
                m
            };
            if then.is_empty() {
                return Err(CoreError::Missing);
            }
            for f in now.keys().filter(|f| is_body(f) && !then.contains_key(*f)) {
                set.push((id.into(), f.clone(), Value::Null));
            }
            for (f, v) in then {
                if now.get(&f) != Some(&v) {
                    set.push((id.into(), f, v));
                }
            }
        }
        self.set_all(&set)?;
        Ok(())
    }

    /// Brings things back. Everything about them is written again, so it also returns on a device that had
    /// let go of it for good in the meantime.
    pub fn bring_back(&self, ids: &[String]) -> Result<()> {
        let mut set = vec![];
        for id in ids {
            let f = self.fields(id)?;
            if !f.contains_key("kind") && !f.contains_key("sealed") {
                return Err(CoreError::Missing); // gone for good
            }
            set.push((id.clone(), "removed".to_string(), Value::Null));
            for (k, v) in f {
                if k != "removed" && !k.starts_with("on/") {
                    set.push((id.clone(), k, v));
                }
            }
        }
        self.set_all(&set).map(|_| ())
    }

    pub fn remove(&self, ids: &[String]) -> Result<()> {
        let now = self.now();
        let set: Vec<_> = ids
            .iter()
            .map(|i| (i.clone(), "removed".to_string(), json!(now)))
            .collect();
        self.set_all(&set).map(|_| ())
    }

    /// Lets go now of all that was removed, on every device.
    pub fn empty_removed(&self) -> Result<Vec<String>> {
        let ids: Vec<String> = {
            let db = self.lock();
            let mut q = db.prepare_cached("SELECT id FROM things WHERE removed>0")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let set: Vec<_> = ids
            .iter()
            .map(|i| (i.clone(), "removed".to_string(), json!(1)))
            .collect();
        self.set_all(&set)?;
        self.blank(self.now())
    }

    pub fn days_left(&self, removed: u64) -> u64 {
        (removed + KEEP_REMOVED).saturating_sub(self.now()).div_ceil(DAY)
    }
}

/// Two texts line by line: `=` in both, `-` only in the first, `+` only in the second.
pub fn compare(a: &str, b: &str) -> Vec<(char, String)> {
    let (x, y): (Vec<&str>, Vec<&str>) = (a.lines().take(2000).collect(), b.lines().take(2000).collect());
    let mut t = vec![vec![0u16; y.len() + 1]; x.len() + 1];
    for i in (0..x.len()).rev() {
        for j in (0..y.len()).rev() {
            t[i][j] = if x[i] == y[j] {
                t[i + 1][j + 1] + 1
            } else {
                t[i + 1][j].max(t[i][j + 1])
            };
        }
    }
    let (mut i, mut j, mut out) = (0, 0, vec![]);
    while i < x.len() || j < y.len() {
        if i < x.len() && j < y.len() && x[i] == y[j] {
            out.push(('=', x[i].to_string()));
            (i, j) = (i + 1, j + 1);
        } else if j >= y.len() || (i < x.len() && t[i + 1][j] >= t[i][j + 1]) {
            out.push(('-', x[i].to_string()));
            i += 1;
        } else {
            out.push(('+', y[j].to_string()));
            j += 1;
        }
    }
    out
}
