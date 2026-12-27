//! Who keeps what. Each device decides for itself which files to have, and lets go of one only when
//! another device has said that it has it all and keeps it.
use crate::files::Files;
use crate::log::{Log, DAY};
use crate::thing::{files_of, truthy, On};
use crate::{held, Result};
use rusqlite::{params, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::sync::Mutex;

/// A file up to this size comes to every device by itself, until somebody chooses otherwise.
pub const SMALL: u64 = 5 * 1024 * 1024 * 1024;
/// These always come. Larger ones leave room on the disk, unless somebody chose to keep all of them.
const TINY: u64 = 50 * 1024 * 1024;
/// A copy checked longer ago than this is read again before another device may count on it.
const FRESH: u64 = 7 * DAY;
/// What a device that keeps things by itself leaves free on its disk.
pub const RESERVE: u64 = 5 * 1024 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Keep {
    /// `small`, `recent` or `all`.
    pub mode: String,
    pub up_to: u64,
    /// In bytes. 0: no limit.
    pub limit: u64,
    /// Nobody chose it. A computer keeps everything by itself then, and leaves room on its disk.
    #[serde(
        skip_deserializing,
        rename = "auto",
        skip_serializing_if = "std::ops::Not::not"
    )]
    pub by_itself: bool,
}

impl Default for Keep {
    fn default() -> Self {
        Keep {
            mode: "small".into(),
            up_to: SMALL,
            limit: 0,
            by_itself: false,
        }
    }
}

pub fn keep_of(log: &Log, dev: &str) -> Result<Keep> {
    let item = format!("device:{dev}");
    if let Some(k) = log
        .get(&item, "keep")?
        .and_then(|v| serde_json::from_value(v).ok())
    {
        return Ok(k);
    }
    let home = truthy(log.get(&item, "home")?.as_ref());
    let kind = log.get(&item, "kind")?;
    let computer = matches!(
        kind.as_ref().and_then(Value::as_str),
        Some("windows" | "macos" | "linux")
    );
    Ok(Keep {
        mode: if home || computer { "all" } else { "small" }.into(),
        by_itself: computer && !home,
        ..Default::default()
    })
}

/// A file to fetch.
#[derive(Clone, Debug, PartialEq)]
pub struct Want {
    pub root: String,
    pub size: u64,
    pub name: String,
    pub thing: String,
    pub role: String,
    pub tree: bool,
    /// The person asked for it, or a player waits for it.
    pub tapped: bool,
    /// Also over a relay, whatever its size.
    pub anyway: bool,
    /// One file out of a folder, asked for without the rest.
    pub alone: bool,
}

impl Want {
    /// The line on the Transfers page that it belongs to: its thing, or `<thing>/<path>` for a file asked for alone.
    pub fn line(&self) -> String {
        match self.name.split_once('/').filter(|_| self.alone) {
            Some((_, p)) => format!("{}/{p}", self.thing),
            None => self.thing.clone(),
        }
    }
}

/// The conditions that make this device want a thing's files, as SQL over `things t`.
fn policy(k: &Keep, now: u64) -> String {
    // What the person said does not go to this device: `wants/photos` and `wants/files`.
    let no = |what: &str| {
        format!("EXISTS(SELECT 1 FROM fields w WHERE w.item='device:'||?1 AND w.field='wants/{what}' AND w.value='false')")
    };
    let own = &format!(
        "(t.to_ IS NULL OR t.to_=?1) AND NOT (t.kind IN ('photo','video','reel') AND {}) AND NOT (t.kind IN ('file','folder','scan','sound') AND {})",
        no("photos"),
        no("files")
    );
    let pinned = "EXISTS(SELECT 1 FROM marks m JOIN fields c ON c.item='coll:'||substr(m.mark,4) AND c.field='keep_here/'||?1
                  AND c.value='true' WHERE m.item=t.id AND m.mark LIKE 'in/%')";
    let small = format!("t.size<={}", k.up_to);
    match k.mode.as_str() {
        "all" => own.to_string(),
        "recent" => format!(
            "{own} AND ({small} OR t.at>={} OR t.pinned=1 OR {pinned})",
            now.saturating_sub(30 * DAY)
        ),
        _ => format!("{own} AND ({small} OR {pinned})"),
    }
}

