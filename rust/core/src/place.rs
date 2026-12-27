//! A phone whose yfme was deleted and installed again stays the device it was.
//!
//! Its id cannot stay: changes are numbered per device, and the ones made after the last copy may be known elsewhere already, so a
//! second device with the same id would write other changes under the same numbers. So the new yfme has an id of its own and takes
//! the place of the old one. The copy (`backup.rs`) holds who wrote it, with its key. With that key the old id signs its place over,
//! and the other devices take the new one in without pairing.
//!
//! In the log it is one field, `next` of `device:<old>`. A device that has it is shown nowhere and asked for nothing. When it speaks
//! once more, it was not deleted after all, and the field goes: then both are there.
use crate::engine::Engine;
use crate::log::Log;
use crate::{hex, unhex, CoreError, Result};
use iroh::{PublicKey, SecretKey, Signature};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::str::FromStr;

/// Longer rows of places are nobody's.
const MOST: usize = 200;

/// One id gives its place to the next.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Handing {
    pub was: String,
    pub now: String,
    pub sig: String,
}

impl Handing {
    fn words(was: &str, now: &str) -> Vec<u8> {
        format!("yfme/1/place/{was}/{now}").into_bytes()
    }

    pub fn sign(key: &SecretKey, now: &str) -> Handing {
        let was = key.public().to_string();
        let sig = hex(&key.sign(&Self::words(&was, now)).to_bytes());
        Handing {
            was,
            now: now.into(),
            sig,
        }
    }

    fn holds(&self) -> bool {
        let sig = unhex(&self.sig).and_then(|s| <[u8; Signature::LENGTH]>::try_from(s).ok());
        match (PublicKey::from_str(&self.was), sig) {
            (Ok(k), Some(s)) => k
                .verify(&Self::words(&self.was, &self.now), &Signature::from_bytes(&s))
                .is_ok(),
            _ => false,
        }
    }
}

/// Who wrote a copy, so that whoever brings it back can go on as the same device.
#[derive(Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Who {
    pub id: String,
    pub key: String,
    pub kind: String,
    /// Names the phone itself, not the install: made from the key in its safe, which outlives yfme on an iPhone. Empty where there is none.
    pub phone: String,
    /// The places that were handed over before, oldest first.
    pub places: Vec<Handing>,
    /// Where the other devices were found last.
    pub ways: Value,
    /// How the person set this device up.
    pub settings: Map<String, Value>,
}

impl std::fmt::Debug for Who {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "Who({})", self.kind)
    }
}

/// Settings that come along. Not those that speak of this one install: where files lie, what was downloaded, what was said.
const ALONG: &[&str] = &[
    "look",
    "maps",
    "text_size",
    "haptics",
    "save_video",
    "words",
    "away",
    "relay",
    "clip_watch",
    "big_on_wifi",
    "pause_low_battery",
    "background",
    "blur",
    "tray_hint",
    "codes_to_pc",
    "bubble",
    "big_from",
    "low_battery",
    "video_size",
    "sound_only",
    "save_captions",
    "searches",
    "first_done",
];

/// Whether the last of a row of handings may come in, and what to write down then. A device that the person removed gives its place
/// to nobody, and neither does one that gave it away already.
pub fn accept(log: &Log, them: &str, row: &[Handing]) -> Result<Vec<(String, String, Value)>> {
    let no = Err(CoreError::Refused("place"));
    let linked = row.windows(2).all(|w| w[0].now == w[1].was);
    if row.is_empty() || row.len() > MOST || !linked || row[row.len() - 1].now != them {
        return no;
    }
    if log.is_gone(them)? || !row.iter().all(Handing::holds) {
        return no;
    }
    let mut known = false;
    let mut set = vec![];
    for h in row {
        if log.is_gone(&h.was)? {
            return no;
        }
        match log.next_of(&h.was)? {
            Some(n) if n != h.now => return no,
            Some(_) => {}
            None => set.push((format!("device:{}", h.was), "next".into(), json!(h.now))),
        }
        known |= log.trusts(&h.was)?;
    }
    if known {
        Ok(set)
    } else {
        no
    }
}

impl Engine {
    /// For the head of a copy.
    pub(crate) fn who(&self) -> Who {
        let here = self.settings.all(&self.log);
        Who {
            id: self.log.me.clone(),
            key: hex(&self.node.key().to_bytes()),
            kind: self.node.kind().into(),
            phone: self.phone.clone(),
            places: self.node.places(),
            ways: self.log.local("addrs").ok().flatten().unwrap_or(Value::Null),
            settings: ALONG
                .iter()
                .filter_map(|k| here.get(*k).map(|v| (k.to_string(), v.clone())))
                .collect(),
        }
    }

