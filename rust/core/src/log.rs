//! One list of small changes ("ops") per device. Every device ends up with every list, and working
//! them out in any order gives the same chat. The tables beside the ops (`fields`, `things`, `marks`,
//! `words`) are only there to be fast, and can be built again from them.
use crate::thing::{ext_of, files_of, known_kind, name_of, truthy, Thing};
use crate::{CoreError, Result};
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

/// Sets one field of one thing. `seq` counts 1, 2, 3 for each device, `hlc` orders them in time.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Op {
    pub dev: String,
    pub seq: u64,
    pub hlc: u64,
    pub item: String,
    pub field: String,
    pub value: Value,
}

/// What a device has: the last `seq` of each device's list.
pub type Have = BTreeMap<String, u64>;

/// Longer values are files.
pub const VALUE_MAX: usize = 256 * 1024;
const NAME_MAX: usize = 200;
/// Removed things stay this long.
pub const KEEP_REMOVED: u64 = 30 * DAY;
pub const DAY: u64 = 24 * 3600 * 1000;
/// Versions of a thing that stay however old they are.
const KEEP_VERSIONS: usize = 20;
/// A thing dated later than this from now arrived from a device with a wrong clock.
const FUTURE: u64 = 5 * 60 * 1000;

/// What taking in changes did.
#[derive(Debug, Default)]
pub struct Applied {
    pub new: usize,
    pub items: BTreeSet<String>,
}

pub struct Log {
    folder: std::path::PathBuf,
    pub me: String,
    pub(crate) db: Mutex<Connection>,
    last: AtomicU64,
    /// Added to this device's clock, in milliseconds. Only tests move it.
    pub skew: std::sync::atomic::AtomicI64,
}

/// Fields that hold words worth finding.
fn has_words(field: &str) -> bool {
    matches!(
        field,
        "text" | "title" | "note" | "read" | "said" | "link" | "place" | "contact"
    ) || field.starts_with("p/")
        || field.starts_with("say/")
}

/// Fields that stay readable when a thing is gone or hidden: they hold no word of what it was.
pub(crate) fn stays_plain(field: &str) -> bool {
    matches!(
        field,
        "removed" | "until" | "hidden" | "sealed" | "hroots" | "at" | "pinned"
    ) || field.starts_with("on/")
}

pub fn is_thing(item: &str) -> bool {
    item.len() == 32 && item.bytes().all(|b| b.is_ascii_hexdigit())
}

pub fn new_id() -> String {
    crate::hex(&rand::random::<[u8; 16]>())
}

