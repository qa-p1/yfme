//! Bringing in what is elsewhere: chats exported from WhatsApp and Telegram, bookmarks, any folder, and what yfme
//! itself took out. Dates are kept, the same thing brought in twice is there once, and one tap undoes all of it.
use crate::engine::Engine;
use crate::files::{free_name, safe_name, How, COPY_UP_TO};
use crate::log::{new_id, DAY};
use crate::thing::{
    first_link, host_of, is_reel, kind_of_file, looks_like_code, mime_of, only_link, FileRef,
};
use crate::time::{days_from_civil, Zone};
use crate::{folder, hex, CoreError, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::time::Instant;

/// One thing on its way in.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Item {
    /// What makes it the same one the next time.
    pub key: String,
    pub at: u64,
    pub kind: String,
    pub text: String,
    pub title: String,
    pub url: String,
    pub files: Vec<PathBuf>,
    pub tags: Vec<String>,
    pub more: Map<String, Value>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Found {
    pub from: String,
    pub items: Vec<Item>,
    /// Pictures and files the export left out.
    pub left_out: u64,
}

fn words_of(text: &str) -> (String, String) {
    // Kind and address of plain words, as a drop would see them.
    let url = only_link(text).or_else(|| first_link(text)).unwrap_or_default();
    let kind = if !url.is_empty() {
        if is_reel(&url) {
            "reel"
        } else {
            "link"
        }
    } else if looks_like_code(text) {
        "code"
    } else {
        "text"
    };
    (kind.into(), url)
}

// ---- WhatsApp ----

struct Stamp {
    a: i64,
    b: i64,
    c: i64,
    h: i64,
    m: i64,
    s: i64,
}

fn digits(s: &str, at: &mut usize, most: usize) -> Option<i64> {
    let b = s.as_bytes();
    let from = *at;
    while *at < b.len() && *at - from < most && b[*at].is_ascii_digit() {
        *at += 1;
    }
    s.get(from..*at)?.parse().ok()
}

/// `12/03/2026, 21:45 - Sam: hello` and `[12.03.26, 21:45:10] Sam: hello`, and the ways other languages write it.
fn stamp(line: &str) -> Option<(Stamp, &str)> {
    let l = line.trim_start_matches(['\u{200e}', '\u{200f}', '\u{202a}', '\u{feff}', '[']);
    let boxed = line
        .trim_start_matches(['\u{200e}', '\u{200f}', '\u{feff}'])
        .starts_with('[');
    let mut i = 0;
    let a = digits(l, &mut i, 4)?;
    let sep = l[i..].chars().next().filter(|c| matches!(c, '/' | '.' | '-'))?;
    i += 1;
    while l[i..].starts_with(' ') {
        i += 1;
    }
    let b = digits(l, &mut i, 2)?;
    if !l[i..].starts_with(sep) {
        return None;
    }
    i += 1;
    while l[i..].starts_with(' ') {
        i += 1;
    }
    let c = digits(l, &mut i, 4)?;
    // Between day and time stand a comma, a space, or a word like "at" or "um".
    let mut n = 0;
    while !l[i..].chars().next()?.is_ascii_digit() {
        i += l[i..].chars().next()?.len_utf8();
        n += 1;
        if n > 8 {
            return None;
        }
    }
    let mut h = digits(l, &mut i, 2)?;
    if !l[i..].starts_with([':', '.']) {
        return None;
    }
    i += 1;
    let m = digits(l, &mut i, 2)?;
    let mut s = 0;
    if l[i..].starts_with([':', '.']) && l.as_bytes().get(i + 1).is_some_and(u8::is_ascii_digit) {
        i += 1;
        s = digits(l, &mut i, 2)?;
    }
    let rest = &l[i..];
    let low: String = rest
        .chars()
        .take(10)
        .filter(|c| !c.is_whitespace() && *c != '.' && *c != '\u{202f}')
        .collect::<String>()
        .to_lowercase();
    let half = ["am", "pm"].iter().find(|x| low.starts_with(**x));
    if let Some(x) = half {
        h = h % 12 + if *x == "pm" { 12 } else { 0 };
    }
    let end = if boxed {
        rest.find(']').map(|x| x + 1)
    } else {
        rest.find(" - ").map(|x| x + 3)
    }?;
    if end > 14 {
        return None;
    }
    Some((Stamp { a, b, c, h, m, s }, rest[end..].trim_start()))
}

/// Media that was not exported: "<Media omitted>", "Bild weggelassen", "imagen omitida" and so on.
fn omitted(t: &str) -> bool {
    // WhatsApp marks its own words; what a person wrote about something omitted stays.
    let own = t.trim_start().starts_with(['\u{200e}', '<']);
    let t = t
        .trim()
        .trim_matches(['\u{200e}', '<', '>', '\u{200f}'])
        .to_lowercase();
    t.chars().count() < 45
        && [
            "omitted",
            "weggelassen",
            "ausgeschlossen",
            "omitid",
            "omesso",
            "omessa",
            "omessi",
            "omis",
            "omise",
            "omitted media",
            "oculto",
            "ocult",
            "weggelaten",
            "छोड़",
            "शामिल नहीं",
        ]
        .iter()
        .any(|x| t.ends_with(x) || (own && t.contains(x)))
}

/// The name of a file that came along: `IMG-1.jpg (file attached)` or `<attached: 0001-PHOTO.jpg>`.
fn attached(t: &str) -> Option<(String, String)> {
    let t = t.trim_start_matches('\u{200e}');
    if let Some(r) = t.strip_prefix('<') {
        let (inner, after) = r.split_once('>')?;
        let name = inner.split_once(':')?.1.trim();
        return name
            .contains('.')
            .then(|| (name.to_string(), after.trim().to_string()));
    }
    let (first, rest) = t.split_once('\n').unwrap_or((t, ""));
    let (name, note) = first.rsplit_once(" (")?;
    (note.ends_with(')')
        && name
            .rsplit_once('.')
            .is_some_and(|(_, e)| (2..=5).contains(&e.len()))
        && !name.contains('/'))
    .then(|| (name.trim().to_string(), rest.trim().to_string()))
}

pub fn whatsapp(text: &str, dir: &Path, z: &Zone, month_first: bool) -> Found {
    // Which number is the month is told by the whole file, not by one line.
    let mut lines: Vec<(Stamp, String)> = vec![];
    for l in text.lines() {
        match stamp(l) {
            Some((s, rest)) => lines.push((s, rest.to_string())),
            None => {
                if let Some(x) = lines.last_mut() {
                    x.1.push('\n');
                    x.1.push_str(l);
                }
            }
        }
    }
    let year_first = lines.iter().any(|(s, _)| s.a > 31);
    let month_first = match (
        lines.iter().any(|(s, _)| s.a > 12),
        lines.iter().any(|(s, _)| s.b > 12),
    ) {
        (true, false) => false,
        (false, true) => true,
        _ => {
            // Every day below 13: messages come in order, so the right reading goes forward in time.
            let back = |m: bool| {
                lines
                    .windows(2)
                    .filter(|w| day(&w[0].0, m, false) > day(&w[1].0, m, false))
                    .count()
            };
            match back(true).cmp(&back(false)) {
                std::cmp::Ordering::Less => true,
                std::cmp::Ordering::Greater => false,
                std::cmp::Ordering::Equal => month_first,
            }
        }
    };
    let mut out = Found {
        from: "whatsapp".into(),
        ..Default::default()
    };
    let mut twins: BTreeMap<String, u32> = BTreeMap::new();
    for (s, body) in lines {
        // "Messages are end-to-end encrypted" and the like have no sender.
        let Some((who, said)) = body
            .split_once(": ")
            .or_else(|| body.split_once(":\n"))
            .filter(|(w, _)| w.chars().count() < 60 && !w.contains('\n'))
        else {
            continue;
        };
        if omitted(said) {
            out.left_out += 1;
            continue;
        }
        let said = said.trim_matches(['\u{200e}', ' ', '\n']).to_string();
        let at = z.utc(day(&s, month_first, year_first) * DAY as i64 + ((s.h * 60 + s.m) * 60 + s.s) * 1000);
        let base = format!("wa|{at}|{who}|{said}");
        let n = twins.entry(base.clone()).or_insert(0);
        *n += 1;
        let mut it = Item {
            key: format!("{base}|{n}"),
            at: at + *n as u64 - 1,
            ..Default::default()
        };
        if let Some((name, rest)) = attached(&said) {
            let p = dir.join(safe_name(&name));
            if p.is_file() {
                it.kind = kind_of_file(&name).into();
                if name.to_lowercase().contains("ptt") || name.to_lowercase().contains("-audio-") {
                    it.kind = "voice".into();
                }
                it.files.push(p);
                it.text = rest;
                out.items.push(it);
            } else {
                out.left_out += 1;
            }
            continue;
        }
        if said.trim().is_empty() || said == "null" {
            continue;
        }
        (it.kind, it.url) = words_of(&said);
        it.text = said;
        out.items.push(it);
    }
    out
}

fn day(s: &Stamp, month_first: bool, year_first: bool) -> i64 {
    let (y, m, d) = if year_first {
        (s.a, s.b, s.c)
    } else if month_first {
        (s.c, s.a, s.b)
    } else {
        (s.c, s.b, s.a)
    };
    days_from_civil(if y < 100 { 2000 + y } else { y }, m.clamp(1, 12), d.clamp(1, 31))
}

// ---- Telegram ----

pub fn telegram(v: &Value, dir: &Path) -> Found {
    let mut out = Found {
        from: "telegram".into(),
        ..Default::default()
    };
    // One chat, or all of them, of which only the saved messages are a chat with oneself.
    let one = v["messages"].as_array();
    let chats: Vec<&Value> = match (one, v["chats"]["list"].as_array()) {
        (Some(_), _) => vec![v],
        (_, Some(l)) => l.iter().filter(|c| c["type"] == "saved_messages").collect(),
        _ => vec![],
    };
    for c in chats {
        for m in c["messages"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|m| m["type"] == "message")
        {
            let at = m["date_unixtime"]
                .as_str()
                .and_then(|s| s.parse::<u64>().ok())
                .or_else(|| m["date_unixtime"].as_u64())
                .unwrap_or(0)
                * 1000;
            let text = match &m["text"] {
                Value::Array(a) => a
                    .iter()
                    .map(|p| p.as_str().or_else(|| p["text"].as_str()).unwrap_or(""))
                    .collect::<String>(),
                v => v.as_str().unwrap_or("").to_string(),
            };
            let mut it = Item {
                key: format!("tg|{}|{}|{at}", c["id"], m["id"]),
                at,
                text: text.trim().to_string(),
                ..Default::default()
            };
            let file = m["photo"].as_str().or_else(|| m["file"].as_str());
            if let Some(f) = file {
                let p = dir.join(f);
                if !folder::good_path(f) || !p.is_file() {
                    out.left_out += 1;
                    if it.text.is_empty() {
                        continue;
                    }
                } else {
                    it.kind = match m["media_type"].as_str() {
                        Some("voice_message") => "voice",
                        Some("video_message" | "video_file" | "animation") => "video",
                        Some("audio_file") => "sound",
                        _ => kind_of_file(f),
                    }
                    .into();
                    it.title = m["file_name"]
                        .as_str()
                        .or_else(|| m["title"].as_str())
                        .unwrap_or("")
                        .to_string();
                    it.files.push(p);
                }
            }
            if let (Some(lat), Some(lon)) = (
                m["location_information"]["latitude"].as_f64(),
                m["location_information"]["longitude"].as_f64(),
            ) {
                it.kind = "place".into();
                it.more.insert("place".into(), json!({ "lat": lat, "lon": lon, "metres": 100, "name": m["place_name"].as_str().unwrap_or("") }));
            }
            if it.kind.is_empty() {
                if it.text.is_empty() {
                    continue;
                }
                (it.kind, it.url) = words_of(&it.text);
            }
            out.items.push(it);
        }
    }
    out
}

// ---- bookmarks ----

fn plain(s: &str) -> String {
    let mut out = s.to_string();
    for (a, b) in [
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&#x27;", "'"),
        ("&nbsp;", " "),
        ("&amp;", "&"),
    ] {
        out = out.replace(a, b);
    }
    out.trim().to_string()
}

pub fn bookmarks(html: &str) -> Found {
    let mut out = Found {
        from: "bookmarks".into(),
        ..Default::default()
    };
    let mut tags: Vec<String> = vec![];
    let mut coming: Option<String> = None;
    let mut rest = html;
    while let Some(i) = rest.find('<') {
        rest = &rest[i + 1..];
        let Some(end) = rest.find('>') else { break };
        let tag = &rest[..end];
        let low = tag.to_lowercase();
        let after = &rest[end + 1..];
        let inner = |close: &str| {
            after
                .to_lowercase()
                .find(close)
                .filter(|n| after.is_char_boundary(*n))
                .map(|n| plain(&after[..n]))
                .unwrap_or_default()
        };
        if low.starts_with("h3") {
            coming = Some(inner("</h3>"));
        } else if low.starts_with("dl") {
            tags.push(coming.take().unwrap_or_default());
        } else if low.starts_with("/dl") {
            tags.pop();
        } else if low.starts_with("a ") {
            let get = |k: &str| {
                let from = low.find(&format!("{k}=\""))? + k.len() + 2;
                let v = tag.get(from..)?;
                Some(plain(&v[..v.find('"')?]))
            };
            if let Some(url) = get("href").filter(|u| u.starts_with("http")) {
                let at = get("add_date").and_then(|d| d.parse::<u64>().ok()).unwrap_or(0);
                // Seconds, and from some browsers milliseconds or more.
                let at = match at {
                    0..100_000_000_000 => at * 1000,
                    100_000_000_000..100_000_000_000_000 => at,
                    _ => at / 1000,
                };
                out.items.push(Item {
                    key: format!("bm|{url}"),
                    at,
                    kind: if is_reel(&url) { "reel" } else { "link" }.into(),
                    title: inner("</a>").chars().take(300).collect(),
                    url,
                    tags: tags
                        .iter()
                        .filter(|t| !t.is_empty())
                        .map(|t| t.chars().take(40).collect())
                        .collect(),
                    ..Default::default()
                });
            }
        }
        rest = after;
    }
    out
}

// ---- a folder ----

pub fn left_alone(name: &str) -> bool {
    let n = name.to_lowercase();
    n.starts_with('.')
        || n.starts_with("~$")
        || matches!(n.as_str(), "thumbs.db" | "desktop.ini" | "ehthumbs.db" | "icon\r")
        || [
            ".part",
            ".crdownload",
            ".download",
            ".tmp",
            ".partial",
            ".aria2",
            ".!ut",
            ".opdownload",
        ]
        .iter()
        .any(|e| n.ends_with(e))
}

fn any_folder(top: &Path) -> Result<Found> {
    let mut out = Found {
        from: "folder".into(),
        ..Default::default()
    };
    let mut dirs = vec![top.to_path_buf()];
    while let Some(d) = dirs.pop() {
        for e in std::fs::read_dir(&d)?.flatten() {
            let (p, name) = (e.path(), e.file_name().to_string_lossy().to_string());
            let Ok(t) = e.file_type() else { continue };
            if left_alone(&name) {
                continue;
            }
            if t.is_dir() {
                dirs.push(p);
            } else if t.is_file() {
                let m = e.metadata()?;
                let at = m
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                    .map(|d| d.as_millis() as u64)
                    .unwrap_or(0);
                let rel = p
                    .strip_prefix(top)
                    .unwrap_or(&p)
                    .to_string_lossy()
                    .replace('\\', "/");
                out.items.push(Item {
                    key: format!("dir|{rel}|{}|{at}", m.len()),
                    at,
                    kind: kind_of_file(&name).into(),
                    files: vec![p],
                    ..Default::default()
                });
            }
        }
    }
    Ok(out)
}

/// The fields that "Take everything out" writes. The file may come from anybody, so nothing else is taken from it.
pub(crate) fn taken_out(k: &str) -> bool {
    matches!(
        k,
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
    ) || ["tag/", "tick/", "p/", "say/"].iter().any(|p| k.starts_with(p)) && k.len() <= 200
}

/// What yfme took out: the same things with the same ids.
fn own(v: &Value, dir: &Path) -> Found {
    let mut out = Found {
        from: "yfme".into(),
        ..Default::default()
    };
    for t in v["things"].as_array().into_iter().flatten() {
        let mut it = Item {
            key: format!("id|{}", t["id"].as_str().unwrap_or("")),
            at: t["at"].as_u64().unwrap_or(0),
            kind: crate::thing::known_kind(t["kind"].as_str().unwrap_or("text")).into(),
            more: t["f"]
                .as_object()
                .into_iter()
                .flatten()
                .filter(|(k, _)| taken_out(k))
                .map(|(k, v)| (k.clone(), v.clone()))
                .collect(),
            ..Default::default()
        };
        for f in t["files"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|f| f["note"] != json!(true))
        {
            let Some(p) = f["path"].as_str().filter(|p| folder::good_path(p)) else {
                continue;
            };
            let p = dir.join(p);
            if p.exists() {
                it.files.push(p);
            } else {
                out.left_out += 1;
            }
        }
        for c in t["collections"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            if let Some(a) = it.more.entry("_coll").or_insert(json!([])).as_array_mut() {
                a.push(json!(c));
            }
        }
        out.items.push(it);
    }
    out
}

/// Finds out what lies there.
pub fn look(path: &Path, z: &Zone, month_first: bool) -> Result<Found> {
    let read = |p: &Path| -> Result<String> { Ok(String::from_utf8_lossy(&std::fs::read(p)?).into_owned()) };
    if path.is_dir() {
        if let Ok(s) = read(&path.join("things.json")) {
            let v: Value = serde_json::from_str(&s)?;
            if v["yfme"] == json!(1) {
                return Ok(own(&v, path));
            }
        }
        if let Ok(s) = read(&path.join("result.json")) {
            return Ok(telegram(&serde_json::from_str(&s)?, path));
        }
        // An unpacked WhatsApp export has one text file whose lines carry times.
        for e in std::fs::read_dir(path)?.flatten() {
            if e.path().extension().is_some_and(|x| x == "txt")
                && e.metadata().is_ok_and(|m| m.len() < 300_000_000)
            {
                let s = read(&e.path())?;
                if is_whatsapp(&s) {
                    return Ok(whatsapp(&s, path, z, month_first));
                }
            }
        }
        return any_folder(path);
    }
    let s = read(path)?;
    let dir = path.parent().unwrap_or(Path::new("."));
    if s.trim_start()
        .to_lowercase()
        .starts_with("<!doctype netscape-bookmark")
        || s.contains("ADD_DATE=")
    {
        return Ok(bookmarks(&s));
    }
    if s.trim_start().starts_with('{') {
        let v: Value = serde_json::from_str(&s).map_err(|_| CoreError::NotSupported("format"))?;
        return if v["yfme"] == json!(1) {
            Ok(own(&v, dir))
        } else {
            Ok(telegram(&v, dir))
        };
    }
    if is_whatsapp(&s) {
        return Ok(whatsapp(&s, dir, z, month_first));
    }
    Err(CoreError::NotSupported("format"))
}

fn is_whatsapp(s: &str) -> bool {
    let lines: Vec<&str> = s.lines().take(30).collect();
    lines.iter().filter(|l| stamp(l).is_some()).count() * 3 >= lines.len().max(1)
}

/// Unpacks a zip into a folder of its own. Names that try to leave it are skipped.
fn unzip(from: &Path, to: &Path) -> Result<()> {
    let bad = |_| CoreError::NotSupported("format");
    let mut z = zip::ZipArchive::new(std::io::BufReader::new(std::fs::File::open(from)?)).map_err(bad)?;
    let room = crate::files::free_space(to.parent().unwrap_or(to)).unwrap_or(u64::MAX);
    let mut all = 0u64;
    std::fs::create_dir_all(to)?;
    for i in 0..z.len() {
        let mut f = z.by_index(i).map_err(bad)?;
        let name = f.name().map_err(bad)?.replace('\\', "/");
        if f.is_dir() || !folder::good_path(&name) {
            continue;
        }
        let mut p = to.join(name.split('/').map(safe_name).collect::<PathBuf>());
        if let Some(d) = p.parent() {
            std::fs::create_dir_all(d)?;
            // Two names can become one here, as `a:b` and `a?b`, or on a disk that knows no capitals.
            if let Some(n) = p.file_name() {
                p = free_name(d, &n.to_string_lossy());
            }
        }
        // Counted while it is written: what a zip says about itself may be a lie.
        let left = room.saturating_sub(all).saturating_sub(100_000_000);
        let mut out = std::fs::File::create(&p)?;
        let n = std::io::copy(&mut (&mut f).take(left), &mut out)?;
        all += n;
        if n == left {
            return Err(std::io::Error::from(std::io::ErrorKind::StorageFull).into());
        }
        if let Some(t) = f.last_modified() {
            let ms = days_from_civil(t.year() as i64, t.month() as i64, t.day() as i64) * 86400
                + t.hour() as i64 * 3600
                + t.minute() as i64 * 60;
            let _ =
                out.set_modified(std::time::UNIX_EPOCH + std::time::Duration::from_secs(ms.max(0) as u64));
        }
    }
    Ok(())
}

impl Engine {
    /// Brings in what lies at `path`. Gives how many came, how many were there already, and what was left out.
    pub fn bring(&self, path: &Path) -> Result<Value> {
        self.with_export(path, |f, zip| self.bring_all(f, zip))
    }

    /// What an export holds, before it is brought in.
    pub(crate) fn bring_look(&self, path: &Path) -> Result<Value> {
        self.with_export(path, |f, _| {
            Ok(json!({ "from": f.from, "things": f.items.len(), "left_out": f.left_out }))
        })
    }

    fn with_export(&self, path: &Path, what: impl FnOnce(Found, bool) -> Result<Value>) -> Result<Value> {
        let (h, z) = self.habits.read().unwrap_or_else(|e| e.into_inner()).clone();
        let tmp = self.files.scratch();
        let zip = path.is_file() && path.extension().is_some_and(|e| e.eq_ignore_ascii_case("zip"));
        let out = (|| {
            let at = if zip {
                unzip(path, &tmp)?;
                // Some zips hold one folder with all of it.
                let inside: Vec<_> = std::fs::read_dir(&tmp)?.flatten().collect();
                match &inside[..] {
                    [one] if one.path().is_dir() => one.path(),
                    _ => tmp.clone(),
                }
            } else {
                path.to_path_buf()
            };
            what(look(&at, &z, h.month_first)?, zip)
        })();
        if zip {
            let _ = std::fs::remove_dir_all(&tmp);
        }
        out
    }

    fn bring_all(&self, f: Found, take: bool) -> Result<Value> {
        let batch = new_id()[..12].to_string();
        let of = f.items.len() as u64;
        let (mut came, mut there, mut bad) = (0u64, 0u64, 0u64);
        let now = self.log.now();
        let mut told = Instant::now();
        let mut set: Vec<(String, String, Value)> = vec![];
        let mut ids: Vec<String> = vec![];
        let mut colls: BTreeMap<String, String> = self
            .log
            .collections()?
            .into_iter()
            .filter_map(|c| Some((c["name"].as_str()?.to_string(), c["id"].as_str()?.to_string())))
            .collect();
        self.backup.stop.store(false, Ordering::SeqCst);
        for (n, it) in f.items.into_iter().enumerate() {
            let id = match it.key.strip_prefix("id|").filter(|i| crate::log::is_thing(i)) {
                Some(i) => i.to_string(),
                None => hex(&blake3::hash(it.key.as_bytes()).as_bytes()[..16]),
            };
            match self.log.thing(&id)? {
                Some(t) if !t.yes("removed") => {
                    there += 1;
                    continue;
                }
                Some(t) if !t.kind.is_empty() => {
                    // Undone before, and now wanted after all.
                    self.log.bring_back(std::slice::from_ref(&id))?;
                    set.push((id.clone(), "batch".into(), json!(batch)));
                    came += 1;
                    ids.push(id);
                    continue;
                }
                _ => {}
            }
            let mut add = |k: &str, v: Value| set.push((id.clone(), k.to_string(), v));
            let mut files: Vec<FileRef> = vec![];
            let mut failed = false;
            for p in &it.files {
                let name = p
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_default();
                if p.is_dir() {
                    // What was unpacked for this goes when it is done, so nothing may stay there.
                    let how = take.then_some(How::Take);
                    match folder::pack_as(&self.files, p, &name, None, how, |_, _| {}) {
                        Ok((t, g)) => files.push(FileRef {
                            role: "main".into(),
                            name,
                            root: g.root,
                            size: g.size,
                            tree: true,
                            count: Some(t.files.len() as u64),
                            all: Some(t.size()),
                            ..Default::default()
                        }),
                        Err(_) => failed = true,
                    }
                    continue;
                }
                let how = match p.metadata().map(|m| m.len()) {
                    _ if take => How::Take,
                    Ok(n) if n > COPY_UP_TO => How::Stay,
                    _ => How::Copy,
                };
                match self.files.keep(p, &safe_name(&name), how) {
                    Ok(g) => files.push(FileRef {
                        role: "main".into(),
                        mime: mime_of(&name).into(),
                        name,
                        root: g.root,
                        size: g.size,
                        ..Default::default()
                    }),
                    Err(e) if e.code() == "disk_full" => return Err(e),
                    Err(_) => failed = true,
                }
            }
            if failed {
                bad += 1;
            }
            if failed && files.is_empty() {
                continue;
            }
            let mut it = it;
            for text in [
                Some(&mut it.text),
                it.more.get_mut("text").and_then(|t| match t {
                    Value::String(s) => Some(s),
                    _ => None,
                }),
            ]
            .into_iter()
            .flatten()
            {
                if text.len() >= crate::log::VALUE_MAX - 100 {
                    // Longer words are a file, as when they are dropped.
                    let words = std::mem::take(text);
                    let first: String = words.lines().next().unwrap_or("").chars().take(60).collect();
                    let name = safe_name(&format!("{}.txt", first.trim()));
                    let g = self.files.keep_bytes(words.trim_end().as_bytes(), &name)?;
                    files.push(FileRef {
                        role: "main".into(),
                        mime: mime_of(&name).into(),
                        name,
                        root: g.root,
                        size: g.size,
                        ..Default::default()
                    });
                    it.kind = "file".into();
                }
            }
            it.more.retain(|k, v| {
                v.as_str() != Some("") && (k == "_coll" || v.to_string().len() <= crate::log::VALUE_MAX)
            });
            add("kind", json!(it.kind));
            // A date that is missing or lies ahead becomes now.
            add("at", json!(if it.at == 0 || it.at > now { now } else { it.at }));
            add("batch", json!(batch));
            if !files.is_empty() {
                add("files", serde_json::to_value(&files)?);
            }
            if !it.text.is_empty()
                && it.text.len() < crate::log::VALUE_MAX - 100
                && only_link(&it.text).is_none()
            {
                add("text", json!(it.text));
            }
            if !it.title.is_empty() {
                add("title", json!(it.title));
            }
            if !it.url.is_empty() {
                add("link", json!({ "url": it.url, "host": host_of(&it.url) }));
            }
            for t in it.tags.iter().filter(|t| t.len() < 190) {
                add(&format!("tag/{t}"), json!(true));
            }
            for (k, v) in &it.more {
                if k == "_coll" {
                    for c in v.as_array().into_iter().flatten().filter_map(Value::as_str) {
                        let cid = match colls.get(c) {
                            Some(i) => i.clone(),
                            None => {
                                let i = new_id()[..12].to_string();
                                self.log.set(&format!("coll:{i}"), "name", json!(c))?;
                                colls.insert(c.into(), i.clone());
                                i
                            }
                        };
                        add(&format!("in/{cid}"), json!(true));
                    }
                } else {
                    add(k, v.clone());
                }
            }
            came += 1;
            ids.push(id);
            if set.len() > 1500 {
                self.log.set_all(&std::mem::take(&mut set))?;
            }
            if told.elapsed().as_millis() > 300 {
                told = Instant::now();
                self.event(json!({ "t": "bringing", "done": n + 1, "of": of }));
            }
            if self.backup.stop.load(Ordering::Relaxed) {
                break;
            }
        }
        self.log.set_all(&set)?;
        for id in &ids {
            crate::keep::count(&self.files, id)?;
        }
        self.many(if ids.len() > 200 { vec!["all".into()] } else { ids });
        self.lists();
        self.event(json!({ "t": "bringing", "done": of, "of": of }));
        Ok(
            json!({ "from": f.from, "batch": batch, "came": came, "there": there, "left_out": f.left_out + bad }),
        )
    }

    /// Takes a whole import back. It waits under Removed like everything else.
    pub fn bring_undo(&self, batch: &str) -> Result<u64> {
        let ids: Vec<String> = {
            let db = self.log.lock();
            let mut q = db.prepare("SELECT item FROM fields WHERE field='batch' AND value=?1")?;
            let rows = q.query_map([json!(batch).to_string()], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        self.log.remove(&ids)?;
        let n = ids.len() as u64;
        self.many(if ids.len() > 200 { vec!["all".into()] } else { ids });
        Ok(n)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn z() -> Zone {
        Zone::fixed(60)
    }

    #[test]
    fn whatsapp_in_three_languages_and_both_orders() {
        let d = tempfile::tempdir().unwrap();
        for n in ["IMG-20260312-WA0001.jpg", "00000003-PHOTO-2026.jpg", "PTT-1.opus"] {
            std::fs::write(d.path().join(n), "x").unwrap();
        }
        let german = "12.03.26, 21:45 - Nachrichten und Anrufe sind Ende-zu-Ende-verschlüsselt. Tippe, um mehr zu erfahren.\n\
            12.03.26, 21:45 - Sam: Brot kaufen\nund Basilikum\n12.03.26, 21:46 - Sam: IMG-20260312-WA0001.jpg (Datei angehängt)\nDer Ofen\n\
            13.03.26, 08:00 - Sam: <Medien ausgeschlossen>\n13.03.26, 08:01 - Sam: https://www.instagram.com/reel/abc/\n13.03.26, 08:01 - Sam: ok\n13.03.26, 08:01 - Sam: ok";
        let f = whatsapp(german, d.path(), &z(), true);
        assert_eq!((f.items.len(), f.left_out), (5, 1));
        assert_eq!(f.items[0].text, "Brot kaufen\nund Basilikum");
        assert_eq!(
            f.items[0].at,
            z().utc(days_from_civil(2026, 3, 12) * DAY as i64 + (21 * 60 + 45) * 60_000)
        );
        assert_eq!(
            (
                f.items[1].kind.as_str(),
                f.items[1].files.len(),
                f.items[1].text.as_str()
            ),
            ("photo", 1, "Der Ofen")
        );
        assert_eq!(f.items[2].kind, "reel");
        assert_ne!(f.items[3].key, f.items[4].key);
        // American, twelve hours, a thin space before PM. Only the 13th tells which is the month.
        let us = "3/12/26, 9:45\u{202f}PM - Sam: one\n3/13/26, 12:05\u{202f}AM - Sam: two\n3/13/26, 8:00 AM - Sam: gone.pdf (file attached)";
        let f = whatsapp(us, d.path(), &z(), false);
        assert_eq!(
            f.items[0].at,
            z().utc(days_from_civil(2026, 3, 12) * DAY as i64 + (21 * 60 + 45) * 60_000)
        );
        assert_eq!((f.items[1].at - f.items[0].at, f.left_out), (140 * 60_000, 1));
        // An iPhone, in Spanish.
        let ios = "\u{feff}[12/3/26, 21:45:10] Sam: \u{200e}Los mensajes y las llamadas están cifrados\n\u{200e}[13/3/26, 8:00:00] Sam: \u{200e}<adjunto: 00000003-PHOTO-2026.jpg>\n[14/3/26, 8:00:00] Sam: \u{200e}imagen omitida";
        let f = whatsapp(ios, d.path(), &z(), false);
        assert_eq!(
            (f.items.len(), f.items[1].kind.as_str(), f.left_out),
            (2, "photo", 1)
        );
        assert!(
            is_whatsapp(german)
                && is_whatsapp(us)
                && is_whatsapp(ios)
                && !is_whatsapp("dear diary\n12.03. was nice")
        );
        // Days that all could be months: they go forward in time.
        let f = whatsapp(
            "1/2/26, 09:00 - S: a\n1/3/26, 09:00 - S: b\n1/4/26, 09:00 - S: c\n2/1/26, 09:00 - S: d",
            d.path(),
            &z(),
            false,
        );
        assert!(f.items.windows(2).all(|w| w[0].at < w[1].at));
    }

    #[test]
    fn telegram_and_bookmarks() {
        let d = tempfile::tempdir().unwrap();
        std::fs::create_dir(d.path().join("photos")).unwrap();
        std::fs::write(d.path().join("photos/p.jpg"), "x").unwrap();
        let v = json!({ "name": "Saved Messages", "type": "saved_messages", "id": 7, "messages": [
            { "id": 1, "type": "service", "date_unixtime": "1773300000", "text": "" },
            { "id": 2, "type": "message", "date_unixtime": "1773300000", "text": ["see ", { "type": "link", "text": "https://example.org/x" }] },
            { "id": 3, "type": "message", "date_unixtime": "1773300060", "text": "stove", "photo": "photos/p.jpg" },
            { "id": 4, "type": "message", "date_unixtime": "1773300061", "text": "", "file": "(File not included. Change data exporting settings to download.)" },
            { "id": 5, "type": "message", "date_unixtime": "1773300062", "text": "", "file": "../../etc/passwd" },
            { "id": 6, "type": "message", "date_unixtime": "1773300063", "text": "", "location_information": { "latitude": 47.1, "longitude": 11.2 } }
        ] });
        let f = telegram(&v, d.path());
        let kinds: Vec<&str> = f.items.iter().map(|i| i.kind.as_str()).collect();
        assert_eq!((kinds, f.left_out), (vec!["link", "photo", "place"], 2));
        assert_eq!(
            (f.items[0].url.as_str(), f.items[0].at),
            ("https://example.org/x", 1_773_300_000_000)
        );
        let html = "<!DOCTYPE NETSCAPE-Bookmark-file-1><TITLE>Bookmarks</TITLE><DL><p><DT><H3 ADD_DATE=\"1\">Cooking &amp; co</H3><DL><p>\
            <DT><A HREF=\"https://example.org/a?x=1&amp;y=2\" ADD_DATE=\"1773300000\" ICON=\"data:x\">Pasta &lt;3</A><DT><A HREF=\"javascript:alert(1)\">no</A></DL><p><DT><A HREF=\"https://example.org/b\">B</A></DL>";
        let f = bookmarks(html);
        assert_eq!(f.items.len(), 2);
        assert_eq!(
            (
                f.items[0].url.as_str(),
                f.items[0].title.as_str(),
                f.items[0].tags.clone()
            ),
            (
                "https://example.org/a?x=1&y=2",
                "Pasta <3",
                vec!["Cooking & co".to_string()]
            )
        );
        assert!(f.items[1].tags.is_empty());
    }

    #[test]
    fn what_is_left_alone() {
        for n in [
            "a.part",
            "Movie.crdownload",
            "~$plan.docx",
            ".DS_Store",
            "Thumbs.db",
            "x.TMP",
        ] {
            assert!(left_alone(n), "{n}");
        }
        assert!(!left_alone("part.pdf") && !left_alone("tmp"));
    }
}
