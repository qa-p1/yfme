//! When reminders are due, what rings where, what is still to do, and one old thing a day.
use crate::engine::Engine;
use crate::log::DAY;
use crate::thing::{truthy, Remind, Thing};
use crate::time::{civil, days_from_civil, month_days, weekday, Zone};
use crate::Result;
use rusqlite::params;
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// The other devices ring this much later, if nobody answered.
const LATER: u64 = 60_000;
/// iPhones take 64 planned notifications. The rest is planned when yfme opens.
const PLAN: usize = 50;
/// The same old thing does not come back for this many days.
const REST: i64 = 60;

fn moved(first: u64, every: &str, n: i64, z: &Zone) -> Option<u64> {
    let local = z.local(first);
    let (day, clock) = (local.div_euclid(DAY as i64), local.rem_euclid(DAY as i64));
    let months = |m: i64| {
        let (y, mo, d) = civil(day);
        let all = y * 12 + mo as i64 - 1 + m;
        let (y, mo) = (all.div_euclid(12), all.rem_euclid(12) + 1);
        // The 31st is the last day of a shorter month.
        days_from_civil(y, mo, (d as i64).min(month_days(y, mo)))
    };
    let to = match every {
        "day" => day + n,
        "week" => day + 7 * n,
        "month" => months(n),
        "year" => months(12 * n),
        "weekdays" => {
            // Counted in working days from the first one.
            let start = match weekday(day) {
                w @ 5..=6 => day + 7 - w,
                _ => day,
            };
            let w = weekday(start) + n;
            start - weekday(start) + w.div_euclid(5) * 7 + w.rem_euclid(5)
        }
        _ => return None,
    };
    Some(z.utc(to * DAY as i64 + clock))
}

/// The first time after `now` that it rings. `None` when it has no time, or when it was once and is over.
pub fn next(r: &Remind, now: u64, z: &Zone) -> Option<u64> {
    let first = r.at?;
    let Some(every) = r.every.as_deref() else {
        return (first > now).then_some(first);
    };
    let step = match every {
        "day" => DAY,
        "weekdays" => DAY * 7 / 5,
        "week" => 7 * DAY,
        "month" => 31 * DAY,
        "year" => 366 * DAY,
        _ => return (first > now).then_some(first),
    };
    let mut n = (now.saturating_sub(first) / step).saturating_sub(2) as i64;
    loop {
        let t = moved(first, every, n, z)?;
        if t > now {
            return Some(t);
        }
        n += 1;
    }
}

/// The last time up to `now` that it rang.
pub fn last(r: &Remind, now: u64, z: &Zone) -> Option<u64> {
    let first = r.at?;
    if first > now {
        return None;
    }
    let Some(every) = r.every.as_deref() else {
        return Some(first);
    };
    let next = next(r, now, z)?;
    let mut best = first;
    let mut n = 0i64.max(((next - first) / (366 * DAY)) as i64 - 2);
    let near = (now.saturating_sub(first)
        / match every {
            "day" => DAY,
            "weekdays" => DAY * 7 / 5,
            "week" => 7 * DAY,
            "month" => 31 * DAY,
            _ => 366 * DAY,
        })
    .saturating_sub(2) as i64;
    n = n.max(near);
    while let Some(t) = moved(first, every, n, z) {
        if t > now {
            break;
        }
        best = best.max(t);
        n += 1;
    }
    Some(best)
}

/// The time that waits for an answer now or next. A repeat that was missed for a week is due once.
pub fn due(t: &Thing, now: u64, z: &Zone) -> Option<u64> {
    let r = remind_of(t)?;
    if let Some(l) = t.f.get("remind_later").and_then(Value::as_u64) {
        return Some(l);
    }
    let done = t.f.get("remind_done");
    let until = done.and_then(Value::as_u64).unwrap_or(0);
    if r.every.is_none() {
        return if truthy(done) { None } else { r.at };
    }
    match last(&r, now, z) {
        Some(l) if l > until && l >= r.at? => Some(l),
        _ => next(&r, now.max(until), z),
    }
}