    /// The device that wrote a copy, when this is one of the same kind and can go on as it, and whether it is sure that it is the
    /// same one: a new phone brings the chat of the old one back too, and the old one may go on. A copy that an earlier yfme wrote
    /// says only how the device was called.
    pub(crate) fn once(&self, who: Option<&Who>, name: &str) -> Result<Option<(String, bool)>> {
        let kind = self.node.kind();
        let free = |id: &str| -> Result<bool> {
            Ok(id != self.log.me && self.log.trusts(id)? && self.log.next_of(id)?.is_none())
        };
        if let Some(w) = who.filter(|w| !w.id.is_empty()) {
            let sure = !w.phone.is_empty() && w.phone == self.phone;
            return Ok((w.kind == kind && free(&w.id)?).then(|| (w.id.clone(), sure)));
        }
        let mut same = vec![];
        for (id, f) in self.log.items("device")? {
            let is = |k: &str, v: &str| f.get(k).and_then(Value::as_str) == Some(v);
            if is("kind", kind) && is("name", name) && free(&id)? {
                same.push(id);
            }
        }
        Ok(same.pop().filter(|_| same.is_empty()).map(|id| (id, false)))
    }

    /// This device goes on as `old`: with its name and how it was set up, and what it made counts as made here.
    pub(crate) fn take_place(&self, old: &str, who: Option<&Who>) -> Result<()> {
        let me = format!("device:{}", self.log.me);
        let was = self.log.fields(&format!("device:{old}"))?;
        let mut set: Vec<(String, String, Value)> = was
            .iter()
            .filter(|(k, _)| !matches!(k.as_str(), "gone" | "next" | "watches" | "checked"))
            .map(|(k, v)| (me.clone(), k.clone(), v.clone()))
            .collect();
        set.push((format!("device:{old}"), "next".into(), json!(self.log.me)));
        if let Some(w) = who {
            let key = unhex(&w.key).and_then(|k| <[u8; 32]>::try_from(k).ok());
            if let Some(key) = key.map(|k| SecretKey::from_bytes(&k)) {
                let mut row = w.places.clone();
                row.push(Handing::sign(&key, &self.log.me));
                if key.public().to_string() == old && row.iter().all(Handing::holds) {
                    self.node.take_places(row, &w.ways)?;
                }
            }
            for (k, v) in w.settings.iter().filter(|(k, _)| ALONG.contains(&k.as_str())) {
                self.settings.set(&self.log, k, v.clone())?;
            }
        }
        self.log.set_all(&set)?;
        if let Some(n) = was.get("name").and_then(Value::as_str) {
            self.node.set_name(n);
        }
        self.lists();
        self.node.connect_all();
        self.node.nudge();
        Ok(())
    }

    /// Before a phone could go on as the one it was, bringing a chat back left the old one on the list, to be kept or removed. Where
    /// it is plain which one that was, nobody has to say so.
    pub(crate) fn tidy_places(&self) -> Result<()> {
        let old: Vec<String> =
            serde_json::from_value(self.settings.get(&self.log, "old_devices")).unwrap_or_default();
        let phone = matches!(self.node.kind(), "android" | "iphone" | "ipad");
        if !phone || old.is_empty() || self.log.local("tidy_places")?.is_some() {
            return Ok(());
        }
        self.log.set_local("tidy_places", &json!(true))?;
        let found = self.once(None, &self.node.name())?;
        let Some((once, _)) = found.filter(|(o, _)| old.contains(o)) else {
            return Ok(());
        };
        self.take_place(&once, None)?;
        self.not_asked(&once)
    }

    /// The person need not say any more whether they still have this one.
    pub(crate) fn not_asked(&self, id: &str) -> Result<()> {
        let mut old: Vec<String> =
            serde_json::from_value(self.settings.get(&self.log, "old_devices")).unwrap_or_default();
        if old.iter().any(|o| o == id) {
            old.retain(|o| o != id);
            self.settings.set(&self.log, "old_devices", json!(old))?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_place_is_given_only_by_who_had_it() {
        let keys: Vec<SecretKey> = (1..5u8).map(|n| SecretKey::from_bytes(&[n; 32])).collect();
        let id = |n: usize| keys[n].public().to_string();
        let d = tempfile::tempdir().unwrap();
        let log = Log::open(&d.path().join("log.db"), "me").unwrap();
        log.add_device(&id(0), "Phone").unwrap();
        let (a, b) = (Handing::sign(&keys[0], &id(1)), Handing::sign(&keys[1], &id(2)));
        assert_eq!(accept(&log, &id(1), std::slice::from_ref(&a)).unwrap().len(), 1);
        assert_eq!(accept(&log, &id(2), &[a.clone(), b.clone()]).unwrap().len(), 2);
        // Somebody else, a gap, a wrong hand, nothing at all, nobody we know.
        assert!(accept(&log, &id(3), std::slice::from_ref(&a)).is_err());
        assert!(accept(&log, &id(2), std::slice::from_ref(&b)).is_err());
        let forged = Handing {
            sig: Handing::sign(&keys[3], &id(1)).sig,
            ..a.clone()
        };
        assert!(accept(&log, &id(1), &[forged]).is_err());
        assert!(accept(&log, &id(1), &[]).is_err());
        // It has it already, and nobody else gets it after that.
        log.set(&format!("device:{}", id(0)), "next", json!(id(1)))
            .unwrap();
        assert_eq!(accept(&log, &id(1), std::slice::from_ref(&a)).unwrap(), []);
        assert!(accept(&log, &id(3), &[Handing::sign(&keys[0], &id(3))]).is_err());
        // Removed is removed.
        log.remove_device(&id(0)).unwrap();
        assert!(accept(&log, &id(1), &[a]).is_err());
    }
}
