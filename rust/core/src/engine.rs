//! One running yfme: the chat, its files, the other devices, and all that a screen can ask of them.
use crate::commands::{Call, Command};
use crate::files::{pieces, Files, How, COPY_UP_TO};
use crate::keep::{self, keep_of};
use crate::lock::Lock;
use crate::log::{is_thing, new_id, stays_plain, Log, DAY};
use crate::moves::{Mover, Transfer};
use crate::near::{self, Heard};
use crate::node::{Event, Msg, Node, Setup, Way, Ways};
use crate::query::Context;
use crate::seal::{write_private, Seal};
use crate::serve::Server;
use crate::settings::Settings;
use crate::thing::{
    files_of, first_link, host_of, is_reel, kind_of_file, looks_like_code, mime_of, only_link, truthy, Drop,
    DropFile, FileRef, Page, Thing,
};
use crate::time::{when, Habits, Zone};
use crate::{
    backup, clip, copy, facts, folder, gift, held, hex, hidden, jobs, link, plugins, sums, unhex, versions,
    CoreError, Result,
};
use iroh::SecretKey;
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::Duration;
use tokio::sync::Notify;

type Sink = Arc<dyn Fn(String) -> bool + Send + Sync>;

/// What the app says when it starts the core.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Config {
    pub dir: String,
    /// The device's key in hex, from the phone's own safe. Computers keep it in `device.key`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key: Option<String>,
    pub name: String,
    /// `android`, `iphone`, `ipad`, `windows`, `macos`, `linux`.
    pub kind: String,
    /// Like `en_US`.
    pub locale: String,
    pub zone: Zone,
    /// The app looks for other devices itself and hands them in with `near`.
    pub own_near: bool,
}

pub struct Inner {
    pub dir: PathBuf,
    pub log: Arc<Log>,
    pub files: Arc<Files>,
    pub seal: Arc<Seal>,
    pub settings: Arc<Settings>,
    /// Names the phone, whatever is installed on it. Empty on a computer. See `place.rs`.
    pub(crate) phone: String,
    pub node: Node,
    pub mover: Mover,
    pub server: Server,
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    near: Option<near::Near>,
    pub habits: RwLock<(Habits, Zone)>,
    sinks: Mutex<Vec<Sink>>,
    dirty: Notify,
    last: Mutex<String>,
    /// Things whose files are being taken in: how many files of how many.
    pub(crate) taking: Mutex<BTreeMap<String, (u64, u64)>>,
    /// Links that were saved a short while ago, with their sizes, for the page Transfers.
    just_saved: Mutex<Vec<(String, u64, std::time::Instant)>>,
    /// How many reminders come up, when that was counted, and at which change.
    coming: Mutex<Option<(std::time::Instant, u64, u64)>>,
    changes: AtomicU64,
    numbers: Mutex<Option<(std::time::Instant, HashMap<String, Numbers>)>>,
    problem: Mutex<Option<String>>,
    pub jobs: jobs::Jobs,
    pub gifts: gift::Gifts,
    pub plugins: plugins::Plugins,
    pub backup: backup::Running,
    pub copy: copy::Copying,
    pub clips: clip::Clips,
    /// Nothing goes for good before this moment: the clock had jumped.
    hold: Mutex<Option<std::time::Instant>>,
    /// Things to look after: rules, words, the clipboard. Gathered for a moment, then done together.
    pub(crate) fresh: Mutex<HashSet<String>>,
    pub(crate) after: Notify,
    pub(crate) asking_rates: AtomicBool,
    pub dropping: AtomicU64,
    seen_by: Mutex<BTreeMap<String, (crate::log::Have, u64)>>,
    pub stopping: AtomicBool,
    used_at: AtomicU64,
    tasks: Mutex<Vec<tokio::task::JoinHandle<()>>>,
    lock: Mutex<Option<Lock>>,
}

/// How much of the chat one device has.
#[derive(Clone, Debug, Default)]
struct Numbers {
    things: u64,
    bytes: u64,
}

#[derive(Clone)]
pub struct Engine(pub Arc<Inner>);

impl std::ops::Deref for Engine {
    type Target = Inner;
    fn deref(&self) -> &Inner {
        &self.0
    }
}

fn device_key(dir: &Path, given: Option<&str>) -> Result<SecretKey> {
    let read = |s: &str| {
        unhex(s.trim())
            .and_then(|k| <[u8; 32]>::try_from(k).ok())
            .map(|k| SecretKey::from_bytes(&k))
    };
    if let Some(k) = given {
        let safe = read(k).ok_or(CoreError::Damaged)?;
        // A phone's safe outlives its chat: after a removal, and on iPhones after yfme was deleted. A device that comes back must
        // not be the old one, whose changes are numbered already and which may be out for good. So each new folder adds its own.
        let file = dir.join("device.turn");
        let turn = match std::fs::read_to_string(&file) {
            Ok(t) => t.trim().to_string(),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                if dir.join("log.db").exists() {
                    return Ok(safe);
                }
                let t = hex(&rand::random::<[u8; 32]>());
                write_private(&file, t.as_bytes())?;
                t
            }
            Err(e) => return Err(e.into()),
        };
        let k = blake3::derive_key("yfme device", &[&safe.to_bytes()[..], turn.as_bytes()].concat());
        return Ok(SecretKey::from_bytes(&k));
    }
    let file = dir.join("device.key");
    match std::fs::read_to_string(&file) {
        Ok(s) => return read(&s).ok_or(CoreError::Damaged),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        // It is there and cannot be read now. Another key would make this device a stranger to the others.
        Err(e) => return Err(e.into()),
    }
    let k: [u8; 32] = rand::random();
    write_private(&file, hex(&k).as_bytes())?;
    Ok(SecretKey::from_bytes(&k))
}

/// A name that no other file of this drop has. The same each time, so that a drop that was stopped goes on.
fn free_in(taken: &mut HashSet<(String, String)>, role: &str, name: String) -> String {
    let (stem, ext) = match name.rsplit_once('.') {
        Some((s, e)) if !s.is_empty() => (s.to_string(), format!(".{e}")),
        _ => (name.clone(), String::new()),
    };
    let mut out = name;
    let mut n = 2;
    while !taken.insert((role.to_string(), out.clone())) {
        out = format!("{stem} ({n}){ext}");
        n += 1;
    }
    out
}

/// How much of a thing is here while its files are taken in, as (done, all). Never all of it.
fn part_of((n, of): (u64, u64)) -> f64 {
    n as f64 / of.max(1) as f64 * 0.999
}

impl Engine {
    pub async fn start(c: Config) -> Result<Engine> {
        let dir = PathBuf::from(&c.dir);
        std::fs::create_dir_all(&dir)?;
        let lock = Lock::take(&dir)?;
        let key = device_key(&dir, c.key.as_deref())?;
        let phone = c.key.as_deref().and_then(|k| unhex(k.trim()));
        let phone = phone.map_or_else(String::new, |k| hex(&blake3::derive_key("yfme phone", &k)));
        let log = Arc::new(Log::open(&dir.join("log.db"), &key.public().to_string())?);
        let settings = Arc::new(Settings::open(&dir));
        let at = settings
            .get(&log, "files_dir")
            .as_str()
            .map(PathBuf::from)
            .unwrap_or_else(|| dir.join("files"));
        let files = Arc::new(Files::new(log.clone(), at)?);
        files.mend()?;
        // Android can keep the data of a deleted app, but never the key that lay in its safe. Then this is a new device with a chat
        // that was here before it.
        let anew = {
            let have = log.have()?;
            !have.is_empty() && !have.contains_key(&log.me)
        };
        let seal = Arc::new(Seal::start(&dir, &log)?);
        let node = Node::start(Setup {
            log: log.clone(),
            files: files.clone(),
            seal: seal.clone(),
            name: log
                .get(&format!("device:{}", log.me), "name")?
                .and_then(|v| v.as_str().map(str::to_string))
                .unwrap_or(c.name),
            kind: c.kind,
            key,
            ways: ways(&settings, &log),
        })
        .await?;
        let mover = Mover::start(node.clone(), settings.clone());
        let server = Server::start(mover.clone(), seal.clone()).await?;
        #[cfg(not(any(target_os = "android", target_os = "ios")))]
        let near = if c.own_near {
            None
        } else {
            near::Near::start(&node)
                .inspect_err(|e| log::warn!("near: {}", e.code()))
                .ok()
        };
        let me = Engine(Arc::new(Inner {
            seen_by: Mutex::new(log.peers()?),
            jobs: jobs::Jobs::new(dir.join("models")),
            plugins: plugins::Plugins::new(dir.join("plugins")),
            gifts: Default::default(),
            backup: Default::default(),
            copy: Default::default(),
            clips: Default::default(),
            hold: Mutex::default(),
            fresh: Mutex::default(),
            after: Notify::new(),
            asking_rates: AtomicBool::new(false),
            dropping: AtomicU64::new(0),
            dir,
            log,
            files,
            seal,
            settings,
            phone,
            node,
            mover,
            server,
            #[cfg(not(any(target_os = "android", target_os = "ios")))]
            near,
            habits: RwLock::new((Habits::of(&c.locale), c.zone)),
            sinks: Mutex::default(),
            dirty: Notify::new(),
            last: Mutex::default(),
            taking: Mutex::default(),
            just_saved: Mutex::default(),
            coming: Mutex::default(),
            changes: AtomicU64::new(0),
            numbers: Mutex::default(),
            problem: Mutex::default(),
            stopping: AtomicBool::new(false),
            used_at: AtomicU64::new(0),
            tasks: Mutex::default(),
            lock: Mutex::new(Some(lock)),
        }));
        let e = me.clone();
        me.node.on(Arc::new(move |x| e.heard(x)));
        let e = me.clone();
        me.mover.on(Arc::new(move |ids| {
            e.look_after(&ids);
            e.changed(ids)
        }));
        let e = Arc::downgrade(&me.0);
        *me.node.job_hook.write().unwrap_or_else(|e| e.into_inner()) = Some(Arc::new(move |thing, job| {
            e.upgrade()
                .map(Engine)
                .is_some_and(|e| e.jobs.asked(&e, thing, job))
        }));
        me.node.connect_all();
        held(&me.tasks).extend([
            tokio::spawn(me.clone().telling()),
            tokio::spawn(me.clone().keeping()),
            tokio::spawn(me.clone().looking_after()),
            tokio::spawn(me.clone().copying()),
            tokio::spawn(jobs::Jobs::run(me.clone())),
        ]);
        #[cfg(not(any(target_os = "android", target_os = "ios")))]
        me.start_computer()?;
        me.take_up()?;
        if anew {
            let was = me.log.local("me")?.and_then(|v| v.as_str().map(str::to_string));
            me.came_anew(was.as_deref().filter(|w| *w != me.log.me), None)?;
        }
        me.log.set_local("me", &json!(me.log.me))?;
        if let Err(e) = me.tidy_places() {
            log::warn!("core: places: {}", e.code());
        }
        Ok(me)
    }