pub fn remind_of(t: &Thing) -> Option<Remind> {
    t.f.get("remind")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
}

/// What a reminder is called: its own words, else the thing's.
fn called(t: &Thing, r: &Remind) -> String {
    if r.text.trim().is_empty() {
        t.name()
    } else {
        r.text.trim().to_string()
    }
}

impl Engine {
    fn zone(&self) -> Zone {
        self.habits.read().unwrap_or_else(|e| e.into_inner()).1.clone()
    }

    fn marked(&self, mark: &str) -> Result<Vec<Thing>> {
        let ids: Vec<String> = {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT m.item FROM marks m JOIN things t ON t.id=m.item WHERE m.mark=?1 AND t.removed=0 AND t.hidden=0
                   AND (t.to_ IS NULL OR t.to_=?2 OR t.by=?2)",
            )?;
            let rows = q.query_map([mark, self.log.me.as_str()], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        Ok(ids
            .iter()
            .filter_map(|i| self.log.thing(i).ok().flatten())
            .collect())
    }

    /// What this device has to ring by itself: times, places, and what waits until someone sits down here.
    pub fn plan(&self) -> Result<Value> {
        let (now, z) = (self.log.now(), self.zone());
        let using = self.log.local("using")?;
        let mine = using.is_none_or(|u| {
            u["device"] == json!(self.log.me)
                || now.saturating_sub(u["at"].as_u64().unwrap_or(0)) > 12 * 3_600_000
        });
        let wait = if mine { 0 } else { LATER };
        let (mut rings, mut places, mut on) = (vec![], vec![], vec![]);
        // The person said that this device stays quiet.
        if self.log.get(&format!("device:{}", self.log.me), "wants/rings")? == Some(json!(false)) {
            return Ok(json!({ "rings": rings, "places": places, "on": on }));
        }
        for t in self.marked("remind")? {
            let Some(r) = remind_of(&t) else { continue };
            let one = |at: u64| {
                json!({ "thing": t.id, "at": at, "ring": at + wait, "title": called(&t, &r), "every": r.every, "kind": t.kind,
                        "text": if r.text.trim().is_empty() || r.text.trim() == t.name() { String::new() } else { t.name() } })
            };
            if let Some(p) = &r.place {
                places.push(json!({ "thing": t.id, "place": p, "title": called(&t, &r) }));
            } else if let Some(d) = &r.on {
                if *d == self.log.me && r.at.is_none_or(|a| a <= now) {
                    on.push(json!({ "thing": t.id, "title": called(&t, &r) }));
                }
            } else if let Some(first) = due(&t, now, &z) {
                rings.push(one(first));
                let mut at = first;
                for _ in 0..6 {
                    match r.every.as_ref().and_then(|_| next(&r, at.max(now), &z)) {
                        Some(n) => {
                            rings.push(one(n));
                            at = n;
                        }
                        None => break,
                    }
                }
            }
        }
        rings.sort_by_key(|r| r["at"].as_u64());
        rings.truncate(PLAN);
        Ok(json!({ "rings": rings, "places": places, "on": on }))
    }

    /// The page Remember: what is coming, what is to do, what is for later.
    pub fn reminders(&self) -> Result<Value> {
        let (now, z) = (self.log.now(), self.zone());
        let (mut coming, mut todo) = (vec![], vec![]);
        for t in self.marked("reminded")? {
            let Some(r) = remind_of(&t) else { continue };
            let done = truthy(t.f.get("remind_done"));
            let title = called(&t, &r);
            if r.at.is_none() && r.place.is_none() && r.on.is_none() {
                todo.push(json!({ "thing": t.id, "line": null, "text": title, "done": done, "at": t.at }));
                continue;
            }
            let at = due(&t, now, &z);
            if done && r.every.is_none() {
                continue;
            }
            coming.push(json!({ "thing": t, "title": title, "at": at, "place": r.place, "on": r.on, "every": r.every, "why": "remind" }));
        }
        // Tickets and bookings say when they are themselves.
        let today = z.local(now).div_euclid(DAY as i64);
        for t in self
            .marked("fact/seat")?
            .into_iter()
            .chain(self.marked("fact/train")?)
        {
            if t.f.contains_key("remind") || coming.iter().any(|c: &Value| c["thing"]["id"] == json!(t.id)) {
                continue;
            }
            let get = |f: &str| {
                t.f.get("facts")
                    .and_then(Value::as_array)
                    .and_then(|a| a.iter().find(|x| x["f"] == f))
                    .and_then(|x| x["v"].as_str())
                    .map(str::to_string)
            };
            let Some(at) = get("date").and_then(|d| moment(&d, &z)) else {
                continue;
            };
            if z.local(at).div_euclid(DAY as i64) >= today {
                coming.push(json!({ "thing": t, "title": t.name(), "at": at, "place": null, "on": null, "every": null, "why": "found", "seat": get("seat") }));
            }
        }
        coming.sort_by_key(|c| c["at"].as_u64().unwrap_or(u64::MAX));
        // Lists that the person marked as things to do.
        let lists: Vec<String> = {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT id FROM things WHERE kind='list' AND removed=0 AND hidden=0 AND opens<=?1
                   AND EXISTS(SELECT 1 FROM fields f WHERE f.item=id AND f.field='todo' AND f.value NOT IN ('null','false'))
                   ORDER BY at DESC LIMIT 40",
            )?;
            let rows = q.query_map([now], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for id in lists {
            let Some(t) = self.log.thing(&id)? else { continue };
            let lines = list_lines(&t);
            if lines.iter().any(|l| !l.2) {
                for (key, text, done) in lines {
                    todo.push(json!({ "thing": id, "line": key, "text": text, "done": done, "at": t.at, "list": t.name() }));
                }
            }
        }
        todo.sort_by_key(|t| {
            (
                t["line"].is_string(),
                !t["done"].as_bool().unwrap_or(false),
                t["at"].as_u64().map(|a| u64::MAX - a),
            )
        });
        let later: Vec<Value> = {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT id, opens FROM things WHERE opens>0 AND opens>?1 AND removed=0 AND hidden=0 ORDER BY opens",
            )?;
            // Only that it is there, and when it opens. Not a word of it.
            let rows = q.query_map([now], |r| {
                Ok(json!({ "thing": r.get::<_, String>(0)?, "opens": r.get::<_, u64>(1)? }))
            })?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        Ok(json!({ "coming": coming, "todo": todo, "later": later }))
    }

    /// One old thing for today, the same on every device.
    pub fn old_thing(&self) -> Result<Value> {
        let (now, z) = (self.log.now(), self.zone());
        let today = z.local(now).div_euclid(DAY as i64);
        let (y, m, d) = civil(today);
        let start = |y: i64| {
            z.utc(days_from_civil(y, m as i64, (d as i64).min(month_days(y, m as i64))) * DAY as i64)
        };
        let mut picks: Vec<(&str, Vec<String>)> = vec![];
        {
            let db = self.log.lock();
            const PLAIN: &str =
                "removed=0 AND hidden=0 AND opens<=?1 AND kind NOT IN ('clip','','sum','event')";
            let mut same = vec![];
            for back in 1..=15 {
                let from = start(y - back);
                let mut q = db.prepare_cached(&format!(
                    "SELECT id FROM things WHERE {PLAIN} AND at>=?2 AND at<?3"
                ))?;
                let rows = q.query_map(params![now, from, from + DAY], |r| r.get::<_, String>(0))?;
                for r in rows {
                    same.push(r?);
                }
            }
            picks.push(("day", same));
            for (why, sql) in [
                ("never", format!("SELECT id FROM things WHERE {PLAIN} AND at<?2 AND opened=0 AND kind IN ('reel','link','video','note') LIMIT 3000")),
                ("pinned", format!("SELECT id FROM things WHERE {PLAIN} AND at<?2 AND pinned=1 LIMIT 3000")),
            ] {
                let far = if why == "pinned" { 90 } else { 30 };
                let mut q = db.prepare_cached(&sql)?;
                let rows = q.query_map(params![now, now.saturating_sub(far * DAY)], |r| r.get::<_, String>(0))?;
                picks.push((why, rows.collect::<rusqlite::Result<_>>()?));
            }
        }
        for (why, ids) in picks {
            let mut best: Option<([u8; 32], Thing)> = None;
            for id in ids {
                let Some(t) = self.log.thing(&id)? else { continue };
                let shown = t.f.get("old_day").and_then(Value::as_i64).unwrap_or(i64::MIN / 2);
                if t.yes("quiet") || (shown != today && today - shown < REST) {
                    continue;
                }
                // The one of today stays the one of today.
                let mut h = *blake3::hash(format!("{today}{id}").as_bytes()).as_bytes();
                if shown == today {
                    h = [0; 32];
                }
                if best.as_ref().is_none_or(|b| h < b.0) {
                    best = Some((h, t));
                }
            }
            if let Some((_, t)) = best {
                if t.f.get("old_day").and_then(Value::as_i64) != Some(today) {
                    self.log.set(&t.id, "old_day", json!(today))?;
                }
                let years = y - civil(z.local(t.at).div_euclid(DAY as i64)).0;
                return Ok(json!({ "thing": self.thing(&t.id)?, "why": why, "years": years }));
            }
        }
        Ok(json!({ "thing": null }))
    }
}

/// A day, or a day and a time, as facts have them, as a moment.
pub fn moment(date: &str, z: &Zone) -> Option<u64> {
    let (d, t) = date.split_once(['T', ' ']).unwrap_or((date, "09:00"));
    let p: Vec<i64> = d.split('-').filter_map(|x| x.parse().ok()).collect();
    let [y, m, d] = p[..] else { return None };
    let (h, mi) = t.split_once(':')?;
    let clock = h.parse::<i64>().ok()? * 60 + mi.get(..2)?.parse::<i64>().ok()?;
    Some(z.utc(days_from_civil(y, m, d) * DAY as i64 + clock * 60_000))
}

/// The name of a line's tick: made from its words, so a tick stays when lines move. `test/fixtures/ticks.json`
/// holds the cases both languages follow.
pub fn ticks(text: &str) -> Vec<(String, String)> {
    let mut seen: BTreeMap<u32, u32> = BTreeMap::new();
    text.lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .map(|l| {
            let mut h: u32 = 0x811c_9dc5;
            for b in l.bytes() {
                h = (h ^ b as u32).wrapping_mul(0x0100_0193);
            }
            let n = seen.entry(h).or_insert(0);
            *n += 1;
            (
                if *n == 1 {
                    format!("tick/{h:08x}")
                } else {
                    format!("tick/{h:08x}~{n}")
                },
                l.to_string(),
            )
        })
        .collect()
}

fn list_lines(t: &Thing) -> Vec<(String, String, bool)> {
    ticks(t.text("text"))
        .into_iter()
        .map(|(k, l)| (k.clone(), l, t.yes(&k)))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(z: &Zone, y: i64, m: i64, d: i64, h: i64, mi: i64) -> u64 {
        z.utc(days_from_civil(y, m, d) * DAY as i64 + (h * 60 + mi) * 60_000)
    }
    fn every(at: u64, e: &str) -> Remind {
        Remind {
            at: Some(at),
            every: Some(e.into()),
            ..Default::default()
        }
    }

    #[test]
    fn repeats_keep_their_time_on_the_clock() {
        // Berlin, the clocks go forward on 29 March 2026 at 1:00 UTC.
        let spring = (days_from_civil(2026, 3, 29) as u64) * DAY + 3_600_000;
        let z = Zone(vec![(0, 60), (spring, 120)]);
        let r = every(at(&z, 2026, 3, 27, 9, 30), "day");
        let mut t = r.at.unwrap();
        for d in 28..=31 {
            t = next(&r, t, &z).unwrap();
            assert_eq!(t, at(&z, 2026, 3, d, 9, 30));
        }
        // The 31st in short months, and back to the 31st.
        let z = Zone::fixed(330);
        let r = every(at(&z, 2026, 1, 31, 8, 0), "month");
        let mut t = r.at.unwrap();
        for (m, d) in [(2, 28), (3, 31), (4, 30), (5, 31)] {
            t = next(&r, t, &z).unwrap();
            assert_eq!(t, at(&z, 2026, m, d, 8, 0));
        }
        let r = every(at(&z, 2024, 2, 29, 8, 0), "year");
        assert_eq!(
            next(&r, at(&z, 2025, 1, 1, 0, 0), &z),
            Some(at(&z, 2025, 2, 28, 8, 0))
        );
        assert_eq!(
            next(&r, at(&z, 2027, 12, 1, 0, 0), &z),
            Some(at(&z, 2028, 2, 29, 8, 0))
        );
        // Friday, then Monday.
        let r = every(at(&z, 2026, 3, 12, 7, 0), "weekdays");
        let f = next(&r, r.at.unwrap(), &z).unwrap();
        assert_eq!(f, at(&z, 2026, 3, 13, 7, 0));
        assert_eq!(next(&r, f, &z), Some(at(&z, 2026, 3, 16, 7, 0)));
        // Many years later it is still quick and right.
        assert_eq!(
            next(&r, at(&z, 2046, 3, 16, 7, 0), &z),
            Some(at(&z, 2046, 3, 19, 7, 0))
        );
    }

    #[test]
    fn a_missed_week_is_due_once() {
        let z = Zone::fixed(0);
        let first = at(&z, 2026, 3, 1, 9, 0);
        let mut t = Thing::default();
        t.f.insert(
            "remind".into(),
            json!({ "at": first, "every": "day", "text": "Water" }),
        );
        let now = at(&z, 2026, 3, 9, 12, 0);
        assert_eq!(due(&t, now, &z), Some(at(&z, 2026, 3, 9, 9, 0)));
        t.f.insert("remind_done".into(), json!(now));
        assert_eq!(due(&t, now, &z), Some(at(&z, 2026, 3, 10, 9, 0)));
        // In 10 minutes, said for one time only.
        t.f.insert("remind_later".into(), json!(now + 600_000));
        assert_eq!(due(&t, now, &z), Some(now + 600_000));
        // Once is once.
        let mut o = Thing::default();
        o.f.insert("remind".into(), json!({ "at": first, "text": "x" }));
        assert_eq!(due(&o, now, &z), Some(first));
        o.f.insert("remind_done".into(), json!(now));
        assert_eq!(due(&o, now, &z), None);
        assert_eq!(last(&every(first, "month"), now, &z), Some(first));
        assert_eq!(moment("2026-03-13T16:12", &z), Some(at(&z, 2026, 3, 13, 16, 12)));
        assert_eq!(moment("2026-03-13", &z), Some(at(&z, 2026, 3, 13, 9, 0)));
    }

    #[test]
    fn ticks_follow_their_line() {
        let t = ticks("Tomatoes\n\nBasil\nTomatoes");
        assert_eq!(t[0].0, format!("{}", t[2].0.trim_end_matches("~2")));
        assert_eq!((t[1].1.as_str(), t.len()), ("Basil", 3));
        assert_eq!(ticks("Basil")[0].0, t[1].0);
        assert_eq!(ticks("a")[0].0, "tick/e40c292c");
    }
}