impl Log {
    pub fn open(file: &Path, me: &str) -> Result<Log> {
        let db = Connection::open(file)?;
        db.busy_timeout(std::time::Duration::from_secs(10))?;
        // Things have random ids, so each write touches pages all over the file. They are gathered in the journal and put in
        // place together, up to 64 MB: a new device that gets a whole chat needs far fewer of them on a slow disk.
        db.execute_batch(
            "PRAGMA auto_vacuum=INCREMENTAL;
             PRAGMA journal_mode=WAL;
             PRAGMA synchronous=FULL;
             PRAGMA wal_autocheckpoint=16000;
             PRAGMA journal_size_limit=67108864;
             PRAGMA secure_delete=ON;
             PRAGMA cache_size=-16000;
             PRAGMA temp_store=MEMORY;
             CREATE TABLE IF NOT EXISTS ops(dev TEXT, seq INTEGER, hlc INTEGER, item TEXT, field TEXT, value TEXT,
               PRIMARY KEY(dev, seq)) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS ops_item ON ops(item, field, hlc);
             CREATE TABLE IF NOT EXISTS heads(dev TEXT PRIMARY KEY, seq INTEGER) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS fields(item TEXT, field TEXT, hlc INTEGER, dev TEXT, value TEXT,
               PRIMARY KEY(item, field)) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS f_on ON fields(field, item) WHERE field>='on/' AND field<'on0';
             CREATE INDEX IF NOT EXISTS f_fits ON fields(value, item) WHERE field='fits';
             CREATE TABLE IF NOT EXISTS things(id TEXT PRIMARY KEY, kind TEXT, at INTEGER, by TEXT, seq INTEGER,
               to_ TEXT, hidden INTEGER, removed INTEGER, pinned INTEGER, starred INTEGER, opened INTEGER, size INTEGER,
               host TEXT, name TEXT, ext TEXT, until_ INTEGER, opens INTEGER, files INTEGER) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS t_at ON things(at, id) WHERE hidden=0 AND removed=0;
             CREATE INDEX IF NOT EXISTS t_kind ON things(kind, at, id) WHERE hidden=0 AND removed=0;
             CREATE INDEX IF NOT EXISTS t_away ON things(removed) WHERE removed>0;
             CREATE INDEX IF NOT EXISTS t_until ON things(until_) WHERE until_>0;
             CREATE INDEX IF NOT EXISTS t_to ON things(to_, by, kind) WHERE to_ IS NOT NULL;
             CREATE INDEX IF NOT EXISTS t_files ON things(kind, at, id) WHERE files>0 AND hidden=0 AND removed=0;
             CREATE INDEX IF NOT EXISTS t_opens ON things(opens) WHERE opens>0;
             CREATE INDEX IF NOT EXISTS f_same ON fields(value) WHERE field='same';
             CREATE INDEX IF NOT EXISTS t_hidden ON things(hidden) WHERE hidden>0;
             CREATE TABLE IF NOT EXISTS arrived(item TEXT PRIMARY KEY, ms INTEGER) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS marks(mark TEXT, item TEXT, PRIMARY KEY(mark, item)) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS marks_item ON marks(item);
             CREATE TABLE IF NOT EXISTS roots(root TEXT, item TEXT, size INTEGER, role TEXT, tree INTEGER,
               PRIMARY KEY(root, item)) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS roots_item ON roots(item);
             CREATE TABLE IF NOT EXISTS pieces(root TEXT, i INTEGER, PRIMARY KEY(root, i)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS files(root TEXT PRIMARY KEY, size INTEGER, list BLOB, path TEXT, name TEXT,
               stays INTEGER DEFAULT 0, whole INTEGER DEFAULT 0, checked INTEGER DEFAULT 0, mtime INTEGER DEFAULT 0,
               problem TEXT) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS trees(tree TEXT, p TEXT, root TEXT, size INTEGER, ms INTEGER, x INTEGER,
               PRIMARY KEY(tree, p)) WITHOUT ROWID;
             CREATE INDEX IF NOT EXISTS trees_root ON trees(root);
             CREATE TABLE IF NOT EXISTS fresh(root TEXT PRIMARY KEY, at INTEGER, path TEXT) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS wants(root TEXT PRIMARY KEY, at INTEGER, anyway INTEGER DEFAULT 0) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS counted_on(root TEXT, dev TEXT, PRIMARY KEY(root, dev)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS peers(dev TEXT PRIMARY KEY, have TEXT, seen INTEGER) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS vectors(thing TEXT, part INTEGER, kind TEXT, v BLOB,
               PRIMARY KEY(kind, thing, part)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS local(k TEXT PRIMARY KEY, v TEXT) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS word_rows(id INTEGER PRIMARY KEY, item TEXT, field TEXT, ms INTEGER);
             CREATE INDEX IF NOT EXISTS word_item ON word_rows(item, field);
             CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(text,
               tokenize='unicode61 remove_diacritics 2', prefix='2 3');
             INSERT INTO words(words, rank) VALUES('secure-delete', 1);",
        )?;
        let last: u64 = db.query_row("SELECT COALESCE(MAX(hlc),0) FROM fields", [], |r| r.get(0))?;
        Ok(Log {
            folder: file.parent().map(Path::to_path_buf).unwrap_or_default(),
            me: me.into(),
            db: Mutex::new(db),
            last: AtomicU64::new(last),
            skew: Default::default(),
        })
    }

    pub(crate) fn lock(&self) -> MutexGuard<'_, Connection> {
        self.db.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Where it lies: the data folder.
    pub fn folder(&self) -> &Path {
        &self.folder
    }

    #[doc(hidden)]
    pub fn lock_for_tests(&self) -> MutexGuard<'_, Connection> {
        self.lock()
    }

    /// Now, in milliseconds since 1970.
    pub fn now(&self) -> u64 {
        now_ms().saturating_add_signed(self.skew.load(Ordering::Relaxed))
    }

    /// Later than everything seen, even when this device's clock is behind.
    fn tick(&self) -> u64 {
        let now = self.now() << 16;
        self.last.fetch_max(now, Ordering::SeqCst);
        self.last.fetch_add(1, Ordering::SeqCst) + 1
    }

    /// Writes a change made on this device.
    pub fn set(&self, item: &str, field: &str, value: Value) -> Result<Op> {
        let ops = self.set_all(&[(item.to_string(), field.to_string(), value)])?;
        ops.into_iter().next().ok_or(CoreError::Damaged)
    }

    /// Writes several changes at once: all of them or none.
    pub fn set_all(&self, changes: &[(String, String, Value)]) -> Result<Vec<Op>> {
        let mut db = self.lock();
        let tx = db.transaction()?;
        let from = head(&tx, &self.me)?;
        let mut ops = Vec::with_capacity(changes.len());
        for (n, (item, field, value)) in changes.iter().enumerate() {
            ops.push(Op {
                dev: self.me.clone(),
                seq: from + 1 + n as u64,
                hlc: self.tick(),
                item: item.clone(),
                field: field.clone(),
                value: value.clone(),
            });
        }
        if ops.iter().any(|o| !fits(o)) {
            return Err(CoreError::Refused("too long"));
        }
        self.apply_in(&tx, &ops)?;
        tx.commit()?;
        Ok(ops)
    }

    /// Takes changes from any device. Old, repeated and out-of-order ones do no harm.
    pub fn apply(&self, ops: &[Op]) -> Result<Applied> {
        let mut db = self.lock();
        let tx = db.transaction()?;
        let out = self.apply_in(&tx, ops)?;
        tx.commit()?;
        Ok(out)
    }

    fn apply_in(&self, tx: &Transaction, ops: &[Op]) -> Result<Applied> {
        let mut out = Applied::default();
        let mut heads: BTreeMap<&str, u64> = BTreeMap::new();
        let mut worded: BTreeSet<(String, String)> = BTreeSet::new();
        let mut placed: BTreeSet<String> = BTreeSet::new();
        let now = self.now();
        {
            let mut add = tx.prepare_cached("INSERT INTO ops VALUES(?1,?2,?3,?4,?5,?6)")?;
            let mut hid = tx.prepare_cached(
                "SELECT hlc FROM fields WHERE item=?1 AND field='sealed' AND value<>'null'",
            )?;
            // The later change wins. The device id settles a tie, the same way everywhere.
            let mut win = tx.prepare_cached(
                "INSERT INTO fields VALUES(?1,?2,?3,?4,?5) ON CONFLICT(item,field) DO UPDATE SET hlc=?3, dev=?4, value=?5
                 WHERE (?3, ?4) > (hlc, dev)",
            )?;
            for o in ops {
                let last = match heads.get(o.dev.as_str()) {
                    Some(x) => *x,
                    None => head(tx, &o.dev)?,
                };
                heads.insert(&o.dev, last);
                if o.seq != last + 1 || !fits(o) {
                    continue; // known already, or a gap: the next sync brings it again in order
                }
                heads.insert(&o.dev, o.seq);
                self.last.fetch_max(o.hlc, Ordering::SeqCst);
                // A plain change from before the thing was hidden: its words are not kept.
                let sealed_at: Option<u64> = hid.query_row([&o.item], |r| r.get(0)).optional()?;
                let mut v = o.value.to_string();
                if sealed_at.is_some_and(|h| h >= o.hlc) && !stays_plain(&o.field) {
                    v = "null".into();
                }
                add.execute(params![o.dev, o.seq, o.hlc, o.item, o.field, v])?;
                let won = win.execute(params![o.item, o.field, o.hlc, o.dev, v])?;
                if won > 0 {
                    if o.field == "next" {
                        placed.extend(o.item.strip_prefix("device:").map(str::to_string));
                    }
                    if has_words(&o.field) {
                        worded.insert((o.item.clone(), o.field.clone()));
                    }
                    if o.field == "sealed" && !o.value.is_null() {
                        self.hush(tx, &o.item, o.hlc, &mut worded)?;
                    }
                }
                if is_thing(&o.item) {
                    tx.prepare_cached("INSERT OR IGNORE INTO arrived VALUES(?1,?2)")?
                        .execute(params![o.item, now])?;
                }
                out.items.insert(o.item.clone());
                out.new += 1;
            }
        }
        for (dev, seq) in &heads {
            tx.prepare_cached("INSERT INTO heads VALUES(?1,?2) ON CONFLICT(dev) DO UPDATE SET seq=?2")?
                .execute(params![dev, seq])?;
        }
        // What a device made belongs to the one that took its place.
        for dev in placed {
            let to = heir(tx, &dev)?;
            if to == dev {
                let mut q =
                    tx.prepare_cached("SELECT DISTINCT item FROM ops WHERE dev=?1 AND length(item)=32")?;
                let mine = q.query_map([&dev], |r| r.get::<_, String>(0))?;
                for item in mine.collect::<rusqlite::Result<Vec<_>>>()? {
                    refresh(tx, &item)?;
                }
            } else {
                tx.execute("UPDATE things SET by=?2 WHERE by=?1", [&dev, &to])?;
                tx.execute("UPDATE things SET to_=?2 WHERE to_=?1", [&dev, &to])?;
            }
        }
        for item in out.items.iter().filter(|i| is_thing(i)) {
            refresh(tx, item)?;
        }
        for (item, field) in worded {
            index(tx, &item, &field, now)?;
        }
        Ok(out)
    }

    /// A thing was hidden: every plain word of it goes, from the ops too.
    fn hush(
        &self,
        tx: &Transaction,
        item: &str,
        hlc: u64,
        worded: &mut BTreeSet<(String, String)>,
    ) -> Result<()> {
        let mut q = tx.prepare_cached("SELECT DISTINCT field FROM ops WHERE item=?1")?;
        let fields: Vec<String> = q
            .query_map([item], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        for f in fields.iter().filter(|f| !stays_plain(f)) {
            tx.prepare_cached("UPDATE ops SET value='null' WHERE item=?1 AND field=?2 AND hlc<=?3")?
                .execute(params![item, f, hlc])?;
            tx.prepare_cached("UPDATE fields SET value='null' WHERE item=?1 AND field=?2 AND hlc<=?3")?
                .execute(params![item, f, hlc])?;
            worded.insert((item.to_string(), f.clone()));
        }
        // An older sealed copy is of no use either.
        tx.prepare_cached("UPDATE ops SET value='null' WHERE item=?1 AND field='sealed' AND hlc<?2")?
            .execute(params![item, hlc])?;
        tx.prepare_cached("DELETE FROM vectors WHERE thing=?1")?
            .execute([item])?;
        Ok(())
    }

    /// Brings the file on the disk in line with what was blanked, so that nothing can be read from it.
    pub fn settle(&self) -> Result<()> {
        let db = self.lock();
        db.execute_batch("INSERT INTO words(words) VALUES('optimize')")?;
        {
            // It gives back one page with each step.
            let mut q = db.prepare("PRAGMA incremental_vacuum")?;
            let mut rows = q.query([])?;
            while rows.next()?.is_some() {}
        }
        drop(db);
        self.write_back()
    }

    /// Until then the file still holds what was just taken out of it, names included.
    pub(crate) fn write_back(&self) -> Result<()> {
        self.lock()
            .query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |_| Ok(()))?;
        Ok(())
    }

    /// Lets go of the file, so that it can be removed also where open files cannot be.
    pub fn leave(&self) -> Result<()> {
        let mut db = self.lock();
        let _ = db.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |_| Ok(()));
        *db = Connection::open_in_memory()?;
        Ok(())
    }

    pub fn have(&self) -> Result<Have> {
        let db = self.lock();
        let mut q = db.prepare_cached("SELECT dev, seq FROM heads")?;
        let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Up to `max` changes that a device with `have` is missing, each list in order.
    pub fn missing(&self, have: &Have, max: usize) -> Result<Vec<Op>> {
        let mut out = Vec::new();
        let mut bytes = 0;
        for (dev, last) in self.have()? {
            let from = have.get(&dev).copied().unwrap_or(0);
            if from >= last || out.len() >= max {
                continue;
            }
            let db = self.lock();
            let mut q = db.prepare_cached(
                "SELECT dev,seq,hlc,item,field,value FROM ops WHERE dev=?1 AND seq>?2 ORDER BY seq LIMIT ?3",
            )?;
            let mut rows = q.query(params![dev, from, (max - out.len()) as i64])?;
            while let Some(r) = rows.next()? {
                let v: String = r.get(5)?;
                bytes += v.len() + 200;
                // One message holds 32 MB at most. The rest comes with the next question.
                if bytes > 16 * 1024 * 1024 && !out.is_empty() {
                    return Ok(out);
                }
                out.push(Op {
                    dev: r.get(0)?,
                    seq: r.get(1)?,
                    hlc: r.get(2)?,
                    item: r.get(3)?,
                    field: r.get(4)?,
                    value: serde_json::from_str(&v)?,
                });
            }
        }
        Ok(out)
    }

    /// True when `have` lacks something that is here.
    pub fn ahead_of(&self, have: &Have) -> Result<bool> {
        Ok(self
            .have()?
            .iter()
            .any(|(d, s)| have.get(d).copied().unwrap_or(0) < *s))
    }

    pub fn get(&self, item: &str, field: &str) -> Result<Option<Value>> {
        let v: Option<String> = self
            .lock()
            .prepare_cached("SELECT value FROM fields WHERE item=?1 AND field=?2")?
            .query_row([item, field], |r| r.get(0))
            .optional()?;
        Ok(v.map(|v| serde_json::from_str(&v)).transpose()?)
    }

    /// All fields of an item that hold something.
    pub fn fields(&self, item: &str) -> Result<BTreeMap<String, Value>> {
        fields(&self.lock(), item)
    }

    /// Items whose name starts with `kind:`, with their fields. Devices, collections, rules, settings.
    pub fn items(&self, kind: &str) -> Result<BTreeMap<String, BTreeMap<String, Value>>> {
        let db = self.lock();
        let mut q = db.prepare_cached("SELECT item, field, value FROM fields WHERE item>=?1 AND item<?2")?;
        let mut rows = q.query([format!("{kind}:"), format!("{kind};")])?;
        let mut out: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();
        while let Some(r) = rows.next()? {
            let item: String = r.get(0)?;
            let v: Value = serde_json::from_str(&r.get::<_, String>(2)?)?;
            if !v.is_null() {
                out.entry(item[kind.len() + 1..].to_string())
                    .or_default()
                    .insert(r.get(1)?, v);
            }
        }
        Ok(out)
    }

    /// A setting that all devices share.
    pub fn shared(&self, name: &str) -> Result<Option<Value>> {
        Ok(self.get(&format!("set:{name}"), "v")?.filter(|v| !v.is_null()))
    }

    /// Everything as text, to compare two devices in tests.
    pub fn picture(&self) -> Result<String> {
        let db = self.lock();
        let mut q = db.prepare(
            "SELECT item||'.'||field||'='||value FROM fields WHERE value<>'null' ORDER BY item, field",
        )?;
        let rows = q.query_map([], |r| r.get::<_, String>(0))?;
        Ok(rows.collect::<rusqlite::Result<Vec<_>>>()?.join("\n"))
    }

    /// Builds the fast tables again from the ops.
    pub fn rebuild(&self) -> Result<()> {
        let now = self.now();
        let mut db = self.lock();
        let tx = db.transaction()?;
        tx.execute_batch(
            "DELETE FROM fields; DELETE FROM things; DELETE FROM marks; DELETE FROM roots; DELETE FROM word_rows;
             DELETE FROM heads; DELETE FROM words;
             INSERT INTO heads SELECT dev, MAX(seq) FROM ops GROUP BY dev;
             INSERT INTO fields SELECT item, field, hlc, dev, value FROM
               (SELECT *, ROW_NUMBER() OVER (PARTITION BY item, field ORDER BY hlc DESC, dev DESC) AS n FROM ops) WHERE n=1;",
        )?;
        let items: Vec<String> = {
            let mut q = tx.prepare("SELECT DISTINCT item FROM fields WHERE length(item)=32")?;
            let rows = q.query_map([], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for i in items.iter().filter(|i| is_thing(i)) {
            refresh(&tx, i)?;
            for f in fields(&tx, i)?.keys().filter(|f| has_words(f)) {
                index(&tx, i, f, now)?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    /// Lets go for good of what was removed 30 days ago, of what has reached its `until`, and of old
    /// versions. The numbers of the ops stay, so syncing goes on. Gives the things that are gone.
    pub fn blank(&self, now: u64) -> Result<Vec<String>> {
        let mut db = self.lock();
        let tx = db.transaction()?;
        let gone: Vec<String> = {
            let mut q = tx.prepare_cached(
                "SELECT id FROM things WHERE (removed>0 AND removed<=?1) OR (until_>0 AND until_<=?2 AND pinned=0)",
            )?;
            let rows = q.query_map(params![now.saturating_sub(KEEP_REMOVED), now], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for id in &gone {
            let all = fields(&tx, id)?;
            for f in all.keys().filter(|f| !matches!(f.as_str(), "removed" | "until")) {
                blank_field(&tx, id, f, u64::MAX)?;
                if has_words(f) {
                    index(&tx, id, f, now)?;
                }
            }
            tx.execute(
                "UPDATE ops SET value='null' WHERE item=?1 AND field NOT IN ('removed','until') AND value<>'null'",
                [id],
            )?;
            tx.execute("DELETE FROM vectors WHERE thing=?1", [id])?;
            refresh(&tx, id)?;
        }
        // Older versions: the newest 20 of a thing stay, others 30 days.
        let old = now.saturating_sub(KEEP_REMOVED) << 16;
        let many: Vec<(String, String)> = {
            let mut q = tx.prepare_cached(
                "SELECT item, field FROM fields WHERE field>='ver/' AND field<'ver0' AND value<>'null' ORDER BY item, field DESC",
            )?;
            let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let (mut at, mut n) = (String::new(), 0);
        for (item, field) in many {
            n = if item == at { n + 1 } else { 1 };
            at.clone_from(&item);
            let hlc = field[4..].parse::<u64>().unwrap_or(0);
            if n > KEEP_VERSIONS && hlc < old {
                blank_field(&tx, &item, &field, u64::MAX)?;
                refresh(&tx, &item)?;
            }
        }
        tx.commit()?;
        drop(db);
        if !gone.is_empty() {
            self.settle()?;
        }
        Ok(gone)
    }

    // Devices are things in the log too, so every device learns about a new or a removed one.
    pub fn add_device(&self, id: &str, name: &str) -> Result<()> {
        self.set(&format!("device:{id}"), "name", Value::from(name))
            .map(|_| ())
    }
    pub fn remove_device(&self, id: &str) -> Result<()> {
        self.set(&format!("device:{id}"), "gone", Value::from(true))
            .map(|_| ())
    }
    /// Once removed, a device stays removed: any device's `gone` counts, whatever came later.
    pub fn trusts(&self, id: &str) -> Result<bool> {
        let item = format!("device:{id}");
        Ok(self
            .lock()
            .prepare_cached(
                "SELECT EXISTS(SELECT 1 FROM ops WHERE item=?1 AND field='name')
                    AND NOT EXISTS(SELECT 1 FROM ops WHERE item=?1 AND field='gone' AND value='true')",
            )?
            .query_row([&item], |r| r.get(0))?)
    }
    pub fn is_gone(&self, id: &str) -> Result<bool> {
        Ok(self
            .lock()
            .prepare_cached(
                "SELECT EXISTS(SELECT 1 FROM ops WHERE item=?1 AND field='gone' AND value='true')",
            )?
            .query_row([format!("device:{id}")], |r| r.get(0))?)
    }
    /// The device that took the place of this one (`place.rs`).
    pub fn next_of(&self, id: &str) -> Result<Option<String>> {
        next_of(&self.lock(), id)
    }
    /// The ids of the other devices that belong to the person.
    pub fn others(&self) -> Result<Vec<String>> {
        let all: Vec<String> = self
            .items("device")?
            .into_keys()
            .filter(|d| *d != self.me)
            .collect();
        let mut out = vec![];
        for d in all {
            if self.trusts(&d)? && self.next_of(&d)?.is_none() {
                out.push(d);
            }
        }
        Ok(out)
    }

    // What this device remembers for itself. Never synced.
    pub fn local(&self, k: &str) -> Result<Option<Value>> {
        let v: Option<String> = self
            .lock()
            .prepare_cached("SELECT v FROM local WHERE k=?1")?
            .query_row([k], |r| r.get(0))
            .optional()?;
        Ok(v.and_then(|v| serde_json::from_str(&v).ok()))
    }
    pub fn set_local(&self, k: &str, v: &Value) -> Result<()> {
        self.lock()
            .prepare_cached("INSERT INTO local VALUES(?1,?2) ON CONFLICT(k) DO UPDATE SET v=?2")?
            .execute(params![k, v.to_string()])?;
        Ok(())
    }

    /// What another device was seen to have, and when.
    pub fn note_peer(&self, dev: &str, have: &Have) -> Result<()> {
        self.lock()
            .prepare_cached(
                "INSERT INTO peers VALUES(?1,?2,?3) ON CONFLICT(dev) DO UPDATE SET have=?2, seen=?3",
            )?
            .execute(params![dev, serde_json::to_string(have)?, self.now()])?;
        Ok(())
    }
    pub fn peers(&self) -> Result<BTreeMap<String, (Have, u64)>> {
        let db = self.lock();
        let mut q = db.prepare_cached("SELECT dev, have, seen FROM peers")?;
        let rows = q.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, u64>(2)?,
            ))
        })?;
        let mut out = BTreeMap::new();
        for r in rows {
            let (d, h, s) = r?;
            out.insert(d, (serde_json::from_str(&h).unwrap_or_default(), s));
        }
        Ok(out)
    }

    /// One thing with its fields. What a device has of its files is added by `Files`.
    pub fn thing(&self, id: &str) -> Result<Option<Thing>> {
        let db = self.lock();
        thing_row(&db, id)
    }
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn fits(o: &Op) -> bool {
    !o.item.is_empty()
        && o.item.len() <= NAME_MAX
        && !o.field.is_empty()
        && o.field.len() <= NAME_MAX
        && o.dev.len() <= NAME_MAX
        && o.hlc < i64::MAX as u64
        && match &o.value {
            Value::String(s) => s.len() <= VALUE_MAX,
            Value::Null | Value::Bool(_) | Value::Number(_) => true,
            v => v.to_string().len() <= VALUE_MAX,
        }
}

fn head(db: &Connection, dev: &str) -> Result<u64> {
    Ok(db
        .prepare_cached("SELECT seq FROM heads WHERE dev=?1")?
        .query_row([dev], |r| r.get(0))
        .optional()?
        .unwrap_or(0))
}

pub(crate) fn fields(db: &Connection, item: &str) -> Result<BTreeMap<String, Value>> {
    let mut q = db.prepare_cached("SELECT field, value FROM fields WHERE item=?1 AND value<>'null'")?;
    let mut rows = q.query([item])?;
    let mut out = BTreeMap::new();
    while let Some(r) = rows.next()? {
        out.insert(r.get(0)?, serde_json::from_str(&r.get::<_, String>(1)?)?);
    }
    Ok(out)
}

/// Blanks one field: its value goes, its place in the lists stays.
pub(crate) fn blank_field(db: &Connection, item: &str, field: &str, until: u64) -> Result<()> {
    let until = until.min(i64::MAX as u64);
    db.prepare_cached(
        "UPDATE ops SET value='null' WHERE item=?1 AND field=?2 AND hlc<=?3 AND value<>'null'",
    )?
    .execute(params![item, field, until])?;
    db.prepare_cached("UPDATE fields SET value='null' WHERE item=?1 AND field=?2 AND hlc<=?3")?
        .execute(params![item, field, until])?;
    Ok(())
}

fn num(v: Option<&Value>) -> u64 {
    match v {
        Some(Value::Bool(true)) => 1,
        Some(Value::Number(n)) => n
            .as_u64()
            .or_else(|| n.as_f64().map(|f| f.max(0.0) as u64))
            .unwrap_or(0),
        _ => 0,
    }
}

fn next_of(db: &Connection, dev: &str) -> Result<Option<String>> {
    let v: Option<String> = db
        .prepare_cached("SELECT value FROM fields WHERE item='device:'||?1 AND field='next'")?
        .query_row([dev], |r| r.get(0))
        .optional()?;
    Ok(v.and_then(|v| serde_json::from_str::<Option<String>>(&v).ok().flatten()))
}

/// The device that is now what this one was. Mostly the same.
fn heir(db: &Connection, dev: &str) -> Result<String> {
    let mut at = dev.to_string();
    for _ in 0..200 {
        match next_of(db, &at)? {
            Some(n) if n != dev => at = n,
            _ => break,
        }
    }
    Ok(at)
}

/// Works out the row of a thing from its fields.
fn refresh(db: &Connection, id: &str) -> Result<()> {
    let f = fields(db, id)?;
    db.prepare_cached("DELETE FROM marks WHERE item=?1")?
        .execute([id])?;
    db.prepare_cached("DELETE FROM roots WHERE item=?1")?
        .execute([id])?;
    let hidden = truthy(f.get("sealed"));
    let kind = f.get("kind").and_then(Value::as_str);
    // Something about a removed thing may still arrive from a device that was off. It goes with the rest.
    let rest = truthy(f.get("removed")) && f.keys().any(|k| !stays_plain(k));
    if kind.is_none() && !hidden && !rest {
        db.prepare_cached("DELETE FROM things WHERE id=?1")?
            .execute([id])?;
        return Ok(());
    }
    let (by, seq): (String, u64) = db
        .prepare_cached("SELECT dev, seq FROM ops WHERE item=?1 ORDER BY hlc, dev LIMIT 1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?)))?;
    let by = heir(db, &by)?;
    let to = match f.get("to").and_then(Value::as_str) {
        Some(to) => Some(heir(db, to)?),
        None => None,
    };
    let arrived: u64 = db
        .prepare_cached("SELECT ms FROM arrived WHERE item=?1")?
        .query_row([id], |r| r.get(0))
        .optional()?
        .unwrap_or(u64::MAX >> 1);
    let at = match num(f.get("at")) {
        at if at > arrived.saturating_add(FUTURE) => arrived,
        at => at,
    };
    let mut files = files_of(f.get("files"));
    if hidden {
        files.extend(
            files_of(f.get("hroots"))
                .into_iter()
                .filter(|x| x.name != "names"),
        );
    }
    let size: u64 = files.iter().map(|x| x.all.unwrap_or(x.size)).sum();
    let main = files.iter().find(|x| x.role == "main");
    let host = f
        .get("link")
        .and_then(|l| l.get("host"))
        .and_then(Value::as_str)
        .unwrap_or("");
    let removed = num(f.get("removed")).max(truthy(f.get("removed")) as u64);
    db.prepare_cached(
        "INSERT INTO things VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18)
         ON CONFLICT(id) DO UPDATE SET kind=?2, at=?3, by=?4, seq=?5, to_=?6, hidden=?7, removed=?8, pinned=?9, starred=?10,
           opened=?11, size=?12, host=?13, name=?14, ext=?15, until_=?16, opens=?17, files=?18",
    )?
    .execute(params![
        id,
        if hidden { "hidden" } else { kind.map(known_kind).unwrap_or("") },
        at,
        by,
        seq,
        to,
        hidden,
        removed,
        truthy(f.get("pinned")),
        truthy(f.get("starred")),
        num(f.get("opened")),
        size,
        host,
        if hidden { String::new() } else { name_of(&f) },
        main.map(|m| ext_of(&m.name)).unwrap_or_default(),
        num(f.get("until")),
        num(f.get("opens")),
        files.len() as u64,
    ])?;
    let mut mark = db.prepare_cached("INSERT OR IGNORE INTO marks VALUES(?1,?2)")?;
    if !hidden {
        for (k, _) in f.iter().filter(|(k, v)| {
            (k.starts_with("in/") || k.starts_with("tag/") || k.starts_with("ran/")) && truthy(Some(v))
        }) {
            mark.execute([k.as_str(), id])?;
        }
        for x in f.get("facts").and_then(Value::as_array).into_iter().flatten() {
            if let Some(n) = x.get("f").and_then(Value::as_str) {
                mark.execute([format!("fact/{n}").as_str(), id])?;
            }
        }
        let again = f.get("remind").is_some_and(|r| r["every"].is_string());
        if f.contains_key("remind") && (again || !truthy(f.get("remind_done"))) {
            mark.execute(["remind", id])?;
        }
        if f.contains_key("remind") {
            mark.execute(["reminded", id])?;
        }
        if f.contains_key("save") {
            let s = f
                .get("save")
                .and_then(|s| s.get("state"))
                .and_then(Value::as_str)
                .unwrap_or("");
            mark.execute([format!("save/{s}").as_str(), id])?;
        }
        if f.keys().any(|k| k.starts_with("ver/")) {
            mark.execute(["versions", id])?;
        }
    }
    let mut root = db.prepare_cached("INSERT OR IGNORE INTO roots VALUES(?1,?2,?3,?4,?5)")?;
    for x in files.iter().filter(|x| !x.root.is_empty()) {
        root.execute(params![x.root, id, x.size, x.role, x.tree])?;
    }
    // A thing speaks of them now: from here on they go when it does.
    let mut told = db.prepare_cached("DELETE FROM fresh WHERE root=?1")?;
    for x in files.iter().filter(|x| !x.root.is_empty()) {
        if told.execute([&x.root])? > 0 && x.tree {
            db.prepare_cached("DELETE FROM fresh WHERE root IN (SELECT root FROM trees WHERE tree=?1)")?
                .execute([&x.root])?;
        }
    }
    for x in f
        .iter()
        .filter(|(k, _)| k.starts_with("ver/"))
        .flat_map(|(_, v)| files_of(v.get("files")))
    {
        root.execute(params![x.root, id, x.size, "ver", x.tree])?;
    }
    for x in files_of(f.get("hroots")) {
        root.execute(params![
            x.root,
            id,
            x.size,
            if x.role.is_empty() { "main" } else { &x.role },
            x.tree
        ])?;
    }
    // Pictures and files inside a note.
    for (_, v) in f.iter().filter(|(k, _)| k.starts_with("p/")) {
        for x in files_of(Some(&json!([v.get("file").cloned().unwrap_or(Value::Null)]))) {
            if !x.root.is_empty() {
                root.execute(params![x.root, id, x.size, "part", false])?;
            }
        }
    }
    for k in ["boxes", "lines"] {
        for x in files_of(f.get(k).map(|v| json!([v])).as_ref()) {
            root.execute(params![x.root, id, x.size, "thumb", false])?;
        }
    }
    Ok(())
}

/// Puts the words of one field in the index, in place of those that were there.
fn index(db: &Connection, item: &str, field: &str, now: u64) -> Result<()> {
    let ids: Vec<i64> = {
        let mut q = db.prepare_cached("SELECT id FROM word_rows WHERE item=?1 AND field=?2")?;
        let rows = q.query_map([item, field], |r| r.get(0))?;
        rows.collect::<rusqlite::Result<_>>()?
    };
    for id in ids {
        db.prepare_cached("DELETE FROM words WHERE rowid=?1")?
            .execute([id])?;
        db.prepare_cached("DELETE FROM word_rows WHERE id=?1")?
            .execute([id])?;
    }
    if !is_thing(item) {
        return Ok(());
    }
    // Hidden things are never here, and a note for later not before its day.
    let quiet: bool = db
        .prepare_cached("SELECT COALESCE((SELECT hidden=1 OR opens>?2 FROM things WHERE id=?1), 1)")?
        .query_row(params![item, now], |r| r.get(0))?;
    if quiet {
        return Ok(());
    }
    let v: Option<String> = db
        .prepare_cached("SELECT value FROM fields WHERE item=?1 AND field=?2")?
        .query_row([item, field], |r| r.get(0))
        .optional()?;
    let v: Value = match v {
        Some(v) => serde_json::from_str(&v)?,
        None => return Ok(()),
    };
    let put = |field: &str, text: &str, ms: Option<u64>| -> Result<()> {
        if text.trim().is_empty() {
            return Ok(());
        }
        db.prepare_cached("INSERT INTO word_rows(item, field, ms) VALUES(?1,?2,?3)")?
            .execute(params![item, field, ms])?;
        db.prepare_cached("INSERT INTO words(rowid, text) VALUES(?1,?2)")?
            .execute(params![db.last_insert_rowid(), text])?;
        Ok(())
    };
    match (&v, field) {
        // The password of a Wi-Fi is no word to find, nor to stand among what was found.
        (Value::String(s), "text") => match crate::clip::wifi_of(s) {
            Some((name, _)) => put(field, &format!("Wi-Fi {name}"), None)?,
            None => put(field, s, None)?,
        },
        (Value::String(s), _) => put(field, s, None)?,
        (Value::Array(parts), "said") => {
            for p in parts {
                put(field, p["text"].as_str().unwrap_or(""), p["ms"].as_u64())?;
            }
        }
        (Value::Object(o), "link") => {
            for k in ["caption", "creator", "sound", "host"] {
                put(field, o.get(k).and_then(Value::as_str).unwrap_or(""), None)?;
            }
        }
        (Value::Object(o), _) => {
            let all: Vec<&str> = o
                .iter()
                .filter(|(k, _)| *k != "o" && *k != "t")
                .filter_map(|(_, v)| v.as_str())
                .collect();
            put(field, &all.join(" "), None)?;
        }
        _ => {}
    }
    Ok(())
}

impl Log {
    /// Puts the words of notes in the index whose day has come. Gives their ids.
    pub fn open_later(&self, before: u64, now: u64) -> Result<Vec<String>> {
        let mut db = self.lock();
        let tx = db.transaction()?;
        let ids: Vec<String> = {
            let mut q = tx.prepare_cached("SELECT id FROM things WHERE opens>?1 AND opens<=?2")?;
            let rows = q.query_map([before, now], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for id in &ids {
            for f in fields(&tx, id)?.keys().filter(|f| has_words(f)) {
                index(&tx, id, f, now)?;
            }
        }
        tx.commit()?;
        Ok(ids)
    }
}

pub(crate) fn thing_row(db: &Connection, id: &str) -> Result<Option<Thing>> {
    let row: Option<(String, u64, String)> = db
        .prepare_cached("SELECT kind, at, by FROM things WHERE id=?1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .optional()?;
    let Some((kind, at, by)) = row else {
        return Ok(None);
    };
    let mut f = fields(db, id)?;
    f.remove("kind");
    f.remove("at");
    if let Some(Value::String(to)) = f.get_mut("to") {
        *to = heir(db, to)?;
    }
    Ok(Some(Thing {
        id: id.into(),
        kind,
        at,
        by,
        f,
        devices: 1,
        here: 1.0,
    }))
}
