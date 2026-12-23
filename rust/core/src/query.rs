//! Lists of things, and finding them by their words. A plain sentence becomes filters first:
//! "pdf from last week", "things I never opened".
use crate::log::{thing_row, Log, DAY};
use crate::thing::{Found, Hit, Page, Query};
use crate::Result;
use rusqlite::types::Value as Sql;
use rusqlite::{params_from_iter, Connection};
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

/// The most `find` gives at a time.
pub const FIND_MAX: usize = 200;

struct Where {
    sql: Vec<String>,
    args: Vec<Sql>,
}

impl Where {
    fn add(&mut self, sql: &str, arg: impl Into<Sql>) {
        self.args.push(arg.into());
        self.sql.push(sql.replace('?', &format!("?{}", self.args.len())));
    }
}

fn filter(q: &Query, me: &str) -> Where {
    let mut w = Where {
        sql: vec![],
        args: vec![],
    };
    w.sql.push(if q.hidden {
        "t.hidden>0".into()
    } else {
        "t.hidden=0".into()
    });
    w.sql.push(if q.removed {
        // 1: emptied on some device, gone here within a minute.
        "t.removed>0 AND t.removed>1 AND t.kind<>''".into()
    } else {
        "t.removed=0".into()
    });
    w.add("(t.to_ IS NULL OR t.to_=? OR t.by=?)", me.to_string()); // the same argument twice
    if !q.kinds.is_empty() {
        let mut marks = vec![];
        for k in &q.kinds {
            w.args.push(k.clone().into());
            marks.push(format!("?{}", w.args.len()));
        }
        w.sql.push(format!("t.kind IN ({})", marks.join(",")));
    } else if !q.clips && !q.removed {
        w.sql.push("t.kind<>'clip'".into());
    }
    if let Some(c) = &q.collection {
        w.add(
            "EXISTS(SELECT 1 FROM marks m WHERE m.item=t.id AND m.mark=?)",
            format!("in/{c}"),
        );
    }
    if let Some(c) = &q.tag {
        w.add(
            "EXISTS(SELECT 1 FROM marks m WHERE m.item=t.id AND m.mark=?)",
            format!("tag/{c}"),
        );
    }
    if let Some(c) = &q.fact {
        w.add(
            "EXISTS(SELECT 1 FROM marks m WHERE m.item=t.id AND m.mark=?)",
            format!("fact/{c}"),
        );
    }
    if q.words {
        w.sql.push("EXISTS(SELECT 1 FROM fields f WHERE f.item=t.id AND f.field IN ('read','said') AND f.value NOT IN ('null','\"\"','[]'))".into());
    }
    if let Some(d) = &q.from {
        w.add("t.by=?", d.clone());
    }
    if let Some(s) = q.since {
        w.add("t.at>=?", s as i64);
    }
    if let Some(s) = q.until {
        w.add("t.at<?", s as i64);
    }
    if let Some(p) = q.pinned {
        w.add("t.pinned=?", p as i64);
    }
    if let Some(o) = q.opened {
        w.sql.push(if o {
            "t.opened>0".into()
        } else {
            "t.opened=0".into()
        });
    }
    if let Some(h) = &q.host {
        w.add("t.host=?", h.clone());
    }
    if let Some(e) = &q.ext {
        w.add("t.ext=?", e.clone());
    }
    w
}

#[derive(Clone, Debug, Default, Serialize, PartialEq)]
pub struct Counts {
    pub things: u64,
    pub kinds: BTreeMap<String, u64>,
    pub collections: u64,
    pub reminders: u64,
    pub removed: u64,
    pub hidden: u64,
    pub versions: u64,
}

