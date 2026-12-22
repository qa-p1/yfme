//! One list of small changes ("ops") per device. Every device ends up with every list, and working
//! them out in any order gives the same chat.
use crate::Result;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::Mutex;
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

pub struct Log {
    pub me: String,
    pub(crate) db: Mutex<Connection>,
}

impl Log {
    pub fn open(file: &Path, me: &str) -> Result<Log> {
        let db = Connection::open(file)?;
        db.execute_batch(
            "PRAGMA journal_mode=WAL;
             CREATE TABLE IF NOT EXISTS ops(dev TEXT, seq INTEGER, hlc INTEGER, item TEXT, field TEXT, value TEXT,
               PRIMARY KEY(dev, seq)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS fields(item TEXT, field TEXT, hlc INTEGER, dev TEXT, value TEXT,
               PRIMARY KEY(item, field)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS pieces(root TEXT, i INTEGER, PRIMARY KEY(root, i)) WITHOUT ROWID;
             CREATE TABLE IF NOT EXISTS files(root TEXT PRIMARY KEY, size INTEGER, list BLOB, path TEXT) WITHOUT ROWID;
             CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(item UNINDEXED, field UNINDEXED, text,
               tokenize='unicode61 remove_diacritics 2', prefix='2 3');",
        )?;
        Ok(Log {
            me: me.into(),
            db: Mutex::new(db),
        })
    }

    pub(crate) fn lock(&self) -> std::sync::MutexGuard<'_, Connection> {
        self.db.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Writes a change made on this device.
    pub fn set(&self, item: &str, field: &str, value: Value) -> Result<Op> {
        let op = {
            let db = self.lock();
            let (seq, last): (u64, u64) = db.query_row(
                "SELECT COALESCE((SELECT MAX(seq) FROM ops WHERE dev=?1),0)+1, COALESCE((SELECT MAX(hlc) FROM ops),0)",
                [&self.me],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )?;
            // Later than everything seen, even when this device's clock is behind.
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0)
                << 16;
            Op {
                dev: self.me.clone(),
                seq,
                hlc: now.max(last + 1),
                item: item.into(),
                field: field.into(),
                value,
            }
        };
        self.apply(std::slice::from_ref(&op))?;
        Ok(op)
    }

    /// Takes changes from any device. Old, repeated and out-of-order ones do no harm.
    pub fn apply(&self, ops: &[Op]) -> Result<usize> {
        let mut db = self.lock();
        let tx = db.transaction()?;
        let mut new = 0;
        for o in ops {
            let last: u64 = tx.query_row(
                "SELECT COALESCE(MAX(seq),0) FROM ops WHERE dev=?1",
                [&o.dev],
                |r| r.get(0),
            )?;
            if o.seq != last + 1 {
                continue; // known already, or a gap: the next sync brings it again in order
            }
            let v = o.value.to_string();
            tx.execute(
                "INSERT INTO ops VALUES(?1,?2,?3,?4,?5,?6)",
                params![o.dev, o.seq, o.hlc, o.item, o.field, v],
            )?;
            // The later change wins. The device id settles a tie, the same way everywhere.
            let won = tx.execute(
                "INSERT INTO fields VALUES(?1,?2,?3,?4,?5) ON CONFLICT(item,field) DO UPDATE SET hlc=?3, dev=?4, value=?5
                 WHERE (?3, ?4) > (hlc, dev)",
                params![o.item, o.field, o.hlc, o.dev, v],
            )?;
            if won > 0 && matches!(o.field.as_str(), "text" | "title" | "note" | "read") {
                tx.execute(
                    "DELETE FROM words WHERE item=?1 AND field=?2",
                    params![o.item, o.field],
                )?;
                if let Some(s) = o.value.as_str() {
                    tx.execute(
                        "INSERT INTO words VALUES(?1,?2,?3)",
                        params![o.item, o.field, s],
                    )?;
                }
            }
            new += 1;
        }
        tx.commit()?;
        Ok(new)
    }

    pub fn have(&self) -> Result<Have> {
        let db = self.lock();
        let mut q = db.prepare("SELECT dev, MAX(seq) FROM ops GROUP BY dev")?;
        let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Up to `max` changes that a device with `have` is missing, each list in order.
    pub fn missing(&self, have: &Have, max: usize) -> Result<Vec<Op>> {
        let mut out = Vec::new();
        for (dev, last) in self.have()? {
            let from = have.get(&dev).copied().unwrap_or(0);
            if from >= last || out.len() >= max {
                continue;
            }
            let db = self.lock();
            let mut q = db.prepare_cached(
                "SELECT dev,seq,hlc,item,field,value FROM ops WHERE dev=?1 AND seq>?2 ORDER BY seq LIMIT ?3",
            )?;
            let rows = q.query_map(params![dev, from, (max - out.len()) as i64], |r| {
                Ok((
                    r.get(0)?,
                    r.get(1)?,
                    r.get(2)?,
                    r.get(3)?,
                    r.get(4)?,
                    r.get::<_, String>(5)?,
                ))
            })?;
            for r in rows {
                let (dev, seq, hlc, item, field, v) = r?;
                out.push(Op {
                    dev,
                    seq,
                    hlc,
                    item,
                    field,
                    value: serde_json::from_str(&v)?,
                });
            }
        }
        Ok(out)
    }

    pub fn get(&self, item: &str, field: &str) -> Result<Option<Value>> {
        let v: Option<String> = self
            .lock()
            .query_row(
                "SELECT value FROM fields WHERE item=?1 AND field=?2",
                [item, field],
                |r| r.get(0),
            )
            .optional()?;
        Ok(v.map(|v| serde_json::from_str(&v)).transpose()?)
    }

    /// Everything as text, to compare two devices in tests.
    pub fn picture(&self) -> Result<String> {
        let db = self.lock();
        let mut q =
            db.prepare("SELECT item||'.'||field||'='||value FROM fields ORDER BY item, field")?;
        let rows = q.query_map([], |r| r.get::<_, String>(0))?;
        Ok(rows.collect::<rusqlite::Result<Vec<_>>>()?.join("\n"))
    }

    /// Finds things by the start of words, best first. Removed things stay out.
    pub fn find(&self, text: &str, max: usize) -> Result<Vec<String>> {
        let query = text
            .split_whitespace()
            .map(|w| format!("\"{}\"*", w.replace('"', "\"\"")))
            .collect::<Vec<_>>()
            .join(" ");
        if query.is_empty() {
            return Ok(vec![]);
        }
        let db = self.lock();
        let mut q = db.prepare(
            "SELECT item FROM words WHERE words MATCH ?1 AND NOT EXISTS
               (SELECT 1 FROM fields f WHERE f.item=words.item AND f.field='removed' AND f.value<>'null')
             ORDER BY rank LIMIT ?2",
        )?;
        let rows = q.query_map(params![query, max as i64], |r| r.get::<_, String>(0))?;
        let mut out: Vec<String> = vec![];
        for r in rows {
            let r = r?;
            if !out.contains(&r) {
                out.push(r);
            }
        }
        Ok(out)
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
        Ok(self.lock().query_row(
            "SELECT EXISTS(SELECT 1 FROM ops WHERE item=?1 AND field='name')
                AND NOT EXISTS(SELECT 1 FROM ops WHERE item=?1 AND field='gone' AND value='true')",
            [&item],
            |r| r.get(0),
        )?)
    }
}