struct Row {
    root: String,
    size: u64,
    thing: String,
    role: String,
    tree: bool,
}

/// The name a file will have on this disk.
fn named(log: &Log, r: &Row) -> Result<String> {
    if r.role == "in" {
        // One file of a folder: beside the others, under the folder's name.
        let p: Option<(String, String)> = log
            .lock()
            .prepare_cached("SELECT p, tree FROM trees WHERE root=?1 LIMIT 1")?
            .query_row([&r.root], |x| Ok((x.get(0)?, x.get(1)?)))
            .optional()?;
        let folder = log.thing(&r.thing)?.map(|t| t.name()).unwrap_or_default();
        let folder = if folder.is_empty() {
            "sealed".to_string()
        } else {
            crate::files::safe_name(&folder)
        };
        return Ok(p
            .map(|(p, _)| format!("{folder}/{p}"))
            .unwrap_or_else(|| "file".into()));
    }
    let f = log.fields(&r.thing)?;
    if let Some(x) = files_of(f.get("files")).into_iter().find(|x| x.root == r.root) {
        let name = crate::files::safe_name(&x.name);
        return Ok(match (x.tree, r.role.as_str()) {
            (true, _) => format!("lists/{name}.json"),
            (_, "thumb") => format!("small/{name}"),
            _ => name,
        });
    }
    Ok(format!("sealed/{}", r.root.get(..12).unwrap_or("file")))
}

fn rows(log: &Log, sql: &str, args: impl rusqlite::Params) -> Result<Vec<Row>> {
    let db = log.lock();
    let mut q = db.prepare_cached(sql)?;
    let it = q.query_map(args, |r| {
        Ok(Row {
            root: r.get(0)?,
            size: r.get(1)?,
            thing: r.get(2)?,
            role: r.get(3)?,
            tree: r.get(4)?,
        })
    })?;
    Ok(it.collect::<rusqlite::Result<_>>()?)
}