impl Log {
    /// One page of things. Hand `before` of the last page back to get the next one: every thing comes
    /// once, also when new ones arrive in between.
    pub fn things(&self, q: &Query, before: Option<&str>, limit: usize) -> Result<Page> {
        let mut w = filter(q, &self.me);
        let limit = limit.clamp(1, 500);
        let (key, down) = match q.sort.as_str() {
            "old" => ("t.at", false),
            "size" => ("t.size", true),
            "name" => ("t.name COLLATE NOCASE", false),
            _ if q.removed => ("t.removed", true),
            _ => ("t.at", true),
        };
        if let Some((k, id)) = before.and_then(|b| b.rsplit_once('|')) {
            let arg: Sql = if q.sort == "name" {
                k.to_string().into()
            } else {
                k.parse::<i64>().unwrap_or(0).into()
            };
            w.args.push(arg);
            let a = w.args.len();
            w.args.push(id.to_string().into());
            let (b, op) = (w.args.len(), if down { '<' } else { '>' });
            // The first half lets the index do the work.
            w.sql
                .push(format!("{key}{op}=?{a} AND ({key}{op}?{a} OR t.id{op}?{b})"));
        }
        let dir = if down { "DESC" } else { "ASC" };
        w.args.push((limit as i64 + 1).into());
        let sql = format!(
            "SELECT t.id, {} FROM things t WHERE {} ORDER BY {key} {dir}, t.id {dir} LIMIT ?{}",
            key.split(' ').next().unwrap_or(key),
            w.sql.join(" AND "),
            w.args.len()
        );
        let db = self.lock();
        let mut rows: Vec<(String, String)> = {
            let mut q = db.prepare_cached(&sql)?;
            let it = q.query_map(params_from_iter(w.args), |r| {
                let k = match r.get::<_, Sql>(1)? {
                    Sql::Integer(i) => i.to_string(),
                    Sql::Text(s) => s,
                    _ => String::new(),
                };
                Ok((r.get(0)?, k))
            })?;
            it.collect::<rusqlite::Result<_>>()?
        };
        let more = rows.len() > limit;
        rows.truncate(limit);
        let before = if more {
            rows.last().map(|(id, k)| format!("{k}|{id}"))
        } else {
            None
        };
        let mut things = Vec::with_capacity(rows.len());
        for (id, _) in rows {
            things.extend(thing_row(&db, &id)?);
        }
        Ok(Page { things, before })
    }

    /// Whether one thing would be in this list.
    pub fn fits(&self, id: &str, q: &Query) -> Result<bool> {
        let mut w = filter(q, &self.me);
        w.args.push(id.to_string().into());
        let sql = format!(
            "SELECT 1 FROM things t WHERE {} AND t.id=?{}",
            w.sql.join(" AND "),
            w.args.len()
        );
        let db = self.lock();
        let mut s = db.prepare_cached(&sql)?;
        let found = s.exists(params_from_iter(w.args))?;
        Ok(found)
    }