    // ---- what goes out ----

    /// Another screen or window listens. It gets where the core stands at once.
    pub fn listen(&self, out: Sink) {
        let first = json!({ "e": "started", "port": self.server.port, "token": self.server.token, "state": self.state() });
        if out(first.to_string()) {
            held(&self.sinks).push(out);
        }
    }

    pub fn emit(&self, v: Value) {
        let line = v.to_string();
        held(&self.sinks).retain(|s| s(line.clone()));
    }

    pub fn event(&self, v: Value) {
        self.emit(json!({ "e": "event", "event": v }));
    }

    /// These things are not what they were. Lists read them again.
    pub fn changed(&self, ids: Vec<String>) {
        let ids: Vec<String> = ids.into_iter().collect::<HashSet<_>>().into_iter().collect();
        self.changes.fetch_add(1, Ordering::SeqCst);
        self.copy.changed.notify_one();
        if !ids.is_empty() {
            self.emit(json!({ "e": "changed", "ids": ids }));
        }
        self.refresh();
    }

    /// The state is told again soon.
    pub fn refresh(&self) {
        self.dirty.notify_one();
    }

    pub fn set_problem(&self, code: Option<&str>) {
        *held(&self.problem) = code.map(str::to_string);
        self.refresh();
    }

    async fn telling(self) {
        loop {
            let busy =
                !held(&self.taking).is_empty() || self.mover.busy() || self.jobs.busy() || self.gifts.busy();
            let offer = held(&self.node.offer).is_some();
            let wait = if busy {
                500
            } else if offer {
                5_000
            } else {
                60_000
            };
            tokio::select! {
                _ = self.dirty.notified() => {}
                _ = tokio::time::sleep(Duration::from_millis(wait)) => {}
            }
            if self.stopping.load(Ordering::Relaxed) {
                return;
            }
            let me = self.clone();
            let _ = tokio::task::spawn_blocking(move || me.tell()).await;
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
    }

    fn tell(&self) {
        let v = self.state();
        let line = v.to_string();
        let mut last = held(&self.last);
        if *last != line {
            *last = line;
            drop(last);
            self.emit(json!({ "e": "state", "state": v }));
        }
    }

    /// Everything that changes by itself, for the screens.
    pub fn state(&self) -> Value {
        let mut counts = self.log.counts().unwrap_or_default();
        counts.reminders = self.coming_up();
        let mut settings = self.settings.all(&self.log);
        settings.insert("files_dir".into(), json!(self.files.dir()));
        let mut transfers = self.mover.transfers();
        transfers.extend(self.saves().unwrap_or_default());
        let offer = held(&self.node.offer).clone().filter(|o| o.good()).map(|o| {
            json!({ "code": o.code, "link": self.node.offer_link(&o), "until": self.log.now() + o.left().as_millis() as u64 })
        });
        let (devices, me) = self.devices().unwrap_or_default();
        json!({
            "me": me, "devices": devices, "nearby": *held(&self.node.nearby), "offer": offer,
            "transfers": transfers, "paused": self.mover.all_paused(), "counts": counts,
            "taking": *held(&self.taking), "settings": settings,
            "lock": { "pin": self.seal.has_pin(&self.log), "open": self.seal.is_open(), "wait": self.seal.wait(&self.log).unwrap_or(0) },
            "problem": *held(&self.problem), "clip": self.clip_state(), "jobs": self.jobs.state(self), "gift": self.gifts.state(),
            "backup": held(&self.backup.now).map(|(a, b)| json!({ "done": a, "of": b })),
        })
    }

    /// How many reminders come up. It goes through all of them, so it is done again only after a change or a minute.
    fn coming_up(&self) -> u64 {
        let change = self.changes.load(Ordering::SeqCst);
        if let Some((at, n, c)) = *held(&self.coming) {
            if at.elapsed() < Duration::from_secs(60) && c == change {
                return n;
            }
        }
        let n = self
            .reminders()
            .ok()
            .and_then(|r| r["coming"].as_array().map(|a| a.len() as u64))
            .unwrap_or(0);
        *held(&self.coming) = Some((std::time::Instant::now(), n, change));
        n
    }

    /// Links that are being saved, that failed, and that were saved lately, as lines of the page Transfers.
    fn saves(&self) -> Result<Vec<Transfer>> {
        let ids: Vec<String> = {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT m.item FROM marks m JOIN things t ON t.id=m.item WHERE m.mark IN ('save/wait','save/saving','save/failed')
                   AND t.removed=0 AND t.hidden=0 AND (t.to_ IS NULL OR t.to_=?1 OR t.by=?1) ORDER BY t.at DESC LIMIT 50",
            )?;
            let rows = q.query_map([&self.log.me], |r| r.get(0))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let mut out = vec![];
        for t in ids.iter().filter_map(|i| self.log.thing(i).ok().flatten()) {
            let s = &t.f["save"];
            let size = s["size"].as_u64().unwrap_or(0);
            out.push(Transfer {
                id: format!("save/{}", t.id),
                title: t.name(),
                done: (s["part"].as_f64().unwrap_or(0.0) * size as f64) as u64,
                size,
                state: match s["state"].as_str() {
                    Some("wait") => "waiting",
                    Some("failed") => "failed",
                    _ => "moving",
                }
                .into(),
                problem: s["code"].as_str().map(str::to_string),
                thing: t.id,
                ..Default::default()
            });
        }
        let lately: Vec<(String, u64)> = {
            let mut l = held(&self.just_saved);
            l.retain(|x| x.2.elapsed() < Duration::from_secs(1800) && !ids.contains(&x.0));
            l.iter().rev().take(20).map(|x| (x.0.clone(), x.1)).collect()
        };
        for (id, size) in lately {
            let Some(t) = self
                .log
                .thing(&id)?
                .filter(|t| !t.yes("removed") && !t.yes("sealed"))
            else {
                continue;
            };
            out.push(Transfer {
                id: format!("save/{id}"),
                title: t.name(),
                thing: id,
                done: size,
                size,
                state: "done".into(),
                ..Default::default()
            });
        }
        Ok(out)
    }

    /// The person taps "Try again" on a link that was not saved.
    fn save_again(&self, id: &str) -> Result<()> {
        let t = self.log.thing(id)?.ok_or(CoreError::Missing)?;
        let url = t.f.get("link").and_then(|l| l["url"].as_str()).unwrap_or("");
        if url.is_empty() {
            // A dropped file that could not be taken in is tried again by itself, as long as it is there.
            return if self.log.local(&format!("taking/{id}"))?.is_some() {
                Ok(())
            } else {
                Err(CoreError::Missing)
            };
        }
        self.log.set(id, "save", json!({ "state": "wait" }))?;
        self.event(json!({ "t": "save_wanted", "thing": id, "url": url }));
        self.told(id);
        Ok(())
    }

    pub fn is_stopping(&self) -> bool {
        self.stopping.load(Ordering::Relaxed)
    }

    fn devices(&self) -> Result<(Vec<Value>, Value)> {
        let all = self.log.items("device")?;
        let numbers = self.numbers()?;
        let peers = self.log.peers()?;
        let mine = self.log.have()?;
        let (mut out, mut me) = (vec![], Value::Null);
        for (id, f) in all {
            let own = id == self.log.me;
            if !own && (!self.log.trusts(&id)? || self.log.next_of(&id)?.is_some()) {
                continue;
            }
            let n = numbers.get(&id).cloned().unwrap_or_default();
            let behind = match peers.get(&id) {
                _ if own => 0,
                Some((h, _)) => mine
                    .iter()
                    .map(|(d, s)| s.saturating_sub(h.get(d).copied().unwrap_or(0)))
                    .sum(),
                None => mine.values().sum::<u64>(),
            };
            let mut wants = Map::new();
            for (k, v) in f.iter().filter(|(k, _)| k.starts_with("wants/")) {
                wants.insert(k[6..].into(), v.clone());
            }
            let v = json!({
                "id": id, "name": f.get("name"), "kind": f.get("kind").and_then(Value::as_str).unwrap_or("linux"),
                "way": if own { Way::None } else { self.node.way(&id) },
                "home": truthy(f.get("home")), "seen": peers.get(&id).map(|p| p.1),
                "keep": keep_of(&self.log, &id)?, "things": n.things, "bytes": n.bytes, "waiting": behind,
                "wants": wants, "clock": self.node.ahead(&id), "checked": f.get("checked"),
            });
            if own {
                me = v;
            } else {
                out.push(v);
            }
        }
        out.sort_by_key(|v| {
            (
                v["name"].as_str().unwrap_or("").to_lowercase(),
                v["id"].to_string(),
            )
        });
        Ok((out, me))
    }

    /// Counting what every device has goes through all things, so it is done every few seconds at most.
    fn numbers(&self) -> Result<HashMap<String, Numbers>> {
        if let Some((at, n)) = held(&self.numbers).as_ref() {
            if at.elapsed() < Duration::from_secs(5) {
                return Ok(n.clone());
            }
        }
        let mut out: HashMap<String, Numbers> = HashMap::new();
        {
            let db = self.log.lock();
            let mut q = db.prepare_cached(
                "SELECT substr(f.field,4), SUM(json_extract(f.value,'$.all')=1), SUM(COALESCE(json_extract(f.value,'$.bytes'),0))
                   FROM fields f JOIN things t ON t.id=f.item WHERE f.field>='on/' AND f.field<'on0' AND f.value<>'null' AND t.removed=0
                     AND t.kind<>'clip' GROUP BY 1",
            )?;
            let rows = q.query_map([], |r| Ok((r.get::<_, String>(0)?, r.get(1)?, r.get(2)?)))?;
            for r in rows {
                let (d, things, bytes) = r?;
                out.insert(d, Numbers { things, bytes });
            }
        }
        let plain: u64 = self.log.lock().query_row(
            "SELECT COUNT(*) FROM things WHERE files=0 AND removed=0 AND kind NOT IN ('clip','')",
            [],
            |r| r.get(0),
        )?;
        for d in self.log.items("device")?.into_keys() {
            out.entry(d).or_default().things += plain;
        }
        *held(&self.numbers) = Some((std::time::Instant::now(), out.clone()));
        Ok(out)
    }

    // ---- what comes from the link ----

    fn heard(&self, e: Event) {
        match e {
            Event::Changed(items) => {
                self.mover.sweep.store(true, Ordering::Relaxed);
                self.mover.poke();
                self.node.connect_all();
                *held(&self.seen_by) = self.log.peers().unwrap_or_default();
                let ids: Vec<String> = items.iter().filter(|i| is_thing(i)).cloned().collect();
                self.look_after(&ids);
                self.changed(ids);
                if items.iter().any(|i| {
                    i.starts_with("coll:")
                        || i.starts_with("rule:")
                        || i.starts_with("set:")
                        || i.starts_with("device:")
                }) {
                    self.emit(json!({ "e": "lists" }));
                }
            }
            Event::Links => {
                *held(&self.seen_by) = self.log.peers().unwrap_or_default();
                self.mover.poke();
                self.refresh();
            }
            Event::Offer => {
                #[cfg(not(any(target_os = "android", target_os = "ios")))]
                if let Some(n) = &self.near {
                    n.changed();
                }
                self.event(json!({ "t": "offer" }));
                self.refresh();
            }
            Event::Paired { id } => {
                self.node.connect_all();
                self.event(json!({ "t": "paired", "device": id }));
                self.refresh();
            }
            Event::AskJoin { name, theirs, ours } => {
                self.event(json!({ "t": "pair_ask", "name": name, "theirs": theirs, "ours": ours }))
            }
            Event::Do { from, what } => self.do_here(&from, what),
            Event::Gone => {
                let me = self.clone();
                tokio::spawn(async move { me.wipe().await });
            }
        }
    }

    /// Another device wants something done here.
    fn do_here(&self, from: &str, what: Value) {
        let name = self
            .log
            .get(&format!("device:{from}"), "name")
            .ok()
            .flatten()
            .unwrap_or_default();
        let kind = what["t"].as_str().unwrap_or("").to_string();
        match kind.as_str() {
            "print" => {
                let (me, id) = (self.clone(), what["thing"].as_str().unwrap_or("").to_string());
                tokio::spawn(async move { me.print_when_here(&id, name).await });
            }
            // Something is sent to this device: it is fetched, whatever this one keeps by itself.
            "get" => {
                let id = what["thing"].as_str().unwrap_or("");
                match keep::tap(&self.files, id, what["path"].as_str(), false) {
                    Ok(()) => self.mover.poke(),
                    Err(e) => log::warn!("core: get: {}", e.code()),
                }
            }
            "open" | "ring" | "done" => {
                let mut v = what;
                v["t"] = json!(format!("do_{kind}"));
                v["from"] = name;
                self.event(v);
            }
            "using" => {
                // The person is at that device now: reminders ring there first.
                let _ = self
                    .log
                    .set_local("using", &json!({ "device": from, "at": self.log.now() }));
            }
            _ => {}
        }
    }

    /// This device was removed from the chat. Nothing of it stays here.
    async fn wipe(&self) {
        if self.stopping.swap(true, Ordering::SeqCst) {
            return;
        }
        log::info!("core: this device was removed, forgetting the chat");
        self.let_all_go().await;
        let all: Vec<String> = {
            let db = self.log.lock();
            let list = db
                .prepare("SELECT path FROM files WHERE stays=0")
                .and_then(|mut q| {
                    let rows = q.query_map([], |r| r.get(0))?;
                    rows.collect::<rusqlite::Result<Vec<String>>>()
                });
            let _ = db.execute_batch(
                "DELETE FROM ops; DELETE FROM fields; DELETE FROM things; DELETE FROM words; DELETE FROM word_rows; DELETE FROM files;
                 DELETE FROM vectors; DELETE FROM local; DELETE FROM trees; DELETE FROM roots; VACUUM;",
            );
            list.unwrap_or_default()
        };
        for p in all {
            let _ = std::fs::remove_file(p);
        }
        self.copy_forget();
        let _ = self.log.leave();
        empty_dirs(&self.files.dir());
        let _ = std::fs::remove_dir_all(self.dir.join("files"));
        for f in [
            "chat.key",
            "chat.next",
            "device.key",
            "device.turn",
            "settings.json",
            "log.db-wal",
            "log.db-shm",
            "log.db",
            "cookies.txt",
            "backup.json",
            "copy.json",
            "yfme.sock",
        ] {
            let _ = std::fs::remove_file(self.dir.join(f));
        }
        let _ = std::fs::remove_file(self.files.dir().join(".yfme"));
        for d in ["saver", "keyboard", "words", "paste", "plugins"] {
            let _ = std::fs::remove_dir_all(self.dir.join(d));
        }
        *held(&self.lock) = None;
        crate::api::forget();
        self.emit(json!({ "e": "gone" }));
    }

    pub async fn stop(&self) {
        self.stopping.store(true, Ordering::SeqCst);
        self.let_all_go().await;
        self.files.shut(Duration::ZERO);
        let _ = self.log.settle();
        *held(&self.lock) = None;
    }

    /// Ends every task, and with them everything that holds this core.
    async fn let_all_go(&self) {
        self.jobs.stop();
        self.gifts.stop();
        self.backup.stop.store(true, Ordering::SeqCst);
        self.copy.stop.store(true, Ordering::SeqCst);
        self.after.notify_waiters();
        self.mover.stop();
        self.node.stop().await;
        for t in held(&self.tasks).drain(..) {
            t.abort();
        }
    }

    // ---- by itself ----

    /// Once a minute and once an hour: what goes by itself, what opens on its day, space.
    async fn keeping(self) {
        let mut minutes = 0u64;
        loop {
            let me = self.clone();
            let _ = tokio::task::spawn_blocking(move || {
                if let Err(e) = me.minute(minutes) {
                    log::warn!("core: {}", e.code());
                }
            })
            .await;
            if minutes % 10 == 5 {
                if let Err(e) = self.mover.tidy().await {
                    log::warn!("core: tidy: {}", e.code());
                }
            }
            minutes += 1;
            tokio::time::sleep(Duration::from_secs(60)).await;
            if self.stopping.load(Ordering::Relaxed) {
                return;
            }
        }
    }

    fn minute(&self, n: u64) -> Result<()> {
        let now = self.log.now();
        let before = self.log.local("minute")?.and_then(|v| v.as_u64()).unwrap_or(0);
        let opened = self.log.open_later(before, now)?;
        self.log.set_local("minute", &json!(now))?;
        // After days without yfme the clock may be wrong, as on a computer whose battery for it is empty. The time from the
        // network comes within minutes, and until then nothing goes for good.
        if before > 0 && now.saturating_sub(before) > 2 * DAY {
            *held(&self.hold) = Some(std::time::Instant::now() + Duration::from_secs(3600));
        }
        let waits = held(&self.hold).is_some_and(|t| std::time::Instant::now() < t);
        let gone = if waits { vec![] } else { self.log.blank(now)? };
        if n.is_multiple_of(60) || !gone.is_empty() {
            keep::sweep(&self.files)?;
        }
        if n % 10 == 3 {
            self.backup_nightly()?;
            self.backup_note(now)?;
        }
        if n % 10 == 7 {
            self.check_files(Duration::from_secs(60))?;
        }
        for root in self.files.find_again()? {
            for t in self.log.things_of(&root)? {
                keep::count(&self.files, &t)?;
                self.told(&t);
            }
        }
        self.files.shut(Duration::from_secs(1800));
        let away = self.files.away();
        if away || held(&self.problem).as_deref() == Some("no_disk") {
            self.set_problem(away.then_some("no_disk"));
        }
        if n % 10 == 1 {
            self.tell_watched()?;
        }
        self.rules_waiting()?;
        let tucked = hidden::tuck_all(&self.files, &self.seal)?;
        if !tucked.is_empty() {
            keep::sweep(&self.files)?;
            self.node.nudge();
        }
        let mut ids = opened;
        ids.extend(gone);
        if !ids.is_empty() {
            self.changed(ids);
        }
        Ok(())
    }

    /// Reads files again that nobody looked at for a week, a minute at a time. When all are right, it is written down.
    pub fn check_files(&self, most: Duration) -> Result<bool> {
        let a = self.mover.around();
        if self.files.away() {
            return Ok(false);
        }
        if (phone(self.node.kind()) && !a.charging) || self.jobs.playing.load(Ordering::Relaxed) {
            return Ok(false);
        }
        let start = std::time::Instant::now();
        for root in keep::to_check(&self.files)? {
            if start.elapsed() > most || self.is_stopping() {
                return Ok(false);
            }
            if !self.files.verify(&root)? {
                // The disk lost it. It comes again from another device, and the cards say so.
                log::warn!("core: a file on this disk was damaged");
                for t in self.log.things_of(&root)? {
                    keep::count(&self.files, &t)?;
                    self.told(&t);
                }
                self.mover.poke();
            }
        }
        let (item, now) = (format!("device:{}", self.log.me), self.log.now());
        let last = self
            .log
            .get(&item, "checked")?
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        if now.saturating_sub(last) > 20 * 3_600_000 {
            self.log.set(&item, "checked", json!(now))?;
            self.lists();
        }
        Ok(true)
    }

    // ---- questions ----

    pub async fn call(&self, c: Call) -> Result<Value> {
        match c {
            Call::Ask { name, args } => self.ask(&name, &args).await,
            Call::Drop { drop } => self.drop(drop).await.map(Value::from),
            Call::Run { command } => self.run(command).await,
            Call::Things { query, before, limit } => {
                let me = self.clone();
                blocking(move || {
                    Ok(serde_json::to_value(me.things(
                        &query,
                        before.as_deref(),
                        limit,
                    )?)?)
                })
                .await
            }
            Call::Thing { id } => {
                let me = self.clone();
                blocking(move || Ok(serde_json::to_value(me.thing(&id)?)?)).await
            }
            Call::Find { text, query, limit } => {
                let me = self.clone();
                blocking(move || {
                    let mut f = me.log.find(&text, &query, &me.context()?, limit)?;
                    if !f.text.trim().is_empty() && !query.hidden {
                        let have = f.words.iter().map(|h| h.thing.id.clone()).collect();
                        // Without the models, or while they load, search works as before.
                        match me.jobs.near(&me, &f.text, &f.understood, &have, 30) {
                            Ok(m) => f.meaning = m,
                            Err(e) => log::warn!("find: {}", e.code()),
                        }
                    }
                    let have = me.having()?;
                    for h in f.words.iter_mut().chain(f.meaning.iter_mut()) {
                        me.dress(&mut h.thing, &have);
                        trim(&mut h.thing);
                    }
                    Ok(serde_json::to_value(f)?)
                })
                .await
            }
        }
    }

    pub fn context(&self) -> Result<Context> {
        let named = |kind: &str| -> Result<Vec<(String, String)>> {
            Ok(self
                .log
                .items(kind)?
                .into_iter()
                .filter(|(_, f)| !truthy(f.get("removed")) && !truthy(f.get("gone")))
                .filter_map(|(id, f)| {
                    f.get("name")
                        .and_then(Value::as_str)
                        .map(|n| (n.to_lowercase(), id))
                })
                .collect())
        };
        let now = self.log.now();
        let h = self.habits.read().unwrap_or_else(|e| e.into_inner());
        Ok(Context {
            now,
            offset: h.1.offset(now) / 60_000,
            devices: named("device")?,
            collections: named("coll")?,
            sunday: match self.settings.get(&self.log, "week_start").as_str() {
                Some("sunday") => true,
                Some("monday") => false,
                _ => h.0.sunday,
            },
        })
    }

    /// What the other devices are known to have.
    pub(crate) fn having(&self) -> Result<Vec<(String, crate::log::Have)>> {
        let peers = held(&self.seen_by).clone();
        Ok(self
            .log
            .others()?
            .into_iter()
            .map(|d| {
                let h = peers.get(&d).map(|p| p.0.clone()).unwrap_or_default();
                (d, h)
            })
            .collect())
    }

    /// Adds how many devices have it and how much of it is here.
    pub(crate) fn dress(&self, t: &mut Thing, have: &[(String, crate::log::Have)]) {
        let (on, part) = keep::here(&self.files, &t.id).unwrap_or((None, 0.0));
        t.here = part;
        t.devices = if on.is_some() {
            let all = |v: Option<&Value>| v.is_some_and(|v| v["all"] == json!(true));
            (part >= 1.0) as u32
                + have
                    .iter()
                    .filter(|(d, _)| all(t.f.get(&format!("on/{d}"))))
                    .count() as u32
        } else {
            let first: Option<(String, u64)> = self
                .log
                .lock()
                .prepare_cached("SELECT by, seq FROM things WHERE id=?1")
                .and_then(|mut q| q.query_row([&t.id], |r| Ok((r.get(0)?, r.get(1)?))))
                .ok();
            1 + have
                .iter()
                .filter(|(d, h)| {
                    first
                        .as_ref()
                        .is_some_and(|(by, seq)| d == by || h.get(by).copied().unwrap_or(0) >= *seq)
                })
                .count() as u32
        };
        if let Some(done) = held(&self.taking).get(&t.id) {
            t.here = part_of(*done);
        }
    }

    pub fn things(&self, q: &crate::thing::Query, before: Option<&str>, limit: usize) -> Result<Page> {
        // Asked before the things are read: one whose files came right after that is without them here, and not whole.
        let taking = held(&self.taking).clone();
        let mut page = self.log.things(q, before, limit)?;
        let have = self.having()?;
        if q.hidden {
            page.things = page
                .things
                .into_iter()
                .map(|t| hidden::look(&self.files, &self.seal, &t.id))
                .collect::<Result<Vec<_>>>()?
                .into_iter()
                .flatten()
                .collect();
        }
        for t in &mut page.things {
            self.dress(t, &have);
            if let Some(done) = taking.get(&t.id) {
                t.here = t.here.min(part_of(*done));
            }
            trim(t);
        }
        Ok(page)
    }

    pub fn thing(&self, id: &str) -> Result<Option<Thing>> {
        let taking = held(&self.taking).get(id).copied(); // as in `things`
        let Some(mut t) = self.log.thing(id)? else {
            return Ok(None);
        };
        if t.yes("sealed") {
            match hidden::look(&self.files, &self.seal, id)? {
                Some(x) => t = x,
                None => return Ok(None),
            }
        }
        self.dress(&mut t, &self.having()?);
        if let Some(done) = taking {
            t.here = t.here.min(part_of(done));
        }
        Ok(Some(t))
    }

    // ---- dropping ----

    /// Puts something in the chat. Its id comes back at once; its files follow.
    pub async fn drop(&self, d: Drop) -> Result<String> {
        if !d.collections.iter().all(|c| c.len() < 100) {
            return Err(CoreError::Refused("too long"));
        }
        let id = new_id();
        let now = self.log.now();
        let mut f: Vec<(String, Value)> = vec![];
        let text = d
            .text
            .as_deref()
            .map(str::trim_end)
            .filter(|t| !t.trim().is_empty());
        let mut url = d
            .more
            .get("link")
            .and_then(|l| l["url"].as_str())
            .map(str::to_string);
        let mut kind = d.kind.clone();
        if url.is_none() && d.files.is_empty() && matches!(kind.as_str(), "" | "text" | "link" | "reel") {
            url = text.and_then(|t| only_link(t).or_else(|| first_link(t)));
        }
        if kind.is_empty() || (kind == "text" && url.is_some()) {
            kind = if d.files.len() == 1 && d.files[0].folder {
                "folder".into()
            } else if !d.files.is_empty() {
                kind_of_many(&d.files).into()
            } else if let Some(u) = &url {
                if is_reel(u) { "reel" } else { "link" }.into()
            } else if text
                .is_some_and(|t| sums::sum(t, self.rates().as_ref()).is_some() || sums::needs_rates(t))
            {
                "sum".into()
            } else if text.is_some_and(looks_like_code) {
                "code".into()
            } else {
                "text".into()
            };
        }
        if d.files.is_empty() && text.is_none() && url.is_none() && d.more.is_empty() && d.title.is_none() {
            return Err(CoreError::Refused("empty"));
        }
        f.push(("kind".into(), json!(kind)));
        f.push(("at".into(), json!(d.at.unwrap_or(now))));
        if let Some(u) = &url {
            let mut l = d
                .more
                .get("link")
                .cloned()
                .filter(Value::is_object)
                .unwrap_or_else(|| json!({}));
            l["url"] = json!(u);
            l["host"] = json!(host_of(u));
            f.push(("link".into(), l));
            // The words around a link are why it was kept.
            if let Some(t) = text.filter(|t| t.trim() != *u && only_link(t).is_none()) {
                f.push(("text".into(), json!(t)));
            }
        } else if let Some(t) = text {
            if t.len() > crate::log::VALUE_MAX - 100 {
                // Longer words are a file.
                return Box::pin(self.drop_long(d.clone(), t.to_string())).await;
            }
            f.push(("text".into(), json!(t)));
        }
        for (k, v) in [("title", &d.title), ("note", &d.note), ("to", &d.to)] {
            if let Some(v) = v.as_ref().filter(|v| !v.trim().is_empty()) {
                f.push((k.into(), json!(v)));
            }
        }
        for c in &d.collections {
            f.push((format!("in/{c}"), json!(true)));
        }
        if let Some(r) = &d.remind {
            f.push(("remind".into(), serde_json::to_value(r)?));
        }
        // A code from a text message goes when the person said that codes go.
        let code = kind == "clip"
            && d.more
                .get("facts")
                .and_then(Value::as_array)
                .is_some_and(|a| a.iter().any(|f| f["f"] == "code"));
        let until = match d.until {
            Some(_) if code => Some(
                self.settings
                    .get(&self.log, "codes_after")
                    .as_u64()
                    .unwrap_or(60)
                    .max(1)
                    * 60_000,
            ),
            x => x,
        };
        if let Some(ms) = until {
            f.push(("until".into(), json!(now + ms)));
        }
        if d.more.get("roll") == Some(&json!(true)) {
            let n = self.log.local("roll_sent")?.and_then(|v| v.as_u64()).unwrap_or(0);
            self.log.set_local("roll_sent", &json!(n + 1))?;
        }
        for (k, v) in d.more.iter().filter(|(k, _)| *k != "link" && !stays_plain(k)) {
            f.push((k.clone(), v.clone()));
        }
        // Who hands in what became of the link needs no saving.
        let save = url
            .as_ref()
            .filter(|_| {
                matches!(kind.as_str(), "reel" | "link" | "video" | "sound")
                    && !d.more.contains_key("save")
                    && !d.more.contains_key("files")
            })
            .cloned();
        if save.is_some() {
            f.push(("save".into(), json!({ "state": "wait" })));
        }
        if kind == "sum" {
            let text = text.unwrap_or("");
            match sums::sum(text, self.rates().as_ref()) {
                Some(a) => f.push(("answer".into(), serde_json::to_value(a)?)),
                None => self.want_rates(Some(id.clone())),
            }
        }
        if matches!(kind.as_str(), "text" | "note") {
            let month_first = self
                .habits
                .read()
                .unwrap_or_else(|e| e.into_inner())
                .0
                .month_first;
            let found = facts::facts(text.unwrap_or(""), month_first);
            if !found.is_empty() && !d.more.contains_key("facts") {
                f.push(("facts".into(), serde_json::to_value(found)?));
            }
        }
        if !d.files.is_empty() {
            // Written down first: if yfme is stopped while a file is read, it goes on with it later.
            self.log
                .set_local(&format!("taking/{id}"), &serde_json::to_value(&d)?)?;
            held(&self.taking).insert(id.clone(), (0, d.files.len() as u64));
        }
        let set: Vec<_> = f.into_iter().map(|(k, v)| (id.clone(), k, v)).collect();
        self.log.set_all(&set)?;
        if d.more.contains_key("files") {
            keep::count(&self.files, &id)?;
        }
        self.told(&id);
        if d.files.is_empty() {
            self.dropped(&id, d.hidden, save);
        } else {
            let (me, i) = (self.clone(), id.clone());
            tokio::task::spawn_blocking(move || me.take_files(&i, d));
        }
        Ok(id)
    }

    async fn drop_long(&self, d: Drop, text: String) -> Result<String> {
        let tmp = self.files.scratch();
        std::fs::write(&tmp, &text)?;
        let first: String = text.lines().next().unwrap_or("").chars().take(60).collect();
        self.drop(Drop {
            kind: "file".into(),
            text: None,
            files: vec![DropFile {
                path: Some(tmp.to_string_lossy().into()),
                name: Some(format!("{}.txt", first.trim())),
                take: true,
                ..Default::default()
            }],
            ..d
        })
        .await
    }

    pub(crate) fn told(&self, id: &str) {
        self.node.nudge();
        self.look_after(&[id.to_string()]);
        self.changed(vec![id.to_string()]);
    }

    /// Goes on with files that were being taken in when yfme stopped.
    fn take_up(&self) -> Result<()> {
        let left: Vec<(String, String)> = {
            let db = self.log.lock();
            let mut q = db.prepare("SELECT k, v FROM local WHERE k>='taking/' AND k<'taking0'")?;
            let rows = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        for (k, v) in left {
            let (me, id) = (self.clone(), k["taking/".len()..].to_string());
            if let Ok(d) = serde_json::from_str::<Drop>(&v) {
                held(&self.taking).insert(id.clone(), (0, d.files.len() as u64));
                tokio::task::spawn_blocking(move || me.take_files(&id, d));
            }
        }
        Ok(())
    }

    fn take_files(&self, id: &str, d: Drop) {
        let mut wait = Duration::from_secs(2);
        loop {
            match self.take_all(id, &d) {
                Ok(()) => break,
                // A full disk, a file in use: it says so, and goes on by itself when there is room.
                Err(e) => {
                    log::warn!("core: a dropped file could not be taken in: {}", e.code());
                    let gone = matches!(e.code(), "not_found" | "changed" | "refused" | "no_permission");
                    let _ = self
                        .log
                        .set(id, "save", json!({ "state": "failed", "code": e.code() }));
                    self.told(id);
                    if gone {
                        let _ = self
                            .log
                            .lock()
                            .execute("DELETE FROM local WHERE k=?1", [format!("taking/{id}")]);
                        break;
                    }
                }
            }
            if self.stopping.load(Ordering::Relaxed)
                || self
                    .log
                    .get(id, "kind")
                    .ok()
                    .flatten()
                    .is_none_or(|k| k.is_null())
            {
                return;
            }
            std::thread::sleep(wait);
            wait = (wait * 2).min(Duration::from_secs(60));
        }
        held(&self.taking).remove(id);
        self.told(id);
    }

    fn take_all(&self, id: &str, d: &Drop) -> Result<()> {
        let mut list: Vec<FileRef> = files_of(self.log.get(id, "files")?.as_ref());
        let of = d.files.len() as u64;
        let mut names: HashSet<(String, String)> = HashSet::new();
        for (n, x) in d.files.iter().enumerate() {
            let role = x.role.clone().unwrap_or_else(|| "main".into());
            let path = PathBuf::from(x.path.as_deref().ok_or(CoreError::Refused("no path"))?);
            let name = x
                .name
                .clone()
                .or_else(|| path.file_name().map(|n| n.to_string_lossy().into()))
                .unwrap_or_else(|| "file".into());
            // Two files of one name out of two folders: both are in it, the second as `name (2)`.
            let name = free_in(&mut names, &role, name);
            if list.iter().any(|f| f.role == role && f.name == name) && !path.exists() {
                continue; // taken in before yfme was stopped
            }
            // A folder that was copied for yfme, as from another app, is moved: where it lies now it goes after a week.
            let path = match (x.take && x.folder).then(|| self.files.move_in(&path, &name)) {
                Some(Ok(to)) => to,
                // On another disk it is copied.
                Some(Err(CoreError::Io(e))) if e.kind() == std::io::ErrorKind::CrossesDevices => path,
                Some(Err(e)) => return Err(e),
                None => path,
            };
            let meta = std::fs::metadata(&path)?;
            let r = if meta.is_dir() {
                let how = if path.starts_with(self.files.dir()) {
                    Some(How::Here)
                } else {
                    (x.take || phone(self.node.kind())).then_some(How::Copy)
                };
                let (tree, got) = folder::pack_as(&self.files, &path, &name, None, how, |a, b| {
                    held(&self.taking).insert(id.into(), (a, b));
                })?;
                if how == Some(How::Here) {
                    // What is here twice is kept once. Only now, when the list of all names is written.
                    for e in &tree.files {
                        let p = path.join(&e.p);
                        if self.files.known(&e.root)?.is_some_and(|k| k.whole && k.path != p) {
                            let _ = std::fs::remove_file(p);
                        }
                    }
                }
                FileRef {
                    role,
                    name,
                    root: got.root,
                    size: got.size,
                    tree: true,
                    count: Some(tree.files.len() as u64),
                    all: Some(tree.size()),
                    ..Default::default()
                }
            } else {
                let how = if x.take {
                    How::Take
                } else if meta.len() > COPY_UP_TO && !phone(self.node.kind()) {
                    How::Stay
                } else {
                    How::Copy
                };
                let got = self.files.keep(&path, &name, how)?;
                FileRef {
                    role,
                    mime: mime_of(&name).into(),
                    name,
                    root: got.root,
                    size: got.size,
                    ..Default::default()
                }
            };
            list.retain(|f| !(f.role == r.role && f.name == r.name));
            list.push(r);
            held(&self.taking).insert(id.into(), (n as u64 + 1, of));
            self.refresh();
        }
        self.log.set_all(&[
            (id.into(), "files".into(), serde_json::to_value(&list)?),
            (id.into(), "save".into(), Value::Null),
        ])?;
        self.log
            .lock()
            .execute("DELETE FROM local WHERE k=?1", [format!("taking/{id}")])?;
        for x in d.files.iter().filter(|x| x.take && x.folder) {
            self.files.moved_in(Path::new(x.path.as_deref().unwrap_or("")))?;
        }
        held(&self.taking).remove(id);
        keep::count(&self.files, id)?;
        self.told(id);
        self.dropped(id, d.hidden, None);
        Ok(())
    }

    /// All of a new thing is here. What happens next to it starts now.
    fn dropped(&self, id: &str, hide: bool, save: Option<String>) {
        if hide {
            if let Err(e) = hidden::hide(&self.files, &self.seal, &[id.to_string()]) {
                log::warn!("core: could not hide: {}", e.code());
                self.set_problem(Some(e.code()));
            }
            self.told(id);
            return;
        }
        if let Some(url) = save {
            self.event(json!({ "t": "save_wanted", "thing": id, "url": url }));
        }
        let (me, id) = (self.clone(), id.to_string());
        std::thread::spawn(move || {
            if let Err(e) = me.small_pictures(&id) {
                log::warn!("core: small picture: {}", e.code());
            }
        });
    }

    // ---- doing ----

    pub async fn run(&self, c: Command) -> Result<Value> {
        match c {
            Command::Free => {
                let me = self.clone();
                let list =
                    blocking(move || keep::could_go(&me.files, &keep_of(&me.log, &me.log.me)?, None)).await?;
                let out = self.mover.free(list).await?;
                self.refresh();
                return Ok(serde_json::to_value(out)?);
            }
            Command::LetGo { thing } => {
                let me = self.clone();
                let list =
                    blocking(move || keep::could_go(&me.files, &keep_of(&me.log, &me.log.me)?, Some(&thing)))
                        .await?;
                if list.is_empty() {
                    return Err(CoreError::NoCopy);
                }
                let out = self.mover.free(list).await?;
                self.refresh();
                if out.files == 0 {
                    return Err(CoreError::NoCopy);
                }
                return Ok(serde_json::to_value(out)?);
            }
            Command::PairJoin { link } => {
                let (at, secret, _) = self.node.read_link(&link)?;
                self.node.join_qr(at, secret).await?;
                self.node.connect_all();
            }
            Command::PairCode { device, code } => {
                let at = near::addr_of(&self.node, &device).ok_or(CoreError::Missing)?;
                let code: String = code.chars().filter(|c| c.is_ascii_digit()).collect();
                self.node.join_code(at, &code).await?;
                self.node.connect_all();
            }
            Command::DoOn { device, what } => {
                if device == self.log.me {
                    let me = self.log.me.clone();
                    self.do_here(&me, what);
                    return Ok(Value::Null);
                }
                let c = self.node.conn(&device).ok_or(CoreError::Link("asleep".into()))?;
                self.node.ask(&c, &Msg::Do { what }).await?;
            }
            Command::LockOpen { .. } => {
                let me = self.clone();
                let out = blocking(move || me.do_now(c)).await;
                // Also after a wrong one: the page shows how long to wait now.
                self.tell();
                return out;
            }
            Command::Resume => {
                self.node.resume().await;
                self.mover.poke();
            }
            Command::Setting { name, value } => self.setting(&name, value).await?,
            Command::GiftStart { thing, far } => {
                return if far {
                    self.gift_far(&thing).await
                } else {
                    self.gift_near(&thing).await
                };
            }
            Command::GiftTake { link } => return self.gift_take(&link).await.map(Value::from),
            Command::JobOn { job, on } => self.jobs.switch(self, &job, on).await?,
            Command::BackupRestore {
                folder,
                password,
                words,
                here,
                stays,
                same,
            } => {
                return self
                    .restore(&folder, password.as_deref(), words.as_deref(), here, stays, same)
                    .await;
            }
            Command::PageSave { thing, url } => {
                let out = self.save_page(&thing, &url).await;
                if let Err(e) = &out {
                    let (me, code) = (
                        self.clone(),
                        if e.why() == "too large" {
                            "cannot_save"
                        } else {
                            e.code()
                        },
                    );
                    blocking(move || me.saved(&thing, json!({ "state": "failed", "code": code }))).await?;
                }
                out?;
            }
            Command::Quit => {
                let me = self.clone();
                tokio::spawn(async move {
                    me.stop().await;
                    crate::api::forget();
                });
            }
            c => {
                let me = self.clone();
                let out = blocking(move || me.do_now(c)).await?;
                self.refresh();
                return Ok(out);
            }
        }
        self.refresh();
        Ok(Value::Null)
    }

    /// Everything that only touches this device's own disk.
    fn do_now(&self, c: Command) -> Result<Value> {
        let log = &self.log;
        match c {
            Command::Set { thing, field, value } => self.put(&thing, vec![(field, value)])?,
            Command::Put { thing, fields } => self.put(&thing, fields.into_iter().collect())?,
            Command::Remove { ids } => {
                log.remove(&ids)?;
                self.many(ids);
            }
            Command::Back { ids } => {
                log.bring_back(&ids)?;
                self.many(ids);
            }
            Command::Empty => {
                let ids = log.empty_removed()?;
                keep::sweep(&self.files)?;
                self.many(ids);
            }
            Command::Hide { ids } => {
                hidden::hide(&self.files, &self.seal, &ids)?;
                // Copies with their own names, made for pasting and opening.
                let _ = std::fs::remove_dir_all(self.dir.join("paste"));
                keep::sweep(&self.files)?;
                // The sweep let go of the names inside a folder. They go from the disk too.
                log.settle()?;
                self.many(ids);
            }
            Command::Show { ids } => {
                hidden::show(&self.files, &self.seal, &ids)?;
                keep::sweep(&self.files)?;
                self.many(ids);
            }
            Command::Get { thing, path } => {
                keep::tap(&self.files, &thing, path.as_deref(), false)?;
                self.mover.poke();
            }
            Command::MovePause { id, paused } => self.mover.pause(id.as_deref(), paused)?,
            Command::MoveRetry { id } => match id.strip_prefix("save/") {
                Some(thing) => self.save_again(thing)?,
                None => self.mover.retry(&id),
            },
            Command::MoveAnyway { id } => self.mover.anyway(&id)?,
            Command::PairShow => {
                self.node.show_offer();
            }
            Command::PairHide => self.node.hide_offer(),
            Command::PairAnswer { together } => self.node.answer_join(together),
            Command::DeviceRename { id, name } => {
                let name: String = name.trim().chars().filter(|c| !c.is_control()).take(60).collect();
                if name.is_empty() {
                    return Err(CoreError::Refused("empty"));
                }
                if id == log.me {
                    self.node.set_name(&name);
                }
                self.device(&id, "name", json!(name))?;
            }
            Command::DeviceRemove { id } => {
                if id == log.me {
                    return Err(CoreError::Refused("this device"));
                }
                // A chat with a PIN keeps its key; the removed device had it only as the PIN opens it.
                self.device(&id, "gone", json!(true))?;
            }
            Command::DeviceSame { id } => {
                if self.log.others()?.iter().all(|o| *o != id) {
                    return Err(CoreError::Missing);
                }
                self.take_place(&id, None)?;
                self.not_asked(&id)?;
            }
            Command::DeviceHome { id, on } => {
                self.device(&id, "home", if on { json!(true) } else { Value::Null })?;
                self.mover.poke();
            }
            Command::DeviceKeep { id, keep } => {
                self.device(&id, "keep", serde_json::to_value(keep)?)?;
                self.mover.poke();
            }
            Command::DeviceWants { id, what, on } => self.device(&id, &format!("wants/{what}"), json!(on))?,
            Command::CollPut { id, fields } => {
                let id = if id.is_empty() {
                    new_id()[..12].to_string()
                } else {
                    id
                };
                let set: Vec<_> = fields
                    .into_iter()
                    .map(|(k, v)| (format!("coll:{id}"), k, v))
                    .collect();
                if !set.is_empty() {
                    log.set_all(&set)?;
                }
                self.lists();
                self.mover.poke();
                return Ok(json!(id));
            }
            Command::CollRemove { id } => {
                log.set(&format!("coll:{id}"), "removed", json!(true))?;
                self.lists();
            }
            Command::RulePut { rule } => {
                let id = if rule.id.is_empty() {
                    new_id()[..12].to_string()
                } else {
                    rule.id.clone()
                };
                log.set_all(&[
                    (
                        format!("rule:{id}"),
                        "rule".into(),
                        json!({ "when": rule.when, "then": rule.then }),
                    ),
                    (format!("rule:{id}"), "on".into(), json!(rule.on)),
                    // It is for what arrives from now on.
                    (format!("rule:{id}"), "since".into(), json!(log.now())),
                    (format!("rule:{id}"), "problem".into(), Value::Null),
                    (format!("rule:{id}"), "removed".into(), Value::Null),
                ])?;
                self.lists();
                return Ok(json!(id));
            }
            Command::RuleRemove { id } => {
                log.set(&format!("rule:{id}"), "removed", json!(true))?;
                self.lists();
            }
            Command::VersionBack { thing, version } => {
                log.restore(&thing, &version)?;
                self.jobs.again(&thing);
                self.many(vec![thing]);
            }
            Command::LockPin { pin } => {
                self.seal.set_pin(log, &pin)?;
                self.node.nudge();
            }
            Command::LockOpen { pin, key } => {
                match (pin, key) {
                    (Some(p), _) => self.seal.open_pin(log, &p)?,
                    (_, Some(k)) => self.seal.open_key(log, &k)?,
                    _ => return Err(CoreError::WrongPassword),
                }
                self.emit(json!({ "e": "lists" }));
            }
            Command::LockClose => {
                self.seal.close(log)?;
                self.files.shut(Duration::ZERO);
                self.emit(json!({ "e": "lists" }));
            }
            Command::Saved { thing, result } => self.saved(&thing, result)?,
            Command::Near { list } => near::heard(&self.node, &list),
            Command::Around(a) => self.mover.set_around(a),
            Command::Pause => self.node.pause(),
            Command::RemindDone { thing } => {
                self.put(
                    &thing,
                    vec![
                        ("remind_done".into(), json!(log.now())),
                        ("remind_later".into(), Value::Null),
                    ],
                )?;
                self.lists();
            }
            Command::RemindLater { thing, at } => {
                self.put(&thing, vec![("remind_later".into(), json!(at))])?;
                self.lists();
            }
            Command::ClipCopy { id, plain } => return self.clip_put(&id, plain),
            Command::ClipOrder { ids } => {
                let out = self.clip_order(ids)?;
                #[cfg(all(feature = "desk", not(any(target_os = "android", target_os = "ios"))))]
                clip::system::order_mode(self.clip_waiting() > 0);
                return Ok(out);
            }
            Command::ClipNext => return self.clip_next().map(Value::from),
            Command::ClipTake { copied } => return self.copied(copied).map(|i| json!(i)),
            Command::ClipPaste { id, plain } => {
                self.clip_put(&id, plain)?;
                #[cfg(all(feature = "desk", not(any(target_os = "android", target_os = "ios"))))]
                {
                    if !clip::system::has_shortcuts() {
                        return Ok(json!({ "pasted": false }));
                    }
                    std::thread::sleep(Duration::from_millis(30));
                    clip::system::paste_in_front()?;
                    return Ok(json!({ "pasted": true }));
                }
                #[cfg(not(all(feature = "desk", not(any(target_os = "android", target_os = "ios")))))]
                return Ok(json!({ "pasted": false }));
            }
            Command::ClipKeys => return self.set_shortcuts(),
            Command::BackupRun { folder, password } => return self.backup_run(&folder, password.as_deref()),
            Command::BackupSet {
                nightly,
                written,
                folder,
            } => self.backup_set(nightly, written, folder.as_deref())?,
            Command::CopyOn {
                folder,
                files,
                sees,
                beside,
                inside,
            } => return self.copy_on(&folder, files, sees, beside, inside),
            Command::CopyOff => self.copy_off()?,
            Command::CopyNow { again } => {
                if again {
                    self.copy.again.store(true, Ordering::SeqCst);
                }
                self.copy.changed.notify_one();
                self.copy.soon.notify_one();
            }
            Command::Bring { path } => return self.bring(Path::new(&path)),
            Command::BringUndo { batch } => return self.bring_undo(&batch).map(Value::from),
            Command::TakeOut { to, hidden } => return self.take_out(Path::new(&to), hidden),
            Command::LongStop => self.backup.stop.store(true, Ordering::SeqCst),
            Command::GiftStop => self.gift_over(),
            Command::Playing { on } => {
                self.jobs.playing.store(on, Ordering::Relaxed);
                if !on {
                    self.jobs.poke();
                }
            }
            Command::Using => self.using(),
            Command::ReadLines { thing, lines } => self.jobs.read_by_system(self, &thing, &lines)?,
            Command::Frames { thing, paths } => self.jobs.frames(self, &thing, &paths)?,
            Command::Attach { thing, files } => return self.attach(&thing, files),
            Command::EditKeep {
                thing,
                path,
                name,
                version,
            } => return self.edit_keep(&thing, &path, &name, version),
            Command::Print { thing } => self.print_thing(&thing)?,
            Command::PluginAdd { path } => {
                return Ok(serde_json::to_value(self.plugins.add(self, Path::new(&path))?)?)
            }
            Command::PluginAllow { id, permissions } => self.plugins.allow(self, &id, &permissions)?,
            Command::PluginOn { id, on } => self.plugins.switch(self, &id, on)?,
            Command::PluginRemove { id } => self.plugins.remove(self, &id)?,
            Command::PluginSecret { id, name, value } => self.plugins.secret(&id, &name, &value),
            Command::PluginRun { id, button, thing } => {
                return self.plugins.button(self, &id, &button, &thing)
            }
            c => {
                log::warn!(
                    "core: a command in the wrong place: {}",
                    serde_json::to_value(c)?["t"]
                );
                return Err(CoreError::NotSupported("here"));
            }
        }
        Ok(Value::Null)
    }

    pub(crate) fn many(&self, ids: Vec<String>) {
        self.node.nudge();
        self.look_after(&ids);
        self.changed(ids);
    }

    pub(crate) fn lists(&self) {
        self.node.nudge();
        self.emit(json!({ "e": "lists" }));
    }

    fn device(&self, id: &str, field: &str, v: Value) -> Result<()> {
        if !self.log.trusts(id)? {
            return Err(CoreError::Missing);
        }
        self.log.set(&format!("device:{id}"), field, v)?;
        self.lists();
        Ok(())
    }

    /// Changes fields of a thing, hidden or not.
    pub fn put(&self, id: &str, set: Vec<(String, Value)>) -> Result<()> {
        let log = &self.log;
        if !is_thing(id) || log.thing(id)?.is_none() {
            return Err(CoreError::Missing);
        }
        if set.iter().any(|(k, _)| {
            matches!(k.as_str(), "sealed" | "hroots" | "hidden")
                || k.starts_with("on/")
                || k.starts_with("ver/")
        }) {
            return Err(CoreError::Refused("not by hand"));
        }
        if log.get(id, "sealed")?.is_some_and(|v| !v.is_null()) {
            hidden::change(&self.files, &self.seal, id, &set)?;
        } else {
            let mut all: Vec<_> = set
                .iter()
                .map(|(k, v)| (id.to_string(), k.clone(), v.clone()))
                .collect();
            // A changed file keeps the one before.
            if let (Some((_, new)), Some(old)) = (
                set.iter().find(|(k, _)| k == "files"),
                log.get(id, "files")?.filter(|v| !v.is_null()),
            ) {
                if main_root(new) != main_root(&old) {
                    all.extend(
                        versions::OF_THE_FILE
                            .iter()
                            .filter(|f| !set.iter().any(|(k, _)| k == *f))
                            .map(|f| (id.to_string(), f.to_string(), Value::Null)),
                    );
                    self.jobs.again(id);
                    let hlc = log.now() << 16;
                    all.push((
                        id.into(),
                        format!("ver/{hlc}"),
                        json!({ "files": old, "by": log.me }),
                    ));
                }
            }
            log.set_all(&all)?;
        }
        if set.iter().any(|(k, _)| k == "files") {
            keep::count(&self.files, id)?;
        }
        self.told(id);
        Ok(())
    }

    async fn setting(&self, name: &str, value: Value) -> Result<()> {
        match name {
            // The app says these; they are not kept.
            "locale" => {
                self.habits.write().unwrap_or_else(|e| e.into_inner()).0 =
                    Habits::of(value.as_str().unwrap_or(""))
            }
            "zone" => {
                self.habits.write().unwrap_or_else(|e| e.into_inner()).1 = serde_json::from_value(value)?
            }
            "files_dir" => {
                let to = PathBuf::from(value.as_str().ok_or(CoreError::Refused("no path"))?);
                let me = self.clone();
                blocking(move || {
                    let to = if to.ends_with("yfme") { to } else { to.join("yfme") };
                    me.files.move_to(&to, |a, b| {
                        me.event(json!({ "t": "moving_files", "done": a, "of": b }))
                    })?;
                    me.settings.set(&me.log, "files_dir", json!(to))
                })
                .await?;
            }
            _ => {
                let me = self.clone();
                let n = name.to_string();
                blocking(move || me.settings.set(&me.log, &n, value)).await?;
                if matches!(name, "away" | "relay") {
                    self.node.set_ways(&ways(&self.settings, &self.log)).await?;
                }
                if name == "watched" || name == "albums" {
                    self.tell_watched()?;
                }
                self.node.nudge();
                self.mover.poke();
            }
        }
        Ok(())
    }

    /// The saver is done with a link, or gave up.
    pub(crate) fn saved(&self, id: &str, r: Value) -> Result<()> {
        let log = &self.log;
        let Some(t) = log.thing(id)? else {
            return Err(CoreError::Missing);
        };
        let state = r["state"].as_str().unwrap_or("done");
        let mut set: Vec<(String, Value)> = vec![];
        let mut save = json!({ "state": state });
        if let Some(c) = r["code"].as_str() {
            save["code"] = json!(c);
        }
        if let Some(p) = r["part"].as_f64() {
            save["part"] = json!((p * 100.0).round() / 100.0);
        }
        if let Some(n) = r["size"].as_u64() {
            save["size"] = json!(n);
        }
        set.push(("save".into(), if state == "done" { Value::Null } else { save }));
        let mut l = t.f.get("link").cloned().unwrap_or_else(|| json!({}));
        for k in ["creator", "caption", "sound", "posted", "canonical"] {
            if r[k].as_str().is_some_and(|s| !s.is_empty()) || r[k].is_u64() {
                l[k] = r[k].clone();
            }
        }
        set.push(("link".into(), l));
        if r["page"].is_object() {
            set.push(("page".into(), r["page"].clone()));
        }
        for k in ["title", "text", "read"] {
            if r[k].as_str().is_some_and(|s| !s.is_empty()) && !(k == "title" && t.yes("title")) {
                set.push((k.into(), r[k].clone()));
            }
        }
        if let Some(k) = r["kind"].as_str() {
            set.push(("kind".into(), json!(k)));
        }
        let caption = [r["caption"].as_str(), r["text"].as_str()]
            .into_iter()
            .flatten()
            .collect::<Vec<_>>()
            .join("\n");
        if !caption.is_empty() || r["read"].is_string() {
            let month_first = self
                .habits
                .read()
                .unwrap_or_else(|e| e.into_inner())
                .0
                .month_first;
            let words = if caption.is_empty() {
                r["read"].as_str().unwrap_or("").to_string()
            } else {
                caption
            };
            // Of a page only a recipe is worth it: articles are full of dates and numbers.
            let mut found = facts::facts(&words, month_first);
            found.retain(|f| matches!(f.f.as_str(), "ingredient" | "step" | "place"));
            if !found.is_empty() && !t.f.contains_key("facts") {
                set.push(("facts".into(), serde_json::to_value(found)?));
            }
        }
        if let Some(refs) = r["refs"].as_array() {
            set.push(("files".into(), json!(refs)));
        }
        if let Some(list) = r["files"].as_array() {
            let mut all = files_of(t.f.get("files"));
            // A post can bring several of a role: what was there goes once, before they come.
            let new = |role: &str, name: &str| {
                list.iter().any(|x| {
                    x["role"].as_str().unwrap_or("main") == role && (role != "part" || x["name"] == name)
                })
            };
            all.retain(|f| !new(&f.role, &f.name));
            for x in list {
                let path = x["path"].as_str().ok_or(CoreError::Refused("no path"))?;
                let name = x["name"].as_str().map(str::to_string).unwrap_or_else(|| {
                    Path::new(path)
                        .file_name()
                        .map(|n| n.to_string_lossy().into())
                        .unwrap_or_default()
                });
                let role = x["role"].as_str().unwrap_or("main").to_string();
                let got = self.files.keep(
                    Path::new(path),
                    &if role == "thumb" {
                        format!("small/{name}")
                    } else {
                        crate::files::safe_name(&name)
                    },
                    How::Take,
                )?;
                let num = |k: &str| x[k].as_u64();
                all.push(FileRef {
                    role,
                    mime: mime_of(&name).into(),
                    name,
                    root: got.root,
                    size: got.size,
                    w: num("w").map(|n| n as u32),
                    h: num("h").map(|n| n as u32),
                    ms: num("ms"),
                    ..Default::default()
                });
            }
            set.push(("files".into(), serde_json::to_value(all)?));
        }
        // Saved again: what was read in the file before is not what this one says.
        let old = main_root(t.f.get("files").unwrap_or(&Value::Null));
        let new = set
            .iter()
            .rev()
            .find(|(k, _)| k == "files")
            .and_then(|(_, v)| main_root(v));
        if old.is_some() && new.is_some() && old != new {
            set.extend(["job/words", "job/speech", "job/picture"].map(|j| (j.to_string(), Value::Null)));
            self.jobs.again(id);
        }
        if state == "done" {
            let size = set
                .iter()
                .rev()
                .find(|(k, _)| k == "files")
                .map(|(_, v)| files_of(Some(v)))
                .unwrap_or_else(|| t.files())
                .iter()
                .map(|f| f.size)
                .sum();
            let mut l = held(&self.just_saved);
            l.retain(|x| x.0 != id);
            l.push((id.to_string(), size, std::time::Instant::now()));
        }
        let sealed = t.yes("sealed");
        if sealed {
            hidden::change(&self.files, &self.seal, id, &set)?;
        } else {
            log.set_all(
                &set.into_iter()
                    .map(|(k, v)| (id.to_string(), k, v))
                    .collect::<Vec<_>>(),
            )?;
        }
        keep::count(&self.files, id)?;
        self.told(id);
        if state == "done" && !sealed {
            // Pictures and PDFs from a site get their small pictures as dropped ones do.
            let (me, id) = (self.clone(), id.to_string());
            std::thread::spawn(move || {
                if let Err(e) = me.small_pictures(&id) {
                    log::warn!("core: small picture: {}", e.code());
                }
            });
        }
        Ok(())
    }

    // ---- asking ----

    pub async fn ask(&self, name: &str, a: &Map<String, Value>) -> Result<Value> {
        let (me, name, a) = (self.clone(), name.to_string(), a.clone());
        blocking(move || me.ask_now(&name, &a)).await
    }

    pub(crate) fn ask_now(&self, name: &str, a: &Map<String, Value>) -> Result<Value> {
        let log = &self.log;
        let s = |k: &str| a.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        let n = |k: &str| a.get(k).and_then(Value::as_u64);
        Ok(match name {
            "days" => {
                let now = log.now();
                let off = self
                    .habits
                    .read()
                    .unwrap_or_else(|e| e.into_inner())
                    .1
                    .offset(now)
                    / 60_000;
                json!({ "days": log.days(n("since").unwrap_or(0), n("until").unwrap_or(now + DAY), off)? })
            }
            "collections" => json!({ "collections": log.collections()?, "sorted": self.sorted()? }),
            "tags" => json!({ "tags": log.tags()? }),
            "storage" => keep::storage(&self.files, &keep_of(log, &log.me)?)?,
            "versions" => json!({ "versions": log.versions(&s("thing"))? }),
            "versioned" => json!({ "things": log.versioned()? }),
            "file" => json!({ "path": self.inside(&s("thing"), &s("path"))? }),
            "compare" => {
                json!({ "lines": versions::compare(&s("a"), &s("b")).into_iter().map(|(c, t)| json!([c.to_string(), t])).collect::<Vec<_>>() })
            }
            "when" => {
                let h = self.habits.read().unwrap_or_else(|e| e.into_inner()).clone();
                json!({ "when": when(&s("text"), n("now").unwrap_or_else(|| log.now()), &h.1, &h.0) })
            }
            "folder" => self.folder(&s("thing"), &s("at"), n("limit").unwrap_or(500) as usize)?,
            "where" => self.where_is(&s("thing"))?,
            "days_left" => json!({ "days": log.days_left(n("removed").unwrap_or(0)) }),
            "free" => {
                let list = keep::could_go(&self.files, &keep_of(log, &log.me)?, None)?;
                json!({ "files": list.len(), "bytes": list.iter().map(|f| f.size).sum::<u64>() })
            }
            "twice" => json!({ "groups": self.twice()? }),
            "key" => {
                // For the system's own safe, which asks for a fingerprint before it gives it back.
                json!({ "key": hex(&self.seal.key()?) })
            }
            "blocks" => self.blocks(&s("thing"))?,
            _ => return self.ask_more(name, a),
        })
    }

    /// How many receipts, tickets, codes and places there are.
    fn sorted(&self) -> Result<Value> {
        let one = |q: crate::thing::Query| -> Result<u64> {
            let mut n = 0;
            let mut before: Option<String> = None;
            loop {
                let p = log_page(&self.log, &q, before.as_deref())?;
                n += p.0;
                before = p.1;
                if before.is_none() {
                    return Ok(n);
                }
            }
        };
        let fact = |f: &str| crate::thing::Query {
            fact: Some(f.into()),
            ..Default::default()
        };
        Ok(json!({
            "receipts": one(fact("total"))?, "tickets": one(fact("seat"))?, "codes": one(fact("code"))?,
            "places": one(crate::thing::Query { kinds: ["place".to_string()].into(), ..Default::default() })?,
        }))
    }

    /// What is inside a folder, with what of it is here.
    fn folder(&self, id: &str, at: &str, limit: usize) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let f = t.files().into_iter().find(|f| f.tree).ok_or(CoreError::Missing)?;
        let tree = if f.sealed {
            hidden::tree(&self.files, &self.seal, &f.root)
        } else {
            folder::read(&self.files, &f.root)
        };
        let tree = match tree {
            Ok(t) => t,
            Err(CoreError::Missing) => {
                self.mover.need(&f.root, &[0])?;
                return Ok(json!({ "here": false, "list": [] }));
            }
            Err(e) => return Err(e),
        };
        let all = folder::list(&tree, at);
        let count = all.len();
        let list: Vec<Value> = all
            .into_iter()
            .take(limit)
            .map(|(name, n, size, e)| match e {
                Some(e) => {
                    let (have, of) = self.files.progress(&e.root).unwrap_or_default();
                    let here = if of == 0 {
                        self.files.whole(&e.root).unwrap_or(false) as u8 as f64
                    } else {
                        have as f64 / of as f64
                    };
                    json!({ "name": name, "size": size, "root": e.root, "path": e.p, "here": here })
                }
                None => json!({ "name": name, "size": size, "files": n }),
            })
            .collect();
        Ok(
            json!({ "here": true, "list": list, "count": count, "files": tree.files.len(), "size": tree.size(), "skipped": tree.skipped }),
        )
    }

    /// Where one file of a folder lies on this device, under its own name. It is fetched first when it is not here.
    fn inside(&self, id: &str, path: &str) -> Result<PathBuf> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let f = t.files().into_iter().find(|f| f.tree).ok_or(CoreError::Missing)?;
        let tree = if f.sealed {
            hidden::tree(&self.files, &self.seal, &f.root)?
        } else {
            folder::read(&self.files, &f.root)?
        };
        let e = tree
            .files
            .iter()
            .find(|e| e.p == path)
            .ok_or(CoreError::Missing)?;
        let name = path.rsplit('/').next().unwrap_or("file").to_string();
        let one = FileRef {
            name: name.clone(),
            root: e.root.clone(),
            size: e.size,
            sealed: f.sealed,
            ..Default::default()
        };
        match jobs::unlock_path(self, &one) {
            Ok(p) if f.sealed => Ok(p),
            Ok(p) => Ok(self
                .named(&[(p, one)])?
                .into_iter()
                .next()
                .map(PathBuf::from)
                .ok_or(CoreError::Missing)?),
            Err(CoreError::Missing) => {
                keep::tap(&self.files, id, Some(path), false)?;
                self.mover.poke();
                Err(CoreError::Missing)
            }
            Err(e) => Err(e),
        }
    }