/// What this device still has to fetch, in this order: what the person tapped, small pictures and lists,
/// then what it keeps, newest first. Within the limit.
pub fn wanted(files: &Files, k: &Keep, max: usize) -> Result<Vec<Want>> {
    let log = &files.log;
    let mut out: Vec<Want> = vec![];
    let mut seen: HashSet<String> = HashSet::new();
    let mut alone: HashSet<String> = HashSet::new();
    let taps: Vec<(String, bool)> = {
        let db = log.lock();
        let mut q = db.prepare_cached("SELECT root, anyway FROM wants ORDER BY at DESC, root")?;
        let it = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
        it.collect::<rusqlite::Result<_>>()?
    };
    let mut asked = vec![];
    for (root, anyway) in taps {
        let r = about(log, &root)?;
        if r.as_ref().is_some_and(|r| r.role == "in") {
            alone.insert(root.clone());
        }
        asked.push((root, anyway, r));
    }
    let mut push = |out: &mut Vec<Want>, r: Row, tapped: bool, anyway: bool| -> Result<()> {
        if out.len() < max && seen.insert(r.root.clone()) {
            let name = named(log, &r)?;
            out.push(Want {
                alone: alone.contains(&r.root),
                root: r.root,
                size: r.size,
                name,
                thing: r.thing,
                role: r.role,
                tree: r.tree,
                tapped,
                anyway,
            });
        }
        Ok(())
    };
    for (root, anyway, r) in asked {
        let mut left = 0;
        if !files.whole(&root)? {
            left += 1;
            if let Some(r) = r {
                push(&mut out, r, true, anyway)?;
            }
        } else {
            let inside = rows(
                log,
                "SELECT t.root, t.size, r.item, 'in', 0 FROM trees t JOIN roots r ON r.root=t.tree LEFT JOIN files f ON f.root=t.root
                   WHERE t.tree=?1 AND COALESCE(f.whole,0)=0 LIMIT ?2",
                params![root, max as i64],
            )?;
            left += inside.len();
            for r in inside {
                push(&mut out, r, true, anyway)?;
            }
        }
        if left == 0 {
            log.lock()
                .prepare_cached("DELETE FROM wants WHERE root=?1")?
                .execute([&root])?;
        }
    }
    for r in rows(
        log,
        "SELECT r.root, r.size, r.item, r.role, r.tree FROM roots r JOIN things t ON t.id=r.item LEFT JOIN files f ON f.root=r.root
           WHERE COALESCE(f.whole,0)=0 AND t.removed=0 AND (r.role='thumb' OR r.tree=1) ORDER BY t.at DESC LIMIT ?1",
        params![max as i64],
    )? {
        push(&mut out, r, false, false)?;
    }
    let mut room = room(files, k)?;
    let rule = policy(k, log.now());
    // Big files come by themselves only as long as the disk has room for them. Small ones always do.
    let careful = k.by_itself || k.mode == "small";
    let mut spare = if careful {
        crate::files::free_space(&files.dir()).map_or(u64::MAX >> 1, |f| f.saturating_sub(RESERVE))
    } else {
        u64::MAX >> 1
    };
    let sure = if careful { TINY.min(k.up_to) } else { k.up_to };
    let big = spare.max(sure);
    let sql = format!(
        "SELECT root, size, item, role, tree FROM (
           SELECT r.root AS root, r.size AS size, r.item AS item, r.role AS role, r.tree AS tree, t.at AS at, '' AS p
             FROM roots r JOIN things t ON t.id=r.item LEFT JOIN files f ON f.root=r.root
             WHERE COALESCE(f.whole,0)=0 AND t.removed=0 AND r.role<>'thumb' AND r.tree=0 AND r.size<={big} AND {rule}
           UNION ALL
           SELECT e.root, e.size, r.item, 'in', 0, t.at, e.p
             FROM trees e JOIN roots r ON r.root=e.tree JOIN things t ON t.id=r.item LEFT JOIN files f ON f.root=e.root
             WHERE COALESCE(f.whole,0)=0 AND t.removed=0 AND e.size<={big} AND {rule})
         ORDER BY at DESC, item, p LIMIT ?2"
    );
    for r in rows(log, &sql, params![log.me, max as i64])? {
        if r.size <= room && (r.size <= spare || r.size <= sure) {
            room -= r.size;
            spare = spare.saturating_sub(r.size);
            push(&mut out, r, false, false)?;
        }
    }
    Ok(out)
}

/// Bytes that may still be taken by itself.
pub fn room(files: &Files, k: &Keep) -> Result<u64> {
    Ok(if k.limit == 0 {
        u64::MAX
    } else {
        k.limit.saturating_sub(files.used()?)
    })
}

fn about(log: &Log, root: &str) -> Result<Option<Row>> {
    let mut r = rows(
        log,
        "SELECT root, size, item, role, tree FROM roots WHERE root=?1 LIMIT 1",
        [root],
    )?;
    if r.is_empty() {
        r = rows(
            log,
            "SELECT t.root, t.size, r.item, 'in', 0 FROM trees t JOIN roots r ON r.root=t.tree WHERE t.root=?1 LIMIT 1",
            [root],
        )?;
    }
    Ok(r.pop())
}

