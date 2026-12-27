//! Reading and understanding, all of it on the person's devices. One device reads a thing once and all get
//! the result. One job at a time, and none while something plays or the battery is low.
mod common;
pub mod halve;
pub mod meaning;
pub mod models;
pub mod quick;
pub mod speech;
pub mod translate;
pub mod words;

use crate::engine::{phone, Engine};
use crate::facts::{self, Fact};
use crate::log::DAY;
use crate::node::{b64, unb64, Msg};
use crate::pdf_tools::{self, Words};
use crate::thing::{ext_of, FileRef, Hit, Query, Thing};
use crate::{held, hidden, image_tools, link, CoreError, Result};
use meaning::{ahead, chunks, own, pack, stands_out, unpack, Eye, Meaning, Shelf};
use models::Models;
use rusqlite::params;
use serde_json::{json, Map, Value};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Notify;

/// How long a device may take before another one takes the job over.
const HOLD: u64 = 15 * 60_000;
/// The device that dropped it goes first. The others wait this long.
const FIRST: u64 = 2 * 60_000;
/// Longer sound than this leaves a phone, unless it is charging.
const LONG: u64 = 3 * 60_000;

/// What goes through the things of the chat.
const WORK: &[&str] = &["words", "speech", "meaning", "picture"];
/// What a person switches on and off. `ear` is the better model for `speech`.
pub const ALL: &[&str] = &["words", "speech", "ear", "meaning", "picture"];

#[derive(Default)]
struct Kept {
    meaning: Option<Arc<Meaning>>,
    say: Option<Arc<Eye>>,
    see: Option<Arc<Eye>>,
    ear: Option<Arc<speech::Ear>>,
    used: Option<Instant>,
}

pub struct Jobs {
    pub models: Arc<Models>,
    wake: Notify,
    kept: Mutex<Kept>,
    shelves: Mutex<HashMap<String, Arc<Shelf>>>,
    /// What is being worked on, and what is being downloaded.
    now: Mutex<Option<(String, String)>>,
    getting: Mutex<HashMap<String, Arc<AtomicBool>>>,
    failed: Mutex<HashMap<String, String>>,
    /// Things that failed here since yfme started. They are not tried again and again.
    given_up: Mutex<HashSet<(String, String)>>,
    pub playing: AtomicBool,
    stop: Arc<AtomicBool>,
}

fn heavy(job: &str) -> bool {
    matches!(job, "speech" | "picture" | "meaning")
}