    pub fn counts(&self) -> Result<Counts> {
        let db = self.lock();
        let mut out = Counts::default();
        // All, which the index alone answers, less the few that were sent to one other device.
        let mut all = db
            .prepare_cached("SELECT kind, COUNT(*) FROM things WHERE hidden=0 AND removed=0 GROUP BY kind")?;
        let mut rows = all.query([])?;
        while let Some(r) = rows.next()? {
            out.kinds.insert(r.get(0)?, r.get(1)?);
        }
        let mut others = db.prepare_cached(
            "SELECT kind, COUNT(*) FROM things INDEXED BY t_to WHERE to_ IS NOT NULL AND to_<>?1 AND by IS NOT ?1 AND hidden=0 AND removed=0 GROUP BY kind",
        )?;
        let mut rows = others.query([&self.me])?;
        while let Some(r) = rows.next()? {
            if let Some(n) = out.kinds.get_mut(&r.get::<_, String>(0)?) {
                *n = n.saturating_sub(r.get(1)?);
            }
        }
        out.kinds.retain(|_, n| *n > 0);
        out.things = out
            .kinds
            .iter()
            .filter(|(k, _)| *k != "clip")
            .map(|(_, n)| n)
            .sum();
        let one = |sql: &str| -> Result<u64> { Ok(db.prepare_cached(sql)?.query_row([], |r| r.get(0))?) };
        out.collections = one("SELECT COUNT(*) FROM fields n WHERE n.item>='coll:' AND n.item<'coll;' AND n.field='name' AND n.value<>'null'
            AND NOT EXISTS(SELECT 1 FROM fields x WHERE x.item=n.item AND x.field='removed' AND x.value NOT IN ('null','false'))")?;
        out.reminders = one(
            "SELECT COUNT(*) FROM marks m JOIN things t ON t.id=m.item WHERE m.mark='remind' AND t.removed=0",
        )?;
        out.removed = one("SELECT COUNT(*) FROM things WHERE removed>0 AND removed>1 AND kind<>''")?;
        out.hidden = one("SELECT COUNT(*) FROM things WHERE hidden>0")?;
        out.versions = one("SELECT COUNT(*) FROM marks WHERE mark='versions'")?;
        Ok(out)
    }

    /// How many things each day has, from `since` to `until`. `offset` is the time zone in minutes.
    pub fn days(&self, since: u64, until: u64, offset: i64) -> Result<BTreeMap<String, u64>> {
        let db = self.lock();
        let mut q = db.prepare_cached(
            "SELECT (at + ?3) / 86400000, COUNT(*) FROM things WHERE hidden=0 AND removed=0 AND kind<>'clip'
               AND at>=?1 AND at<?2 GROUP BY 1",
        )?;
        let rows = q.query_map(rusqlite::params![since, until, offset * 60_000], |r| {
            Ok((r.get::<_, i64>(0)?, r.get(1)?))
        })?;
        let mut out = BTreeMap::new();
        for r in rows {
            let (d, n) = r?;
            out.insert(crate::time::day_name(d), n);
        }
        Ok(out)
    }

    /// Collections with how many things each has and the ids of the newest three.
    pub fn collections(&self) -> Result<Vec<Value>> {
        let all = self.items("coll")?;
        let db = self.lock();
        let mut out = vec![];
        for (id, f) in all {
            if crate::thing::truthy(f.get("removed")) || !f.contains_key("name") {
                continue;
            }
            let mark = format!("in/{id}");
            let n: u64 = db
                .prepare_cached("SELECT COUNT(*) FROM marks m JOIN things t ON t.id=m.item WHERE m.mark=?1 AND t.removed=0 AND t.hidden=0")?
                .query_row([&mark], |r| r.get(0))?;
            let mut q = db.prepare_cached(
                "SELECT t.id FROM marks m JOIN things t ON t.id=m.item WHERE m.mark=?1 AND t.removed=0 AND t.hidden=0
                   ORDER BY (t.files>0) DESC, t.at DESC LIMIT 3",
            )?;
            let ids: Vec<String> = q
                .query_map([&mark], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?;
            let mut q = db.prepare_cached(
                "SELECT t.kind, COUNT(*), SUM(t.size) FROM marks m JOIN things t ON t.id=m.item
                   WHERE m.mark=?1 AND t.removed=0 AND t.hidden=0 GROUP BY 1",
            )?;
            let mut rows = q.query([&mark])?;
            let (mut kinds, mut bytes) = (BTreeMap::<String, u64>::new(), 0u64);
            while let Some(r) = rows.next()? {
                kinds.insert(r.get(0)?, r.get(1)?);
                bytes += r.get::<_, u64>(2)?;
            }
            let mut v = json!({ "id": id, "count": n, "newest": ids, "kinds": kinds, "bytes": bytes });
            for (k, x) in f {
                v[k] = x;
            }
            out.push(v);
        }
        out.sort_by_key(|v| (v["order"].as_f64().unwrap_or(0.0) * 1000.0) as i64);
        Ok(out)
    }

    /// All tags in use with how often.
    pub fn tags(&self) -> Result<BTreeMap<String, u64>> {
        let db = self.lock();
        let mut q = db.prepare_cached(
            "SELECT substr(m.mark,5), COUNT(*) FROM marks m JOIN things t ON t.id=m.item
               WHERE m.mark>='tag/' AND m.mark<'tag0' AND t.removed=0 AND t.hidden=0 GROUP BY 1",
        )?;
        let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Finds things by the start of their words, in any order, best first. Several words may stand in
    /// different fields of one thing.
    pub fn find_words(&self, text: &str, q: &Query, limit: usize) -> Result<Vec<Hit>> {
        let words = words_of(text);
        if words.is_empty() {
            return Ok(vec![]);
        }
        let limit = limit.min(FIND_MAX);
        let db = self.lock();
        let w = filter(q, &self.me);
        let ask = |fts: &str, most: usize| -> Result<Vec<Raw>> {
            let mut args = w.args.clone();
            args.push(fts.to_string().into());
            let m = args.len();
            args.push((most as i64).into());
            // Of the newest 20,000 rows the best 3,000 are looked at: to weigh every row that has a common word takes
            // longer than typing the next letter. A name counts more than a word in a long page.
            let sql = format!(
                "SELECT r.item, r.field, r.ms, r.id, s.rank *
                   CASE WHEN r.field='title' THEN 8 WHEN r.field='said' THEN 6 WHEN r.field IN ('text','note') THEN 4 ELSE 1 END AS score
                 FROM (SELECT id, rank FROM (SELECT rowid AS id, rank FROM words WHERE words MATCH ?{m} ORDER BY rowid DESC LIMIT 20000)
                       ORDER BY rank LIMIT 3000) s
                 JOIN word_rows r ON r.id=s.id JOIN things t ON t.id=r.item
                 WHERE {} ORDER BY score, t.at DESC LIMIT ?{}",
                w.sql.join(" AND "),
                args.len()
            );
            let mut q = db.prepare_cached(&sql)?;
            let rows = q.query_map(params_from_iter(args), |r| {
                Ok(Raw {
                    item: r.get(0)?,
                    field: r.get(1)?,
                    ms: r.get(2)?,
                    row: r.get(3)?,
                })
            })?;
            Ok(rows.collect::<rusqlite::Result<_>>()?)
        };
        let each = words.iter().map(|w| format!("\"{w}\"*")).collect::<Vec<_>>();
        let all = each.join(" ");
        let mut hits: Vec<(Raw, &str)> = vec![];
        let mut seen: HashSet<String> = HashSet::new();
        for r in ask(&all, limit * 6)? {
            if seen.insert(r.item.clone()) {
                hits.push((r, &all));
            }
        }
        let mut each: Vec<(u64, &String)> = if words.len() > 1 && hits.len() < limit {
            let mut n = db.prepare_cached("SELECT COUNT(*) FROM words WHERE words MATCH ?1")?;
            each.iter()
                .map(|w| Ok((n.query_row([w], |r| r.get(0))?, w)))
                .collect::<Result<_>>()?
        } else {
            vec![]
        };
        // Each word somewhere in the thing, beginning with the one that is in the fewest.
        each.sort();
        if let Some(((_, rare), others)) = each.split_first() {
            let mut first = ask(rare, 3000)?;
            first.retain(|r| seen.insert(r.item.clone()));
            let mut q = db.prepare_cached(
                "SELECT r.item FROM words w JOIN word_rows r ON r.id=w.rowid WHERE words MATCH ?1
                   AND +w.rowid IN (SELECT x.id FROM json_each(?2) j JOIN word_rows x ON x.item=j.value)",
            )?;
            for (_, w) in others {
                let left = json!(first.iter().map(|r| &r.item).collect::<Vec<_>>()).to_string();
                let has: HashSet<String> = q
                    .query_map([*w, &left], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?;
                first.retain(|r| has.contains(&r.item));
            }
            hits.extend(first.into_iter().map(|r| (r, rare.as_str())));
        }
        hits.truncate(limit);
        // The text around the words. One pass for all of them: to begin anew for each row takes twenty times as long.
        let mut around: HashMap<i64, String> = HashMap::new();
        let mut q = db.prepare_cached(
            "SELECT rowid, snippet(words,0,char(1),char(2),char(3),12) FROM words WHERE words MATCH ?1
               AND +rowid IN (SELECT value FROM json_each(?2))",
        )?;
        for by in hits.iter().map(|h| h.1).collect::<HashSet<_>>() {
            let of: Vec<i64> = hits.iter().filter(|h| h.1 == by).map(|h| h.0.row).collect();
            let mut rows = q.query([by, &json!(of).to_string()])?;
            while let Some(r) = rows.next()? {
                around.insert(r.get(0)?, r.get(1)?);
            }
        }
        let mut out = vec![];
        for (h, _) in hits {
            if let Some(thing) = thing_row(&db, &h.item)? {
                let (before, matched, after) = split(around.get(&h.row).map_or("", |s| s));
                let field = if h.field.starts_with("p/") {
                    "text".into()
                } else {
                    h.field
                };
                out.push(Hit {
                    thing,
                    field,
                    before,
                    matched,
                    after,
                    ms: h.ms,
                });
            }
        }
        Ok(out)
    }

    /// Everything that is searched with one line: filters from plain words, then the words that are left.
    pub fn find(&self, text: &str, q: &Query, ctx: &Context, limit: usize) -> Result<Found> {
        let from = std::time::Instant::now();
        let (understood, rest) = understand(text, q, ctx);
        let filtered = understood != *q;
        let mut words = self.find_words(&rest, &understood, limit)?;
        let mut used = understood.clone();
        let mut left = rest.clone();
        if words_of(&rest).is_empty() && (filtered || !text.trim().is_empty()) {
            words = self.all(&understood, limit)?;
        } else if words.is_empty() && filtered {
            // The words may have been meant as they are: "march" the note, not the month.
            words = self.find_words(text, q, limit)?;
            if !words.is_empty() {
                used = q.clone();
                left = text.trim().into();
            }
        }
        Ok(Found {
            words,
            meaning: vec![],
            understood: used,
            text: left,
            ms: from.elapsed().as_millis() as u64,
        })
    }

    fn all(&self, q: &Query, limit: usize) -> Result<Vec<Hit>> {
        let page = self.things(q, None, limit.min(FIND_MAX))?;
        Ok(page
            .things
            .into_iter()
            .map(|thing| Hit {
                thing,
                ..Hit::default()
            })
            .collect())
    }
}

struct Raw {
    item: String,
    field: String,
    ms: Option<u64>,
    row: i64,
}

/// The words to look for. Quotes, stars and brackets are not a language here.
pub fn words_of(text: &str) -> Vec<String> {
    text.split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .take(12)
        .map(|w| w.to_lowercase())
        .collect()
}

fn split(s: &str) -> (String, String, String) {
    let clean = |x: &str| {
        x.replace(['\u{1}', '\u{2}'], "")
            .replace('\u{3}', "…")
            .replace(['\n', '\r', '\t'], " ")
    };
    match s.split_once('\u{1}') {
        Some((a, rest)) => {
            let (m, b) = rest.split_once('\u{2}').unwrap_or((rest, ""));
            (clean(a), clean(m), clean(b))
        }
        None => (clean(s), String::new(), String::new()),
    }
}

/// What a sentence may name: the person's devices and collections, and the day it is.
#[derive(Clone, Debug, Default)]
pub struct Context {
    pub now: u64,
    /// The time zone in minutes east of Greenwich.
    pub offset: i64,
    /// Lowercase name to id.
    pub devices: Vec<(String, String)>,
    pub collections: Vec<(String, String)>,
    /// The week starts on Sunday.
    pub sunday: bool,
}

fn kinds_for(word: &str) -> Option<&'static [&'static str]> {
    Some(match word {
        "reel" | "reels" => &["reel"],
        "video" | "videos" => &["video", "reel"],
        "photo" | "photos" | "picture" | "pictures" | "image" | "images" | "screenshot" | "screenshots" => {
            &["photo", "scan"]
        }
        "file" | "files" | "document" | "documents" => &["file", "folder"],
        "folder" | "folders" => &["folder"],
        "link" | "links" | "page" | "pages" | "article" | "articles" => &["link"],
        "note" | "notes" => &["note", "text", "list"],
        "voice" => &["voice"],
        "sound" | "sounds" | "song" | "songs" | "music" => &["sound"],
        "drawing" | "drawings" => &["drawing"],
        "scan" | "scans" => &["scan"],
        "contact" | "contacts" => &["contact"],
        "event" | "events" => &["event"],
        "list" | "lists" => &["list"],
        "code" | "codes" => &["code"],
        _ => return None,
    })
}

const EXTS: &[&str] = &[
    "pdf", "zip", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "txt", "mp3", "mp4", "mov", "png",
    "jpg", "gif", "apk",
];

/// Takes the filters out of a sentence. What is left are the words to look for.
pub fn understand(text: &str, q: &Query, ctx: &Context) -> (Query, String) {
    let mut out = q.clone();
    let mut s = format!(" {} ", text.trim().to_lowercase());
    let cut = |s: &mut String, what: &str| -> bool {
        let p = format!(" {what} ");
        match s.find(&p) {
            Some(i) => {
                s.replace_range(i..i + p.len(), " ");
                true
            }
            None => false,
        }
    };
    if text.contains('"') {
        return (out, text.trim().into()); // quoted words are meant as they are
    }
    for p in [
        "things i never opened",
        "never opened",
        "i never opened",
        "not opened",
        "unopened",
    ] {
        if cut(&mut s, p) {
            out.opened = Some(false);
        }
    }
    if cut(&mut s, "pinned") {
        out.pinned = Some(true);
    }
    for (name, id) in &ctx.devices {
        for p in [
            format!("from my {name}"),
            format!("from {name}"),
            format!("on {name}"),
        ] {
            if out.from.is_none() && cut(&mut s, &p) {
                out.from = Some(id.clone());
            }
        }
    }
    for (name, id) in &ctx.collections {
        for p in [format!("in {name}"), format!("in my {name}")] {
            if out.collection.is_none() && cut(&mut s, &p) {
                out.collection = Some(id.clone());
            }
        }
    }
    let local = ctx.now as i64 + ctx.offset * 60_000;
    let today = local.div_euclid(DAY as i64);
    let (y, m, _) = crate::time::civil(today);
    // 1970-01-01 was a Thursday.
    let weekday = (today + if ctx.sunday { 4 } else { 3 }).rem_euclid(7);
    let week = today - weekday;
    let month = |y: i64, m: i64| -> i64 {
        let n = y * 12 + (m - 1);
        crate::time::days_from_civil(n.div_euclid(12), n.rem_euclid(12) + 1, 1)
    };
    let (y, m) = (y, m as i64);
    let mut ranges: Vec<(String, i64, i64)> = vec![
        ("today".into(), today, today + 1),
        ("yesterday".into(), today - 1, today),
        ("this week".into(), week, week + 7),
        ("last week".into(), week - 7, week),
        ("this month".into(), month(y, m), month(y, m + 1)),
        ("last month".into(), month(y, m - 1), month(y, m)),
        ("this year".into(), month(y, 1), month(y + 1, 1)),
        ("last year".into(), month(y - 1, 1), month(y, 1)),
    ];
    for (i, n) in crate::time::MONTHS.iter().enumerate() {
        let i = i as i64 + 1;
        let yy = if i > m { y - 1 } else { y };
        for form in [format!("in {n}"), format!("from {n}")] {
            ranges.push((form, month(yy, i), month(yy, i + 1)));
        }
    }
    for (name, a, b) in ranges {
        for p in [format!("from {name}"), name.clone()] {
            if out.since.is_none() && cut(&mut s, &p) {
                let ms = |d: i64| (d * DAY as i64 - ctx.offset * 60_000).max(0) as u64;
                (out.since, out.until) = (Some(ms(a)), Some(ms(b)));
            }
        }
    }
    let words: Vec<String> = s.split_whitespace().map(str::to_string).collect();
    let filtered = out != *q;
    let mut left: Vec<String> = vec![];
    for (i, w) in words.iter().enumerate() {
        // "photos" alone, "reels about cooking", "pdf from last week". But "code red" stays as it is.
        let sure = words.len() == 1
            || filtered
            || matches!(
                words.get(i + 1).map(String::as_str),
                Some("about" | "of" | "with" | "from" | "in")
            );
        if i == 0 && sure && out.kinds.is_empty() && out.ext.is_none() {
            if EXTS.contains(&w.as_str()) {
                out.ext = Some(w.clone());
                continue;
            }
            if let Some(k) = kinds_for(w) {
                out.kinds = k.iter().map(|k| k.to_string()).collect();
                continue;
            }
            if matches!(w.as_str(), "things" | "everything" | "stuff") {
                continue;
            }
        }
        left.push(w.clone());
    }
    if left
        .first()
        .is_some_and(|w| matches!(w.as_str(), "about" | "of" | "with" | "from" | "in"))
        && left.len() < words.len()
    {
        left.remove(0);
    }
    (out, left.join(" "))
}

/// How many rows a table has, for tests and Storage.
pub fn rows(db: &Connection, table: &str) -> Result<u64> {
    Ok(db.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get(0))?)
}