/// What is known of one file that is not here, to fetch it.
pub fn want(files: &Files, root: &str) -> Result<Option<Want>> {
    let Some(r) = about(&files.log, root)? else {
        return Ok(None);
    };
    let name = named(&files.log, &r)?;
    Ok(Some(Want {
        alone: r.role == "in",
        root: r.root,
        size: r.size,
        name,
        thing: r.thing,
        role: r.role,
        tree: r.tree,
        tapped: true,
        anyway: true,
    }))
}

/// The person tapped a thing, or one file of a folder.
pub fn tap(files: &Files, thing: &str, path: Option<&str>, anyway: bool) -> Result<()> {
    let log = &files.log;
    let mut roots: Vec<String> = vec![];
    let f = log.fields(thing)?;
    let mut all = files_of(f.get("files"));
    if all.is_empty() {
        all = files_of(f.get("hroots"));
    }
    match path {
        Some(p) => {
            for t in all.iter().filter(|x| x.tree) {
                let db = log.lock();
                roots.extend(
                    db.prepare_cached("SELECT root FROM trees WHERE tree=?1 AND p=?2")?
                        .query_row([&t.root, p], |r| r.get::<_, String>(0))
                        .optional()?,
                );
            }
        }
        None => roots.extend(all.into_iter().map(|x| x.root)),
    }
    // The newest comes first, and the main file of a thing before the rest of it.
    let now = log.now();
    let n = roots.len() as u64;
    let db = log.lock();
    for (i, r) in roots.iter().enumerate() {
        db.prepare_cached(
            "INSERT INTO wants VALUES(?1,?2,?3) ON CONFLICT(root) DO UPDATE SET at=?2, anyway=MAX(anyway,?3)",
        )?
        .execute(params![r, now + n - i as u64, anyway])?;
    }
    Ok(())
}

/// One file that is needed here, whatever this device keeps.
pub fn tap_root(files: &Files, root: &str) -> Result<()> {
    files
        .log
        .lock()
        .prepare_cached("INSERT INTO wants VALUES(?1,?2,0) ON CONFLICT(root) DO UPDATE SET at=?2")?
        .execute(params![root, files.log.now()])?;
    Ok(())
}

/// A file that could go from this device, if another one has it.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Free {
    pub root: String,
    pub size: u64,
    pub thing: String,
}

/// Files here that this device need not keep, largest first. Only of things that another device has
/// said to have whole. Small pictures always stay.
pub fn could_go(files: &Files, k: &Keep, only: Option<&str>) -> Result<Vec<Free>> {
    let log = &files.log;
    let rule = policy(k, log.now());
    let others: Vec<String> = log.others()?;
    let sql = format!(
        "SELECT root, size, item, '', 0 FROM (
           SELECT r.root AS root, f.size AS size, r.item AS item FROM roots r JOIN things t ON t.id=r.item JOIN files f ON f.root=r.root
             WHERE f.whole=1 AND f.stays=0 AND r.role<>'thumb' AND r.tree=0 AND t.removed=0 AND (?2=t.id OR (?2='' AND NOT ({rule})))
           UNION
           SELECT e.root, f.size, r.item FROM trees e JOIN roots r ON r.root=e.tree JOIN things t ON t.id=r.item JOIN files f ON f.root=e.root
             WHERE f.whole=1 AND f.stays=0 AND t.removed=0 AND (?2=t.id OR (?2='' AND NOT ({rule}))))
         ORDER BY size DESC"
    );
    let found = rows(log, &sql, params![log.me, only.unwrap_or("")])?;
    let mut sure: HashMap<String, bool> = HashMap::new();
    let mut wanted: HashMap<String, bool> = HashMap::new();
    let mut out = vec![];
    for r in found {
        let ok = match sure.get(&r.thing) {
            Some(x) => *x,
            None => {
                let f = log.fields(&r.thing)?;
                let x = others.iter().any(|d| {
                    f.get(&format!("on/{d}"))
                        .and_then(|v| v["all"].as_bool())
                        .unwrap_or(false)
                });
                sure.insert(r.thing.clone(), x);
                x
            }
        };
        if !ok {
            continue;
        }
        // The same file may belong to another thing that this device keeps.
        let shared = match wanted.get(&r.root) {
            Some(x) => *x,
            None => {
                let sql = format!(
                    "SELECT r.root, 0, r.item, '', 0 FROM roots r JOIN things t ON t.id=r.item
                       WHERE r.root=?2 AND t.id<>?3 AND t.removed=0 AND {rule}"
                );
                let x = !rows(log, &sql, params![log.me, r.root, r.thing])?.is_empty();
                wanted.insert(r.root.clone(), x);
                x
            }
        };
        if !shared {
            out.push(Free {
                root: r.root,
                size: r.size,
                thing: r.thing,
            });
        }
    }
    let mut seen = HashSet::new();
    out.retain(|f| seen.insert(f.root.clone()));
    Ok(out)
}