impl Jobs {
    pub fn new(dir: PathBuf) -> Jobs {
        Jobs {
            models: Arc::new(Models::new(dir)),
            wake: Notify::new(),
            kept: Mutex::default(),
            shelves: Mutex::default(),
            now: Mutex::default(),
            getting: Mutex::default(),
            failed: Mutex::default(),
            given_up: Mutex::default(),
            playing: AtomicBool::new(false),
            stop: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn poke(&self) {
        self.wake.notify_one();
    }

    /// A thing has another file now: what failed before may work.
    pub fn again(&self, id: &str) {
        held(&self.given_up).retain(|(_, i)| i != id);
        self.poke();
    }

    pub fn stop(&self) {
        self.stop.store(true, Ordering::SeqCst);
        for s in held(&self.getting).values() {
            s.store(true, Ordering::SeqCst);
        }
    }

    /// The vectors changed: the next search reads them again.
    fn stale(&self, kind: &str) {
        held(&self.shelves).remove(kind);
    }

    fn is_on(&self, core: &Engine, job: &str) -> bool {
        core.settings.on(&core.log, job) && (job == "words" || self.models.has(job))
    }

    /// For the screens: what is on, what it needs, what goes on.
    pub fn state(&self, core: &Engine) -> Value {
        let mut out = Map::new();
        let now = held(&self.now).clone();
        for j in ALL {
            let s = self.models.size(j);
            out.insert(
                j.to_string(),
                json!({
                    "on": core.settings.on(&core.log, j), "size": s.all, "here": s.here, "getting": held(&self.getting).contains_key(*j),
                    "busy": now.as_ref().is_some_and(|n| n.0 == *j), "problem": held(&self.failed).get(*j),
                }),
            );
        }
        for (n, _) in held(&self.getting)
            .iter()
            .filter(|(n, _)| n.starts_with("translate:"))
        {
            let s = self.models.size(n);
            out.insert(
                n.clone(),
                json!({ "on": true, "size": s.all, "here": s.here, "getting": true, "busy": false }),
            );
        }
        Value::Object(out)
    }

    pub fn busy(&self) -> bool {
        !held(&self.getting).is_empty()
    }

    /// Switches a feature on, which first gets its model, or off, which lets the model go.
    pub async fn switch(&self, core: &Engine, job: &str, on: bool) -> Result<()> {
        if !ALL.contains(&job) && !job.starts_with("translate:") {
            return Err(CoreError::NotSupported("job"));
        }
        if !on {
            if let Some(s) = held(&self.getting).remove(job) {
                s.store(true, Ordering::SeqCst);
            }
            if ALL.contains(&job) {
                core.settings.set(&core.log, job, json!(false))?;
            }
            *held(&self.kept) = Kept::default();
            if job != "words" {
                self.models.remove(job)?;
            }
            if job == "speech" {
                // Nobody hears with it then, and it is large.
                if let Some(s) = held(&self.getting).remove("ear") {
                    s.store(true, Ordering::SeqCst);
                }
                core.settings.set(&core.log, "ear", json!(false))?;
                self.models.remove("ear")?;
            }
            core.refresh();
            return Ok(());
        }
        if matches!(job, "speech" | "ear") && !speech::can_hear() {
            return Err(CoreError::NotSupported("processor"));
        }
        if ALL.contains(&job) {
            core.settings.set(&core.log, job, json!(true))?;
        }
        if job != "words" && !self.models.has(job) {
            let stop = Arc::new(AtomicBool::new(false));
            if held(&self.getting).insert(job.into(), stop.clone()).is_some() {
                return Ok(());
            }
            held(&self.failed).remove(job);
            core.refresh();
            let (c, j, m) = (core.clone(), job.to_string(), self.models.clone());
            tokio::spawn(async move {
                let mut wait = Duration::from_secs(2);
                loop {
                    match m.get(&j, &stop).await {
                        Ok(()) => break,
                        Err(e)
                            if stop.load(Ordering::SeqCst)
                                || matches!(e, CoreError::Damaged)
                                || e.code() == "disk_full" =>
                        {
                            if !stop.load(Ordering::SeqCst) {
                                held(&c.jobs.failed).insert(j.clone(), e.code().into());
                            }
                            break;
                        }
                        Err(e) => {
                            // Lost Wi-Fi: it goes on where it stopped.
                            held(&c.jobs.failed).insert(j.clone(), e.code().into());
                            tokio::time::sleep(wait).await;
                            wait = (wait * 2).min(Duration::from_secs(120));
                        }
                    }
                }
                held(&c.jobs.getting).remove(&j);
                if c.jobs.models.has(&j) {
                    held(&c.jobs.failed).remove(&j);
                    // The next time it is opened anew, with what has come.
                    *held(&c.jobs.kept) = Kept::default();
                }
                c.refresh();
                c.jobs.poke();
            });
        }
        self.poke();
        Ok(())
    }

    /// Works through what is waiting, until yfme stops.
    pub async fn run(core: Engine) {
        // For a while there was no choice, and the better ear came with the first one. Who has it keeps it.
        let ear = &core.jobs.models;
        if core.settings.get(&core.log, "ear").is_null() && (ear.has("ear") || ear.begun("ear")) {
            let on = core.settings.on(&core.log, "speech");
            if let Err(e) = core.settings.set(&core.log, "ear", json!(on)) {
                log::warn!("jobs: {}", e.code());
            }
        }
        // A large download seldom comes in one go on a phone.
        for j in ALL {
            if core.settings.on(&core.log, j) && core.jobs.models.begun(j) {
                if let Err(e) = core.jobs.switch(&core, j, true).await {
                    log::warn!("jobs: {j} does not go on: {}", e.code());
                }
            }
        }
        loop {
            tokio::select! {
                _ = core.jobs.wake.notified() => {}
                _ = tokio::time::sleep(Duration::from_secs(60)) => {}
            }
            loop {
                if core.jobs.stop.load(Ordering::SeqCst) {
                    return;
                }
                let a = core.mover.around();
                let low = !a.charging && a.battery < 20;
                if low || core.jobs.playing.load(Ordering::Relaxed) {
                    break;
                }
                let c = core.clone();
                let next = tokio::task::spawn_blocking(move || c.jobs.next(&c))
                    .await
                    .ok()
                    .and_then(|r| r.ok())
                    .flatten();
                let Some((job, id)) = next else { break };
                if !core.jobs.claim(&core, &job, &id).await {
                    held(&core.jobs.given_up).insert((job, id));
                    continue;
                }
                *held(&core.jobs.now) = Some((job.clone(), id.clone()));
                core.refresh();
                let (c, j, i) = (core.clone(), job.clone(), id.clone());
                let done = tokio::task::spawn_blocking(move || c.jobs.work(&c, &j, &i))
                    .await
                    .map_err(link)
                    .and_then(|r| r);
                *held(&core.jobs.now) = None;
                match done {
                    Ok(true) => {}
                    Ok(false) => {
                        held(&core.jobs.given_up).insert((job, id));
                    }
                    Err(e) => {
                        log::warn!("jobs: {job}: {}", e.code());
                        held(&core.jobs.given_up).insert((job.clone(), id.clone()));
                        if !matches!(e, CoreError::Missing | CoreError::NoModel)
                            && !core.jobs.stop.load(Ordering::SeqCst)
                        {
                            let _ = core.log.set(
                                &id,
                                &format!("job/{job}"),
                                json!({ "done": core.log.now(), "code": e.code() }),
                            );
                        }
                    }
                }
                core.refresh();
                // The rest of the computer goes first.
                tokio::time::sleep(Duration::from_millis(if phone(core.node.kind()) {
                    400
                } else {
                    60
                }))
                .await;
            }
            let c = core.clone();
            if let Ok(Ok(Some(_))) = tokio::task::spawn_blocking(move || c.jobs.to_read(&c)).await {
                core.event(json!({ "t": "words_wanted" }));
            }
            let mut k = held(&core.jobs.kept);
            if k.used.is_some_and(|t| t.elapsed() > Duration::from_secs(120)) {
                *k = Kept::default();
                words::forget();
            }
        }
    }

    /// The words of a recording that goes on, from `from` milliseconds. Gives how far it was heard.
    pub fn hear_so_far(
        &self,
        core: &Engine,
        path: &std::path::Path,
        from: u64,
        expect: &speech::Expect,
    ) -> Result<Value> {
        if !self.is_on(core, "speech") {
            return Err(CoreError::NoModel);
        }
        let (pcm, until) = speech::so_far(path, from)?;
        let mut ways = self.ear(core)?.hear_ways(&pcm, expect, &self.stop)?.into_iter();
        let mut said = ways.next().unwrap_or_default();
        let text = |w: Vec<speech::Said>| w.into_iter().map(|s| s.text).collect::<Vec<_>>().join(" ");
        let others: Vec<String> = ways.map(text).filter(|t| !t.is_empty()).collect();
        for s in &mut said {
            s.ms += from;
        }
        Ok(json!({ "said": said, "until": until, "or": others }))
    }

    fn ear(&self, core: &Engine) -> Result<Arc<speech::Ear>> {
        let mut kept = held(&self.kept);
        kept.used = Some(Instant::now());
        if let Some(e) = &kept.ear {
            return Ok(e.clone());
        }
        // What cannot be opened is no reason to hear nothing: the small one still does.
        let better = core.settings.on(&core.log, "ear") && self.models.has("ear");
        let quick = better.then(|| quick::Quick::new(&self.models.dir));
        let quick = quick.and_then(|q| q.inspect_err(|e| log::warn!("jobs: quick: {}", e.code())).ok());
        let e = Arc::new(speech::Ear::new(&self.models.path("speech.bin")?)?.with(quick));
        kept.ear = Some(e.clone());
        Ok(e)
    }

    /// The newest thing that waits for a job which is on here.
    fn next(&self, core: &Engine) -> Result<Option<(String, String)>> {
        let now = core.log.now();
        for job in WORK.iter().filter(|j| self.is_on(core, j)) {
            let kinds = match *job {
                "words" => "('photo','scan','file','drawing','reel','video')",
                "speech" => "('voice','sound','video','reel')",
                "picture" => "('photo','reel','video')",
                _ => "('text','link','reel','video','photo','file','voice','note','list','scan','event','place')",
            };
            let ids: Vec<String> = {
                let db = core.log.lock();
                // Vectors of meaning are each device's own. The other results are shared.
                let sql = if *job == "meaning" {
                    format!(
                        "SELECT t.id FROM things t WHERE t.kind IN {kinds} AND t.removed=0 AND t.hidden=0 AND t.opens<=?1
                           AND NOT EXISTS(SELECT 1 FROM vectors v WHERE v.kind='meaning' AND v.thing=t.id) ORDER BY t.at DESC LIMIT 60"
                    )
                } else {
                    format!(
                        "SELECT t.id FROM things t LEFT JOIN fields f ON f.item=t.id AND f.field='job/{job}'
                           WHERE t.kind IN {kinds} AND t.files>0 AND t.removed=0 AND t.hidden=0
                             AND (f.value IS NULL OR f.value='null' OR (json_extract(f.value,'$.done') IS NULL AND COALESCE(json_extract(f.value,'$.until'),0)<?1))
                           ORDER BY t.at DESC LIMIT 60"
                    )
                };
                let mut q = db.prepare_cached(&sql)?;
                let rows = q.query_map([now], |r| r.get(0))?;
                rows.collect::<rusqlite::Result<_>>()?
            };
            for id in ids {
                if held(&self.given_up).contains(&(job.to_string(), id.clone())) {
                    continue;
                }
                let Some(t) = core.log.thing(&id)? else { continue };
                if *job == "meaning" {
                    return Ok(Some((job.to_string(), id)));
                }
                let mine = t.by == core.log.me;
                let taken_over = t.f.contains_key(&format!("job/{job}"));
                if !mine && !taken_over && now.saturating_sub(t.at) < FIRST {
                    continue;
                }
                if self.file_for(core, job, &t).is_some() {
                    return Ok(Some((job.to_string(), id)));
                }
            }
        }
        Ok(None)
    }

    /// The file a job reads, if it is here whole.
    fn file_for(&self, core: &Engine, job: &str, t: &Thing) -> Option<FileRef> {
        let files = t.files();
        let pick = |role: &str| files.iter().find(|f| f.role == role).cloned();
        let f = match (job, t.kind.as_str()) {
            ("words", "reel" | "video") => pick("thumb"),
            ("words", "file") => pick("main").filter(|f| {
                matches!(
                    ext_of(&f.name).as_str(),
                    "pdf" | "jpg" | "jpeg" | "png" | "webp" | "bmp" | "tif" | "tiff" | "txt" | "md" | "csv"
                )
            }),
            ("words", _) => pick("main"),
            ("speech", _) => pick("sound")
                .or_else(|| pick("main"))
                .filter(|f| !matches!(ext_of(&f.name).as_str(), "webm" | "avi")),
            // What the core cannot read itself has a small picture that the app made.
            ("picture", "photo") => pick("main")
                .filter(|f| !matches!(ext_of(&f.name).as_str(), "heic" | "heif" | "avif"))
                .or_else(|| pick("thumb")),
            ("picture", _) => pick("thumb"),
            _ => None,
        }?;
        // A small picture is enough where the large one is not here.
        let here = |f: &FileRef| !f.tree && core.files.whole(&f.root).unwrap_or(false);
        if here(&f) {
            return Some(f);
        }
        (job == "picture").then(|| pick("thumb")).flatten().filter(here)
    }

    /// Says to all devices that this one does it. When two say so at once, the later word wins, and the other
    /// leaves it.
    async fn claim(&self, core: &Engine, job: &str, id: &str) -> bool {
        if job == "meaning" {
            return true;
        }
        let Ok(Some(t)) = core.log.thing(id) else {
            return false;
        };
        let long = t.files().iter().filter_map(|f| f.ms).max().unwrap_or(0) > LONG;
        if heavy(job) && long && phone(core.node.kind()) && !core.mover.around().charging {
            // A computer that is there does it. Else it waits for the charger.
            for (d, c) in core.node.linked() {
                if core
                    .log
                    .get(&format!("device:{d}"), "kind")
                    .ok()
                    .flatten()
                    .is_some_and(|k| phone(k.as_str().unwrap_or("")))
                {
                    continue;
                }
                if let Ok(Msg::Yes) = core
                    .node
                    .ask(
                        &c,
                        &Msg::JobAsk {
                            thing: id.into(),
                            job: job.into(),
                        },
                    )
                    .await
                {
                    let _ = core.log.set(
                        id,
                        &format!("job/{job}"),
                        json!({ "dev": d, "until": core.log.now() + HOLD }),
                    );
                    core.node.nudge();
                    break;
                }
            }
            return false;
        }
        let field = format!("job/{job}");
        if core
            .log
            .set(
                id,
                &field,
                json!({ "dev": core.log.me, "until": core.log.now() + HOLD }),
            )
            .is_err()
        {
            return false;
        }
        if core.node.linked().is_empty() {
            return true;
        }
        core.node.nudge();
        tokio::time::sleep(Duration::from_millis(if t.by == core.log.me {
            150
        } else {
            1200
        }))
        .await;
        core.log
            .get(id, &field)
            .ok()
            .flatten()
            .is_some_and(|v| v["dev"] == json!(core.log.me))
    }

    /// Another device asks: "will you read this for me?"
    pub fn asked(&self, core: &Engine, thing: &str, job: &str) -> bool {
        let yes = WORK.contains(&job) && self.is_on(core, job) && !phone(core.node.kind());
        if yes {
            let _ = crate::keep::tap(&core.files, thing, None, false);
            core.mover.poke();
            self.poke();
        }
        yes
    }

    fn work(&self, core: &Engine, job: &str, id: &str) -> Result<bool> {
        let Some(t) = core.log.thing(id)? else {
            return Ok(false);
        };
        held(&self.kept).used = Some(Instant::now());
        let done = |more: Vec<(String, Value)>| -> Result<bool> {
            if job != "meaning" {
                // Hidden or removed meanwhile: what was read is not written down.
                let now = core.log.thing(id)?;
                if now.is_none_or(|n| n.yes("sealed") || n.yes("removed")) {
                    return Ok(false);
                }
                let mut set: Vec<_> = more.into_iter().map(|(k, v)| (id.to_string(), k, v)).collect();
                set.push((id.into(), format!("job/{job}"), json!({ "done": core.log.now() })));
                core.log.set_all(&set)?;
                core.told(id);
            }
            Ok(true)
        };
        let month_first = core
            .habits
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .0
            .month_first;
        match job {
            "words" => {
                let f = self.file_for(core, job, &t).ok_or(CoreError::Missing)?;
                let k = core.files.known(&f.root)?.ok_or(CoreError::Missing)?;
                let (text, boxes) = read_file(&k.path, &f.name)?;
                let mut set = self.found(core, &t, &text, &boxes, month_first)?;
                if text.is_empty() {
                    set.clear();
                }
                done(set)
            }
            "speech" => {
                let f = self.file_for(core, job, &t).ok_or(CoreError::Missing)?;
                let k = core.files.known(&f.root)?.ok_or(CoreError::Missing)?;
                let said = self.ear(core)?.hear(&k.path, &self.stop, |_| {})?;
                if said.is_empty() {
                    return done(vec![]);
                }
                let parts: Vec<(u64, String)> = said.iter().map(|s| (s.ms, s.text.clone())).collect();
                let mut set = vec![("said".to_string(), cut_said(&said))];
                let new = facts::said(&parts, month_first);
                if !new.is_empty() {
                    set.push(("facts".into(), merge(&t, new)?));
                }
                done(set)
            }
            "picture" => {
                let f = self.file_for(core, job, &t).ok_or(CoreError::Missing)?;
                let k = core.files.known(&f.root)?.ok_or(CoreError::Missing)?;
                let i = image_tools::load(&k.path)?;
                let v = self.eye(true)?.look(&i)?;
                if f.role == "thumb" && matches!(t.kind.as_str(), "video" | "reel") {
                    // One picture is not much of a film. The app takes more out of it.
                    core.event(json!({ "t": "frames_wanted", "thing": id }));
                }
                done(vec![("vec/picture".into(), json!(b64(&pack(&v))))])
            }
            "meaning" => {
                let m = self.meaning()?;
                let text = all_words(&t);
                let mut rows = vec![];
                for (n, c) in (0u32..).zip(chunks(&text)) {
                    rows.push((n, pack(&m.kept(&c)?)));
                }
                if rows.is_empty() {
                    rows.push((0, vec![]));
                }
                let db = core.log.lock();
                db.execute("DELETE FROM vectors WHERE thing=?1 AND kind='meaning'", [id])?;
                for (n, v) in rows {
                    db.execute(
                        "INSERT OR REPLACE INTO vectors VALUES(?1,?2,'meaning',?3)",
                        params![id, n, v],
                    )?;
                }
                drop(db);
                self.stale("meaning");
                if let Err(e) = self.sort_in(core, id) {
                    log::warn!("jobs: into a collection: {}", e.code());
                }
                Ok(true)
            }
            _ => Ok(false),
        }
    }

    /// What to write down of the words that were read.
    pub fn found(
        &self,
        core: &Engine,
        t: &Thing,
        text: &str,
        boxes: &[Words],
        month_first: bool,
    ) -> Result<Vec<(String, Value)>> {
        let most = crate::log::VALUE_MAX - 1000;
        let mut end = text.len().min(most);
        while !text.is_char_boundary(end) {
            end -= 1;
        }
        let mut set = vec![("read".to_string(), json!(&text[..end]))];
        if !boxes.is_empty() {
            let got = core
                .files
                .keep_bytes(&serde_json::to_vec(boxes)?, "words/boxes.json")?;
            set.push((
                "boxes".into(),
                serde_json::to_value(FileRef {
                    role: "thumb".into(),
                    name: "boxes".into(),
                    root: got.root,
                    size: got.size,
                    ..Default::default()
                })?,
            ));
        }
        let new = facts::facts(text, month_first);
        if !new.is_empty() {
            set.push(("facts".into(), merge(t, new)?));
        }
        Ok(set)
    }

    /// The next picture that the system's own reader should look at too, because it knows more alphabets: a picture that
    /// the reader of the core is done with, once for each. Nothing while something plays or the battery is low.
    pub fn to_read(&self, core: &Engine) -> Result<Option<Value>> {
        let kind = core.node.kind();
        let a = core.mover.around();
        if !matches!(kind, "iphone" | "ipad" | "macos" | "windows")
            || !self.is_on(core, "words")
            || self.playing.load(Ordering::Relaxed)
            || !a.charging && a.battery < 20
        {
            return Ok(None);
        }
        let ids: Vec<(String, u64)> = {
            let db = core.log.lock();
            // A phone looks only at its own. A computer has the time for those of the others too.
            let mut q = db.prepare_cached(
                "SELECT t.id, json_extract(f.value,'$.done') FROM things t JOIN fields f ON f.item=t.id AND f.field='job/words'
                   LEFT JOIN local l ON l.k='eyes/'||t.id
                   WHERE t.kind IN ('photo','scan','file','drawing','reel','video') AND t.files>0 AND t.removed=0 AND t.hidden=0
                     AND (?1='' OR t.\"by\"=?1) AND json_extract(f.value,'$.done') IS NOT NULL
                     AND (l.v IS NULL OR CAST(l.v AS INTEGER)<>json_extract(f.value,'$.done'))
                   ORDER BY t.at DESC LIMIT 2000",
            )?;
            let mine = if phone(kind) { core.log.me.as_str() } else { "" };
            let rows = q.query_map([mine], |r| Ok((r.get(0)?, r.get(1)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for (id, done) in ids {
            let Some(t) = core.log.thing(&id)? else { continue };
            let Some(f) = self.file_for(core, "words", &t) else {
                continue;
            };
            let Some(k) = core.files.known(&f.root)? else {
                continue;
            };
            let pdf = match ext_of(&f.name).as_str() {
                "txt" | "md" | "csv" => None,
                // One that has text needs nobody to read it.
                "pdf" => match pdf_tools::text(&k.path, 3) {
                    Ok(p) if p.iter().all(|p| p.len() < 20) => Some(true),
                    _ => None,
                },
                _ => Some(false),
            };
            match pdf {
                Some(pdf) => return Ok(Some(json!({ "thing": id, "path": k.path, "pdf": pdf }))),
                None => core.log.set_local(&format!("eyes/{id}"), &json!(done))?,
            }
        }
        Ok(None)
    }

    /// The system's own reader found this. It is kept when it is more than what stands there.
    pub fn read_by_system(&self, core: &Engine, id: &str, lines: &[Words]) -> Result<()> {
        let Some(t) = core.log.thing(id)? else {
            return Err(CoreError::Missing);
        };
        if let Some(done) = t.f.get("job/words").and_then(|j| j["done"].as_u64()) {
            core.log.set_local(&format!("eyes/{id}"), &json!(done))?;
        }
        let lines = &words::in_rows(lines.to_vec(), 0.0)[..];
        let text = words::text_of(lines);
        let count = |s: &str| s.chars().filter(|c| c.is_alphanumeric()).count();
        if t.yes("sealed") || t.yes("removed") || count(&text) <= count(t.text("read")) {
            return Ok(());
        }
        let month_first = core
            .habits
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .0
            .month_first;
        // The places on the pages of a PDF are not on one picture.
        let pdf = self
            .file_for(core, "words", &t)
            .is_some_and(|f| ext_of(&f.name) == "pdf");
        let set = self.found(core, &t, &text, if pdf { &[] } else { lines }, month_first)?;
        core.log.set_all(
            &set.into_iter()
                .map(|(k, v)| (id.to_string(), k, v))
                .collect::<Vec<_>>(),
        )?;
        core.told(id);
        Ok(())
    }

    /// Pictures out of a video: what they show together finds the video.
    pub fn frames(&self, core: &Engine, id: &str, paths: &[String]) -> Result<()> {
        let eye = self.eye(true)?;
        let mut all = vec![];
        for p in paths.iter().take(24) {
            if let Ok(i) = image_tools::load(std::path::Path::new(p)) {
                all.push(eye.look(&i)?);
            }
            let _ = std::fs::remove_file(p);
        }
        if let (Some(m), Some(t)) = (middle(&all), core.log.thing(id)?) {
            if !t.yes("sealed") && !t.yes("removed") {
                core.log.set(id, "vec/picture", json!(b64(&pack(&m))))?;
                self.stale("picture");
            }
        }
        Ok(())
    }

    fn meaning(&self) -> Result<Arc<Meaning>> {
        let mut k = held(&self.kept);
        k.used = Some(Instant::now());
        if let Some(m) = &k.meaning {
            return Ok(m.clone());
        }
        let m = Arc::new(Meaning::open(&self.models)?);
        k.meaning = Some(m.clone());
        Ok(m)
    }

    fn eye(&self, see: bool) -> Result<Arc<Eye>> {
        let mut k = held(&self.kept);
        k.used = Some(Instant::now());
        let at = if see { &mut k.see } else { &mut k.say };
        if let Some(e) = at {
            return Ok(e.clone());
        }
        let e = Arc::new(Eye::open(&self.models, see)?);
        *at = Some(e.clone());
        Ok(e)
    }

    fn shelf(&self, core: &Engine, kind: &str) -> Result<Arc<Shelf>> {
        if let Some(s) = held(&self.shelves).get(kind) {
            return Ok(s.clone());
        }
        let mut s = Shelf::default();
        {
            let db = core.log.lock();
            if kind == "meaning" {
                let mut q = db.prepare_cached("SELECT v.thing, v.part, v.v FROM vectors v JOIN things t ON t.id=v.thing WHERE v.kind='meaning' AND t.removed=0 AND t.hidden=0")?;
                let mut rows = q.query([])?;
                while let Some(r) = rows.next()? {
                    s.add(
                        &r.get::<_, String>(0)?,
                        r.get(1)?,
                        &pack(&own(&unpack(r.get_ref(2)?.as_blob().unwrap_or(&[])))),
                    );
                }
            } else {
                let mut q = db.prepare_cached("SELECT f.item, f.value FROM fields f JOIN things t ON t.id=f.item WHERE f.field='vec/picture' AND f.value<>'null' AND t.removed=0 AND t.hidden=0")?;
                let mut rows = q.query([])?;
                while let Some(r) = rows.next()? {
                    let v: Value = serde_json::from_str(&r.get::<_, String>(1)?)?;
                    if let Some(b) = v.as_str().and_then(unb64) {
                        s.add(&r.get::<_, String>(0)?, 0, &b);
                    }
                }
            }
        }
        let s = Arc::new(s);
        held(&self.shelves).insert(kind.into(), s.clone());
        Ok(s)
    }

    /// Other devices' picture vectors came in, or things went away.
    pub fn changed(&self) {
        held(&self.shelves).clear();
        self.poke();
    }

    /// What means the same as a search, and pictures that show it. Words come first; this only adds.
    pub fn near(
        &self,
        core: &Engine,
        text: &str,
        q: &Query,
        have: &HashSet<String>,
        most: usize,
    ) -> Result<Vec<Hit>> {
        let mut out: Vec<Hit> = vec![];
        let mut seen = have.clone();
        let add = |out: &mut Vec<Hit>,
                   seen: &mut HashSet<String>,
                   list: Vec<&(String, u32, f32)>,
                   field: &str|
         -> Result<()> {
            for (id, _, _) in list {
                if out.len() < most && !seen.contains(id) && core.log.fits(id, q)? {
                    if let Some(thing) = core.log.thing(id)? {
                        seen.insert(id.clone());
                        out.push(Hit {
                            thing,
                            field: field.into(),
                            ..Default::default()
                        });
                    }
                }
            }
            Ok(())
        };
        if self.is_on(core, "meaning") {
            let best = self
                .shelf(core, "meaning")?
                .near(&own(&self.meaning()?.asked(text)?), 50);
            add(&mut out, &mut seen, ahead(&best), "meaning")?;
        }
        if self.is_on(core, "picture") {
            let best = self
                .shelf(core, "picture")?
                .near(&self.eye(false)?.words(text)?, 50);
            add(&mut out, &mut seen, stands_out(&best, 0.03), "picture")?;
            add(&mut out, &mut seen, stands_out(&best, 0.015), "maybe")?;
        }
        Ok(out)
    }

    /// Collections that a new thing would fit in: near the middle of what is in them already.
    pub fn suits(&self, core: &Engine, id: &str) -> Result<Vec<(String, f32)>> {
        if !self.is_on(core, "meaning") {
            return Ok(vec![]);
        }
        self.nearest(core, id)
    }

    /// "Put new recipes here": a thing that came after the switch was turned on and is in no collection yet goes into the
    /// one it suits. The person is asked (`fits`) until they said yes three times there. Each thing is looked at once.
    pub fn sort_in(&self, core: &Engine, id: &str) -> Result<()> {
        let Some(t) = core.log.thing(id)? else {
            return Ok(());
        };
        let placed =
            t.f.iter()
                .any(|(k, v)| k == "fits" || k.starts_with("in/") && *v == json!(true));
        if placed || t.kind == "clip" || t.yes("sealed") || t.yes("removed") {
            return Ok(());
        }
        let Some((c, _)) = self.nearest(core, id)?.into_iter().next() else {
            return Ok(());
        };
        let (since, taken): (u64, u32) = {
            let db = core.log.lock();
            (
                db.query_row(
                    "SELECT hlc>>16 FROM fields WHERE item=?1 AND field='auto'",
                    [format!("coll:{c}")],
                    |r| r.get(0),
                )?,
                db.query_row(
                    "SELECT COUNT(*) FROM fields f JOIN fields i ON i.item=f.item AND i.field='in/'||?1 AND i.value='true'
                       WHERE f.field='fits' AND f.value=?2",
                    params![c, json!(c).to_string()],
                    |r| r.get(0),
                )?,
            )
        };
        if t.at < since {
            return Ok(());
        }
        let mut set = vec![(id.to_string(), "fits".to_string(), json!(c))];
        if taken >= 3 {
            set.push((id.into(), format!("in/{c}"), json!(true)));
        }
        core.log.set_all(&set)?;
        core.told(id);
        Ok(())
    }

    /// The things that wait for a yes to go into a collection, newest first.
    pub fn fits(&self, core: &Engine, collection: &str) -> Result<Vec<Thing>> {
        let ids: Vec<String> = {
            let db = core.log.lock();
            let mut q = db.prepare_cached(
                "SELECT t.id FROM fields f JOIN things t ON t.id=f.item
                   WHERE f.field='fits' AND f.value=?1 AND t.removed=0 AND t.hidden=0
                     AND NOT EXISTS(SELECT 1 FROM fields i WHERE i.item=f.item AND i.field='in/'||?2 AND i.value='true')
                   ORDER BY t.at DESC LIMIT 20",
            )?;
            let rows = q.query_map([json!(collection).to_string(), collection.to_string()], |r| {
                r.get(0)
            })?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let mut out = vec![];
        for id in ids {
            out.extend(core.log.thing(&id)?);
        }
        Ok(out)
    }

    fn nearest(&self, core: &Engine, id: &str) -> Result<Vec<(String, f32)>> {
        let own = self.vectors(core, &[id.to_string()])?;
        let Some(own) = middle(&own) else {
            return Ok(vec![]);
        };
        let mut out = vec![];
        for c in core.log.collections()? {
            let (Some(cid), true) = (c["id"].as_str(), c["auto"].as_bool().unwrap_or(false)) else {
                continue;
            };
            let q = Query {
                collection: Some(cid.into()),
                ..Default::default()
            };
            let ids: Vec<String> = core
                .log
                .things(&q, None, 100)?
                .things
                .into_iter()
                .map(|t| t.id)
                .filter(|x| x != id)
                .collect();
            let all = self.vectors(core, &ids)?;
            if all.len() < 3 {
                continue;
            }
            let Some(m) = middle(&all) else { continue };
            let dot = |a: &[f32], b: &[f32]| a.iter().zip(b).map(|(x, y)| x * y).sum::<f32>();
            // As near to the middle as most of what is in it.
            let mut inside: Vec<f32> = all.iter().map(|v| dot(v, &m)).collect();
            inside.sort_by(f32::total_cmp);
            let score = dot(&own, &m);
            if score >= inside[inside.len() / 4] {
                out.push((cid.to_string(), score));
            }
        }
        out.sort_by(|a, b| b.1.total_cmp(&a.1));
        out.truncate(1);
        Ok(out)
    }

    fn vectors(&self, core: &Engine, ids: &[String]) -> Result<Vec<Vec<f32>>> {
        let db = core.log.lock();
        let mut q =
            db.prepare_cached("SELECT v FROM vectors WHERE kind='meaning' AND thing=?1 AND part=0")?;
        let mut out = vec![];
        for id in ids {
            let mut rows = q.query([id])?;
            while let Some(r) = rows.next()? {
                let v = meaning::unpack(r.get_ref(0)?.as_blob().unwrap_or(&[]));
                if !v.is_empty() {
                    out.push(v);
                }
            }
        }
        Ok(out)
    }

    /// Translates a text, or what a thing says. Asks for the model first when it is not here.
    pub fn translate(&self, core: &Engine, text: &str, from: &str, to: &str) -> Result<Value> {
        let from = if from.is_empty() {
            translate::guess(text).unwrap_or("en")
        } else {
            from
        };
        let way = translate::way(from, to).ok_or(CoreError::NotSupported("language"))?;
        let missing: Vec<String> = way
            .iter()
            .map(|p| p.name())
            .filter(|n| !self.models.has(n))
            .collect();
        if !missing.is_empty() {
            let size: u64 = missing.iter().map(|n| self.models.size(n).all).sum();
            return Ok(json!({ "from": from, "needs": missing, "size": size }));
        }
        let t = translate::Translator::open(&self.models, from, to)?;
        let out = t.text(text, |p| {
            core.event(json!({ "t": "translating", "part": p }));
            !self.stop.load(Ordering::Relaxed)
        })?;
        Ok(json!({ "from": from, "text": out }))
    }
}

fn middle(v: &[Vec<f32>]) -> Option<Vec<f32>> {
    let n = v.first()?.len();
    let mut m = vec![0f32; n];
    for x in v.iter().filter(|x| x.len() == n) {
        for (a, b) in m.iter_mut().zip(x) {
            *a += b;
        }
    }
    let l = m.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-9);
    Some(m.into_iter().map(|x| x / l).collect())
}

/// Everything a thing says, for its meaning.
fn all_words(t: &Thing) -> String {
    let mut out = vec![];
    for k in ["title", "text", "note"] {
        out.push(t.text(k).to_string());
    }
    if let Some(l) = t.f.get("link") {
        out.push(l["caption"].as_str().unwrap_or("").to_string());
    }
    let note = crate::versions::note_text(&t.f);
    if note != t.text("text") {
        out.push(note);
    }
    if let Some(Value::Array(a)) = t.f.get("said") {
        out.push(
            a.iter()
                .filter_map(|s| s["text"].as_str())
                .collect::<Vec<_>>()
                .join(" "),
        );
    }
    out.push(t.text("read").to_string());
    if out.iter().all(|s| s.trim().is_empty()) {
        out.push(t.name());
    }
    out.retain(|s| !s.trim().is_empty());
    out.join(". ")
}

fn cut_said(s: &[speech::Said]) -> Value {
    let mut v: Vec<&speech::Said> = s.iter().collect();
    loop {
        let j = json!(v);
        if j.to_string().len() < crate::log::VALUE_MAX - 1000 {
            return j;
        }
        v.truncate(v.len() * 9 / 10);
    }
}

/// New facts beside the ones that are there. One of a kind stays one.
fn merge(t: &Thing, new: Vec<Fact>) -> Result<Value> {
    let mut all: Vec<Fact> =
        t.f.get("facts")
            .and_then(|v| serde_json::from_value(v.clone()).ok())
            .unwrap_or_default();
    for n in new {
        let single = !matches!(n.f.as_str(), "ingredient" | "step" | "place");
        if !all.iter().any(|a| a.f == n.f && (single || a.v == n.v)) {
            all.push(n);
        }
    }
    Ok(serde_json::to_value(all)?)
}

/// The words of a picture, a PDF or a plain text file.
pub fn read_file(path: &std::path::Path, name: &str) -> Result<(String, Vec<Words>)> {
    match ext_of(name).as_str() {
        "txt" | "md" | "csv" => {
            use std::io::Read;
            let mut b = vec![];
            std::fs::File::open(path)?.take(200_000).read_to_end(&mut b)?;
            Ok((String::from_utf8_lossy(&b).trim().to_string(), vec![]))
        }
        "pdf" => {
            let mut pages = pdf_tools::text(path, 300)?;
            if pages.iter().filter(|p| p.len() > 20).count() * 2 < pages.len() {
                // A scan: its pictures are read.
                for (n, i) in pdf_tools::pictures(path, 40)?.into_iter().enumerate() {
                    if let (Some(i), Some(p)) = (i, pages.get_mut(n)) {
                        if p.len() < 20 {
                            *p = words::text_of(&words::read(&i)?);
                        }
                    }
                }
            }
            pages.retain(|p| !p.is_empty());
            Ok((pages.join("\n\n"), vec![]))
        }
        _ => {
            let w = words::read(&image_tools::load(path)?)?;
            Ok((words::text_of(&w), w))
        }
    }
}

/// Things kept only for a while, like codes, are not worth reading.
pub fn soon_gone(t: &Thing, now: u64) -> bool {
    t.f.get("until")
        .and_then(Value::as_u64)
        .is_some_and(|u| u < now + DAY)
}

pub(crate) fn unlock_path(core: &Engine, f: &FileRef) -> Result<PathBuf> {
    if f.sealed {
        return hidden::open_for_now(&core.files, &core.seal, &f.root);
    }
    core.files
        .known(&f.root)?
        .filter(|k| k.whole)
        .map(|k| k.path)
        .ok_or(CoreError::Missing)
}