    /// Which device has how much of a thing.
    fn where_is(&self, id: &str) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let (on, part) = keep::here(&self.files, id)?;
        let total: u64 = t.files().iter().map(|f| f.all.unwrap_or(0) + f.size).sum();
        let first = self.having()?;
        let stays = match t.main() {
            Some(f) => self.files.known(&f.root)?.is_some_and(|k| k.stays),
            None => false,
        };
        let problem = match t.main() {
            Some(f) => self.files.problem(&f.root)?.filter(|p| !p.starts_with("to:")),
            None => None,
        };
        let mut out =
            vec![json!({ "device": self.log.me, "part": part, "on": on, "original": t.by == self.log.me })];
        for (d, have) in first {
            let v = t.f.get(&format!("on/{d}")).cloned();
            let part = if on.is_none() {
                (d == t.by || have.contains_key(&t.by)) as u8 as f64
            } else {
                match &v {
                    Some(v) if v["all"] == json!(true) => 1.0,
                    Some(v) => (v["bytes"].as_u64().unwrap_or(0) as f64 / total.max(1) as f64).min(0.999),
                    None => 0.0,
                }
            };
            out.push(json!({ "device": d, "part": part, "on": v, "original": t.by == d }));
        }
        Ok(json!({ "devices": out, "stays": stays, "problem": problem, "size": total }))
    }

    /// Things that hold the same file, each group with the oldest first.
    fn twice(&self) -> Result<Vec<Vec<String>>> {
        let db = self.log.lock();
        let mut q = db.prepare_cached(
            "SELECT r.root, group_concat(t.id) FROM (SELECT root, item FROM roots WHERE role='main' AND size>0) r
               JOIN (SELECT * FROM things ORDER BY at) t ON t.id=r.item WHERE t.removed=0 AND t.hidden=0 GROUP BY r.root HAVING COUNT(*)>1",
        )?;
        let rows = q.query_map([], |r| r.get::<_, String>(1))?;
        let mut out = vec![];
        for r in rows {
            out.push(r?.split(',').map(str::to_string).collect());
        }
        Ok(out)
    }

    /// A saved page as blocks.
    fn blocks(&self, id: &str) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let Some(f) = t.files().into_iter().find(|f| f.role == "page") else {
            return Ok(json!({ "blocks": [] }));
        };
        let bytes = self.read(&f)?;
        Ok(json!({ "blocks": serde_json::from_slice::<Value>(&bytes)? }))
    }

    /// All bytes of a small file, hidden or not.
    pub fn read(&self, f: &FileRef) -> Result<Vec<u8>> {
        let k = self.files.known(&f.root)?.filter(|k| k.whole);
        let Some(k) = k else {
            let all: Vec<u64> = (0..pieces(f.size).clamp(1, 8)).collect();
            self.mover.need(&f.root, &all)?;
            return Err(CoreError::Missing);
        };
        if f.sealed {
            let p = hidden::open_for_now(&self.files, &self.seal, &f.root)?;
            let b = std::fs::read(&p);
            let _ = std::fs::remove_file(&p);
            return Ok(b?);
        }
        Ok(std::fs::read(k.path)?)
    }

    /// The person did something here just now. Other devices are told once a minute at most.
    pub fn using(&self) {
        let now = self.log.now();
        if now.saturating_sub(self.used_at.load(Ordering::Relaxed)) < 60_000 {
            return;
        }
        self.used_at.store(now, Ordering::Relaxed);
        let _ = self
            .log
            .set_local("using", &json!({ "device": self.log.me, "at": now }));
        for (_, c) in self.node.linked() {
            let n = self.node.clone();
            tokio::spawn(async move {
                let _ = n
                    .ask(
                        &c,
                        &Msg::Do {
                            what: json!({ "t": "using" }),
                        },
                    )
                    .await;
            });
        }
    }

    /// Hands in devices found nearby, for tests and for phones.
    pub fn near(&self, list: &[Heard]) {
        near::heard(&self.node, list);
    }
}