/// Writes down how much of a thing this device has, for the numbers on the cards of all devices.
/// Gives false when nothing changed.
pub fn count(files: &Files, thing: &str) -> Result<bool> {
    let log = &files.log;
    let field = format!("on/{}", log.me);
    let was = log.get(thing, &field)?.filter(|v| !v.is_null());
    let (now, _) = here(files, thing)?;
    let same = match (&was, &now) {
        (None, None) => true,
        (Some(v), Some(n)) => serde_json::from_value::<On>(v.clone()).is_ok_and(|v| v == *n),
        (Some(v), None) => v["files"] == json!(0) && v["all"] == json!(false),
        _ => false,
    };
    if same {
        return Ok(false);
    }
    log.set(thing, &field, serde_json::to_value(now.unwrap_or_default())?)?;
    Ok(true)
}

/// The files of a thing that a person counts, without small pictures and lists.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Sum {
    pub files: u64,
    pub size: u64,
    /// How much of it is here.
    pub bytes: u64,
}

pub fn sum(files: &Files, thing: &str) -> Result<Sum> {
    let db = files.log.lock();
    let one = "COALESCE(CASE WHEN f.whole=1 THEN f.size ELSE MIN(f.size, 4194304*(SELECT COUNT(*) FROM pieces p WHERE p.root=f.root)) END, 0)";
    let mut out = Sum::default();
    for sql in [
        format!(
            "SELECT COUNT(*), COALESCE(SUM(r.size),0), COALESCE(SUM({one}),0) FROM roots r LEFT JOIN files f ON f.root=r.root
               WHERE r.item=?1 AND r.tree=0 AND r.role NOT IN ('thumb','ver')"
        ),
        format!(
            "SELECT COUNT(*), COALESCE(SUM(e.size),0), COALESCE(SUM({one}),0) FROM roots r JOIN trees e ON e.tree=r.root
               LEFT JOIN files f ON f.root=e.root WHERE r.item=?1 AND r.role<>'ver'"
        ),
    ] {
        let x: (u64, u64, u64) =
            db.prepare_cached(&sql)?
                .query_row([thing], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
        out.files += x.0;
        out.size += x.1;
        out.bytes += x.2;
    }
    Ok(out)
}

/// How much of a thing is on this device, and as a part of 1. None: it has no files.
pub fn here(files: &Files, thing: &str) -> Result<(Option<On>, f64)> {
    let db = files.log.lock();
    let one = "COALESCE(CASE WHEN f.whole=1 THEN f.size ELSE MIN(f.size, 4194304*(SELECT COUNT(*) FROM pieces p WHERE p.root=f.root)) END, 0)";
    let (mut n, mut whole, mut bytes, mut all) = (0u64, 0u64, 0u64, 0u64);
    for sql in [
        format!("SELECT COUNT(*), COALESCE(SUM(COALESCE(f.whole,0)),0), COALESCE(SUM({one}),0), COALESCE(SUM(r.size),0)
                   FROM roots r LEFT JOIN files f ON f.root=r.root WHERE r.item=?1"),
        format!("SELECT COUNT(*), COALESCE(SUM(COALESCE(f.whole,0)),0), COALESCE(SUM({one}),0), COALESCE(SUM(e.size),0)
                   FROM roots r JOIN trees e ON e.tree=r.root LEFT JOIN files f ON f.root=e.root WHERE r.item=?1"),
    ] {
        let x: (u64, u64, u64, u64) = db.prepare_cached(&sql)?.query_row([thing], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))?;
        n += x.0;
        whole += x.1;
        bytes += x.2;
        all += x.3;
    }
    if n == 0 {
        return Ok((None, 1.0));
    }
    // A folder whose list is not here yet: nobody knows how many files it has.
    let unknown: bool = db
        .prepare_cached(
            "SELECT EXISTS(SELECT 1 FROM roots r LEFT JOIN files f ON f.root=r.root WHERE r.item=?1 AND r.tree=1 AND COALESCE(f.whole,0)=0)",
        )?
        .query_row([thing], |r| r.get(0))?;
    let part = if whole == n && !unknown {
        1.0
    } else if all == 0 {
        0.0
    } else {
        (bytes as f64 / all as f64).min(0.999)
    };
    Ok((
        Some(On {
            files: whole,
            bytes,
            all: whole == n && !unknown,
        }),
        part,
    ))
}

/// The questions this device has open about its own files. See `node.rs`, `KeepAsk`.
///
/// A device says yes only while it has no question open about that file itself. If two ask at the same
/// time, the one with the higher id gives its question up. So whoever says yes has the file, is not about to
/// let it go, and can do so later only after a yes from someone else: one whole copy always stays.
#[derive(Default)]
pub struct Asking(Mutex<HashMap<String, bool>>);

impl Asking {
    /// Opens a question. False: it is open already.
    pub fn begin(&self, root: &str) -> bool {
        held(&self.0).insert(root.to_string(), true).is_none()
    }

    /// Another device asks. `has` looks whether the file is here, whole and checked, and writes down that the
    /// other one counts on it. It runs under the same lock as `commit`.
    pub fn answer(&self, root: &str, me: &str, them: &str, has: impl FnOnce() -> bool) -> bool {
        let mut m = held(&self.0);
        if let Some(open) = m.get_mut(root) {
            if me < them {
                return false;
            }
            *open = false;
        }
        has()
    }

    /// Someone said yes: `remove` lets the file go, unless the question was given up meanwhile.
    pub fn commit(&self, root: &str, remove: impl FnOnce()) -> bool {
        let mut m = held(&self.0);
        let ok = m.remove(root) == Some(true);
        if ok {
            remove();
        }
        ok
    }

    pub fn end(&self, root: &str) {
        held(&self.0).remove(root);
    }
}

/// True when this device has the file whole, in its own folder, and read it lately. Reads it now if not.
pub fn vouch(files: &Files, root: &str, them: &str) -> Result<bool> {
    // One that no thing here speaks of goes with the next sweep, so nobody may count on it.
    let ok = files.known(root)?.is_some_and(|k| k.whole && !k.stays) && files.speaks_of(root)?;
    if ok {
        files
            .log
            .lock()
            .prepare_cached("INSERT OR IGNORE INTO counted_on VALUES(?1,?2)")?
            .execute([root, them])?;
    }
    Ok(ok)
}

/// Files of yfme's own here that nobody read again for a week, the oldest first.
pub fn to_check(files: &Files) -> Result<Vec<String>> {
    let before = files.log.now().saturating_sub(FRESH);
    let db = files.log.lock();
    let mut q = db.prepare_cached(
        "SELECT root FROM files WHERE whole=1 AND stays=0 AND checked<?1 ORDER BY checked LIMIT 5000",
    )?;
    let rows = q.query_map([before], |r| r.get(0))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// Before the question is answered: a copy that was not looked at for a week is read again.
pub fn fresh(files: &Files, root: &str) -> Result<bool> {
    match files.known(root)? {
        Some(k) if k.whole && !k.stays => {
            if files.log.now().saturating_sub(k.checked) < FRESH
                && k.path.metadata().is_ok_and(|m| m.len() == k.size)
            {
                return Ok(true);
            }
            files.verify(root)
        }
        _ => Ok(false),
    }
}

/// Files that no thing speaks of any more go at once.
pub fn sweep(files: &Files) -> Result<u64> {
    let mut n = 0;
    let orphans = files.orphans()?;
    for root in &orphans {
        n += files.forget_orphan(root)?;
    }
    files.stray()?;
    let db = files.log.lock();
    db.execute(
        "DELETE FROM trees WHERE NOT EXISTS(SELECT 1 FROM roots r WHERE r.root=trees.tree)
           AND NOT EXISTS(SELECT 1 FROM fresh n WHERE n.root=trees.tree)",
        [],
    )?;
    db.execute("DELETE FROM wants WHERE NOT EXISTS(SELECT 1 FROM roots r WHERE r.root=wants.root) AND NOT EXISTS(SELECT 1 FROM trees t WHERE t.root=wants.root)", [])?;
    drop(db);
    if !orphans.is_empty() {
        files.log.write_back()?;
    }
    Ok(n)
}

/// Everything about space on this device, for the Storage page.
pub fn storage(files: &Files, k: &Keep) -> Result<Value> {
    let log = &files.log;
    let mut kinds: HashMap<String, (u64, u64)> = HashMap::new();
    let mut seen: BTreeSet<String> = BTreeSet::new();
    let own = rows(
        log,
        "SELECT f.root, f.size, t.kind, '', 0 FROM files f JOIN roots r ON r.root=f.root JOIN things t ON t.id=r.item WHERE f.whole=1 AND f.stays=0
         UNION ALL
         SELECT f.root, f.size, t.kind, '', 0 FROM files f JOIN trees e ON e.root=f.root JOIN roots r ON r.root=e.tree JOIN things t ON t.id=r.item
           WHERE f.whole=1 AND f.stays=0",
        [],
    )?;
    for r in own {
        if seen.insert(r.root) {
            let x = kinds.entry(r.thing).or_default();
            x.0 += 1;
            x.1 += r.size;
        }
    }
    let used = files.used()?;
    let free: u64 = could_go(files, k, None)?.iter().map(|f| f.size).sum();
    // The same file dropped more than once is kept once. The things are what can be reduced.
    let twice: u64 = log.lock().query_row(
        "SELECT COALESCE(SUM(n-1),0) FROM (SELECT COUNT(*) AS n FROM roots r JOIN things t ON t.id=r.item
           WHERE r.role='main' AND r.size>0 AND t.removed=0 AND t.hidden=0 GROUP BY r.root HAVING n>1)",
        [],
        |r| r.get(0),
    )?;
    let pages: u64 = log.lock().query_row(
        "SELECT (SELECT * FROM pragma_page_count())*(SELECT * FROM pragma_page_size())",
        [],
        |r| r.get(0),
    )?;
    // What lies in the whole chat, wherever it is: every file once.
    let mut all_kinds: HashMap<String, u64> = HashMap::new();
    let mut seen: BTreeSet<String> = BTreeSet::new();
    for r in rows(
        log,
        "SELECT r.root, r.size, t.kind, '', 0 FROM roots r JOIN things t ON t.id=r.item WHERE t.kind<>''
         UNION ALL
         SELECT e.root, e.size, t.kind, '', 0 FROM trees e JOIN roots r ON r.root=e.tree JOIN things t ON t.id=r.item WHERE t.kind<>''",
        [],
    )? {
        if seen.insert(r.root) {
            *all_kinds.entry(r.thing).or_default() += r.size;
        }
    }
    let all: u64 = all_kinds.values().sum();
    Ok(json!({
        "all": all, "all_kinds": all_kinds,
        "used": used + pages, "files": used, "chat": pages, "could_go": free, "twice": twice,
        "kinds": kinds.into_iter().map(|(k, (n, b))| (k, json!({"n": n, "bytes": b}))).collect::<serde_json::Map<_, _>>(),
        "disk_free": crate::files::free_space(&files.dir()), "keep": k,
    }))
}

#[cfg(test)]
#[allow(clippy::needless_range_loop)]
mod tests {
    use super::*;
    use rand::{Rng, SeedableRng};

    /// Five devices that let go of files at random, with answers that arrive late, and devices that come and
    /// go. Whatever happens, one whole copy stays.
    #[test]
    fn the_last_copy_stays() {
        enum Mail {
            Ask(usize, usize, usize),
            Yes(usize, usize),
            No(usize, usize),
        }
        for seed in 0..20u64 {
            let mut rng = rand::rngs::StdRng::seed_from_u64(seed);
            let (nodes, roots) = (5, 6);
            let name = |i: usize| format!("{i}");
            let mut has = vec![vec![true; roots]; nodes];
            let asks: Vec<Asking> = (0..nodes).map(|_| Asking::default()).collect();
            let mut mail: Vec<Mail> = vec![];
            let mut up = vec![true; nodes];
            let mut freed = 0;
            for _ in 0..10_000 {
                let (n, r) = (rng.random_range(0..nodes), rng.random_range(0..roots));
                match rng.random_range(0..10) {
                    0..=2 => {
                        if up[n] && has[n][r] && asks[n].begin(&name(r)) {
                            let to = (n + rng.random_range(1..nodes)) % nodes;
                            if up[to] {
                                mail.push(Mail::Ask(n, to, r));
                            } else {
                                asks[n].end(&name(r));
                            }
                        }
                    }
                    3 => {
                        // A device stops: its open questions are forgotten, letters to it are lost.
                        up[n] = !up[n];
                        for r in 0..roots {
                            asks[n].end(&name(r));
                        }
                        mail.retain(|m| match m {
                            Mail::Ask(a, b, _) => *a != n && *b != n,
                            Mail::Yes(a, _) | Mail::No(a, _) => *a != n,
                        });
                        // Whoever waited for it hears nothing and gives up.
                        for (i, a) in asks.iter().enumerate() {
                            if i != n {
                                for r in 0..roots {
                                    let waits = mail.iter().any(|m| match m {
                                        Mail::Ask(x, _, y) | Mail::Yes(x, y) | Mail::No(x, y) => {
                                            *x == i && *y == r
                                        }
                                    });
                                    if !waits {
                                        a.end(&name(r));
                                    }
                                }
                            }
                        }
                    }
                    4 => {
                        // It is fetched again from someone who has it.
                        if up[n] && (0..nodes).any(|x| x != n && up[x] && has[x][r]) {
                            has[n][r] = true;
                        }
                    }
                    _ if !mail.is_empty() => {
                        let i = rng.random_range(0..mail.len());
                        match mail.swap_remove(i) {
                            Mail::Ask(from, to, r) => {
                                let yes = asks[to].answer(&name(r), &name(to), &name(from), || has[to][r]);
                                mail.push(if yes {
                                    Mail::Yes(from, r)
                                } else {
                                    Mail::No(from, r)
                                });
                            }
                            Mail::Yes(to, r) => {
                                if asks[to].commit(&name(r), || has[to][r] = false) {
                                    freed += 1;
                                }
                            }
                            Mail::No(to, r) => asks[to].end(&name(r)),
                        }
                    }
                    _ => {}
                }
                for r in 0..roots {
                    assert!((0..nodes).any(|n| has[n][r]), "seed {seed}: file {r} is gone");
                }
            }
            assert!(freed > 100, "the test must free something: {freed}");
        }
    }
}