fn log_page(log: &Log, q: &crate::thing::Query, before: Option<&str>) -> Result<(u64, Option<String>)> {
    let p = log.things(q, before, 500)?;
    Ok((p.things.len() as u64, p.before))
}

pub(crate) async fn blocking<T: Send + 'static>(f: impl FnOnce() -> Result<T> + Send + 'static) -> Result<T> {
    tokio::task::spawn_blocking(f).await.map_err(link)?
}

fn main_root(v: &Value) -> Option<String> {
    files_of(Some(v))
        .into_iter()
        .find(|f| f.role == "main")
        .map(|f| f.root)
}

pub fn phone(kind: &str) -> bool {
    matches!(kind, "android" | "iphone" | "ipad")
}

fn kind_of_many(files: &[DropFile]) -> &'static str {
    let kinds: HashSet<&str> = files
        .iter()
        .map(|f| kind_of_file(f.name.as_deref().or(f.path.as_deref()).unwrap_or("")))
        .collect();
    match (kinds.len(), kinds.iter().next()) {
        (1, Some(k)) => k,
        _ if kinds.iter().all(|k| matches!(*k, "photo" | "video")) => "photo",
        _ => "file",
    }
}

fn ways(s: &Settings, log: &Log) -> Ways {
    Ways {
        away: s.on(log, "away"),
        relay: s.get(log, "relay").as_str().unwrap_or("").into(),
        only_relay: false,
    }
}

/// A list needs the start of long words only.
pub(crate) fn trim(t: &mut Thing) {
    for (k, most) in [("read", 300), ("text", 4000)] {
        if let Some(Value::String(s)) = t.f.get_mut(k) {
            if s.len() > most {
                *s = s.chars().take(most).collect();
            }
        }
    }
    if let Some(Value::Array(a)) = t.f.get_mut("said") {
        a.truncate(3);
    }
    t.f.retain(|k, _| !k.starts_with("ver/") && !k.starts_with("vec/") && k != "boxes");
}

pub(crate) fn empty_dirs(top: &Path) {
    for e in std::fs::read_dir(top).into_iter().flatten().flatten() {
        if e.file_type().is_ok_and(|t| t.is_dir()) {
            empty_dirs(&e.path());
            let _ = std::fs::remove_dir(e.path());
        }
    }
}
