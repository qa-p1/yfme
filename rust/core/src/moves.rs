//! Moving files between devices: from everyone who has them, two pieces at a time from each, what the
//! person waits for first. A stop at any moment loses at most the pieces on their way.
use crate::files::PIECE;
use crate::keep::{self, keep_of, Want};
use crate::node::{Msg, Node, Way};
use crate::settings::Settings;
use crate::{folder, held, link, CoreError, Result};
use iroh::endpoint::Connection;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Notify;

/// Over a relay, larger files wait for a direct way or for the person's word.
pub const RELAY_UP_TO: u64 = 50 * 1024 * 1024;
const PER_DEVICE: usize = 2;
/// Small files travel in one question, so more of them can be on their way at once.
const SMALL_AT_ONCE: usize = 8;
const SMALL_FILE: u64 = 1024 * 1024;
const AT_ONCE: usize = 500;

/// What the system says about this device's network and battery.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Around {
    /// On Wi-Fi or a cable, not on paid mobile data.
    pub wifi: bool,
    /// 0 to 100.
    pub battery: u8,
    pub charging: bool,
}

impl Default for Around {
    fn default() -> Self {
        Around {
            wifi: true,
            battery: 100,
            charging: true,
        }
    }
}

/// One line on the Transfers page.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Transfer {
    pub id: String,
    pub thing: String,
    pub title: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub to: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub from: Option<String>,
    pub done: u64,
    pub size: u64,
    pub speed: u64,
    pub way: Way,
    /// `moving`, `waiting`, `paused`, `failed`, `done`.
    pub state: String,
    /// Why it waits or failed: `asleep`, `relay`, `wifi`, `battery`, or a failure code.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub problem: Option<String>,
}

struct Move {
    want: Want,
    holders: HashMap<String, u64>,
    /// Pieces not yet asked for. None: the list is not here yet.
    left: Option<VecDeque<u64>>,
    flying: HashSet<u64>,
    /// The list of pieces is being asked for.
    listing: bool,
    came: Arc<AtomicU64>,
    speed: (Instant, u64, f64),
    from: Option<String>,
    problem: Option<&'static str>,
    not_before: Option<Instant>,
    done: Option<Instant>,
}

#[derive(Default)]
struct State {
    order: Vec<String>,
    moves: HashMap<String, Move>,
    /// Pieces a player waits for, the most pressing first.
    urgent: VecDeque<(String, u64)>,
    paused: HashSet<String>,
    all_paused: bool,
    around: Around,
    /// When a device was last asked what it has.
    asked: HashMap<(String, String), Instant>,
    /// Connections that have their workers.
    worked: HashSet<usize>,
    dirty: BTreeMap<String, Instant>,
    counted: HashMap<String, Instant>,
}

pub struct Inner {
    pub node: Node,
    settings: Arc<Settings>,
    state: Mutex<State>,
    wake: Notify,
    work: Notify,
    /// A piece arrived. `serve.rs` waits for this.
    pub arrived: Notify,
    /// Called with things whose files changed here.
    hook: Mutex<Option<Hook>>,
    /// Something was hidden, removed or changed: files that nothing speaks of any more may be here.
    pub sweep: std::sync::atomic::AtomicBool,
    task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

type Hook = Arc<dyn Fn(Vec<String>) + Send + Sync>;

#[derive(Clone)]
pub struct Mover(Arc<Inner>);

impl std::ops::Deref for Mover {
    type Target = Inner;
    fn deref(&self) -> &Inner {
        &self.0
    }
}

enum Job {
    List(Want),
    Small(Want),
    Piece(String, u64, Arc<AtomicU64>),
}

/// What freeing space did.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Freed {
    pub files: u64,
    pub bytes: u64,
    /// Files that stayed, because no other device said that it has them.
    pub kept: u64,
}

impl Mover {
    pub fn start(node: Node, settings: Arc<Settings>) -> Mover {
        let paused = node.log.local("paused").ok().flatten().unwrap_or_default();
        let m = Mover(Arc::new(Inner {
            node,
            settings,
            state: Mutex::new(State {
                all_paused: paused["all"].as_bool().unwrap_or(false),
                paused: serde_json::from_value(paused["roots"].clone()).unwrap_or_default(),
                ..Default::default()
            }),
            wake: Notify::new(),
            work: Notify::new(),
            arrived: Notify::new(),
            hook: Mutex::new(None),
            sweep: Default::default(),
            task: Mutex::new(None),
        }));
        *held(&m.task) = Some(tokio::spawn(m.clone().run()));
        m
    }

    pub fn stop(&self) {
        if let Some(t) = held(&self.task).take() {
            t.abort();
        }
        *held(&self.hook) = None;
        self.work.notify_waiters();
    }

    pub fn on(&self, h: Hook) {
        *held(&self.hook) = Some(h);
    }

    fn changed(&self, things: Vec<String>) {
        let h = held(&self.hook).clone();
        if let Some(h) = h {
            h(things);
        }
    }

    /// Something changed: a new thing, a device that came, a setting. Plans again soon.
    pub fn poke(&self) {
        self.wake.notify_one();
    }

    pub fn set_around(&self, a: Around) {
        held(&self.state).around = a;
        self.poke();
        self.work.notify_waiters();
    }

    /// Something moves, or the numbers on the Transfers page still change.
    pub fn busy(&self) -> bool {
        held(&self.state)
            .moves
            .values()
            .any(|m| !m.flying.is_empty() || m.listing)
            || !held(&self.node.sending).is_empty()
    }

    pub fn all_paused(&self) -> bool {
        held(&self.state).all_paused
    }

    pub fn around(&self) -> Around {
        held(&self.state).around
    }

    /// Stops or goes on with one transfer or all of them, also after a restart.
    pub fn pause(&self, id: Option<&str>, paused: bool) -> Result<()> {
        let v = {
            let mut s = held(&self.state);
            match id {
                None => {
                    s.all_paused = paused;
                    if !paused {
                        s.paused.clear();
                    }
                }
                Some(id) if paused => {
                    s.paused.insert(id.to_string());
                }
                Some(id) => {
                    s.paused.remove(id);
                }
            }
            serde_json::json!({ "all": s.all_paused, "roots": s.paused })
        };
        self.node.log.set_local("paused", &v)?;
        self.poke();
        self.work.notify_waiters();
        Ok(())
    }

    /// Tries again at once.
    pub fn retry(&self, id: &str) {
        let mut s = held(&self.state);
        if let Some(m) = s.moves.get_mut(id) {
            m.problem = None;
            m.not_before = None;
            m.holders.clear();
        }
        s.asked.retain(|(_, r), _| r != id);
        drop(s);
        self.poke();
    }

    /// Also over a relay.
    pub fn anyway(&self, id: &str) -> Result<()> {
        self.node.log.lock().execute(
            "INSERT INTO wants VALUES(?1,?2,1) ON CONFLICT(root) DO UPDATE SET anyway=1",
            rusqlite::params![id, self.node.log.now()],
        )?;
        self.poke();
        Ok(())
    }

    /// A player or a page needs these pieces now.
    pub fn need(&self, root: &str, at: &[u64]) -> Result<()> {
        if self.node.files.whole(root)? {
            return Ok(());
        }
        let mut s = held(&self.state);
        if !s.moves.contains_key(root) {
            drop(s);
            let w = keep::want(&self.node.files, root)?.ok_or(CoreError::Missing)?;
            s = held(&self.state);
            s.moves.entry(root.to_string()).or_insert_with(|| Move::new(w));
            s.order.insert(0, root.to_string());
        }
        s.urgent.retain(|(r, i)| r != root || !at.contains(i));
        for i in at.iter().rev() {
            s.urgent.push_front((root.to_string(), *i));
        }
        drop(s);
        self.poke();
        self.work.notify_waiters();
        Ok(())
    }

    /// The reader went away: nothing more is fetched for it.
    pub fn no_need(&self, root: &str) {
        held(&self.state).urgent.retain(|(r, _)| r != root);
        self.poke();
    }

    /// Something about a thing's files here changed. Its `on/` is written soon, once a minute at most.
    pub fn dirty(&self, things: impl IntoIterator<Item = String>) {
        let mut s = held(&self.state);
        for t in things {
            s.dirty.entry(t).or_insert_with(Instant::now);
        }
    }

    async fn run(self) {
        loop {
            let busy = {
                let s = held(&self.state);
                s.moves.values().any(|m| m.done.is_none()) || !s.dirty.is_empty()
            };
            let wait = Duration::from_secs(if busy { 1 } else { 30 });
            tokio::select! {
                _ = self.wake.notified() => {}
                _ = tokio::time::sleep(wait) => {}
            }
            let t = Instant::now();
            let me = self.clone();
            let _ = tokio::task::spawn_blocking(move || {
                if let Err(e) = me.plan() {
                    log::warn!("moves: {}", e.code());
                }
                me.count_dirty();
                if me.sweep.swap(false, Ordering::Relaxed) {
                    if let Err(e) = keep::sweep(&me.node.files) {
                        log::warn!("moves: sweep: {}", e.code());
                    }
                }
            })
            .await;
            self.look_around();
            // With very many things, planning takes a while. It never takes more than a tenth of the time.
            tokio::time::sleep((t.elapsed() * 10).clamp(Duration::from_millis(20), Duration::from_secs(10)))
                .await;
        }
    }

    fn plan(&self) -> Result<()> {
        let k = keep_of(&self.node.log, &self.node.id())?;
        let wants = keep::wanted(&self.node.files, &k, AT_ONCE)?;
        let mut s = held(&self.state);
        let urgent: HashSet<String> = s.urgent.iter().map(|x| x.0.clone()).collect();
        let names: HashSet<&str> = wants.iter().map(|w| w.root.as_str()).collect();
        let keep_done = Duration::from_secs(10);
        s.moves.retain(|r, m| {
            names.contains(r.as_str())
                || urgent.contains(r)
                || !m.flying.is_empty()
                || m.done.is_some_and(|t| t.elapsed() < keep_done)
        });
        s.order = wants.iter().map(|w| w.root.clone()).collect();
        for w in wants {
            match s.moves.get_mut(&w.root) {
                Some(m) => {
                    m.done = None;
                    m.want = w;
                }
                None => {
                    s.moves.insert(w.root.clone(), Move::new(w));
                }
            }
        }
        for r in urgent {
            if !s.order.contains(&r) {
                s.order.insert(0, r);
            }
        }
        let roots: HashSet<String> = s.moves.keys().cloned().collect();
        s.asked.retain(|(_, r), _| roots.contains(r));
        Ok(())
    }

    fn count_dirty(&self) {
        let now = Instant::now();
        let minute = Duration::from_secs(60);
        let due: Vec<String> = {
            let s = held(&self.state);
            s.dirty.keys().take(200).cloned().collect()
        };
        for t in due {
            let all = keep::here(&self.node.files, &t)
                .map(|(on, _)| on.is_some_and(|o| o.all))
                .unwrap_or(false);
            let waits = held(&self.state)
                .counted
                .get(&t)
                .is_some_and(|x| now.duration_since(*x) < minute);
            if waits && !all {
                continue;
            }
            match keep::count(&self.node.files, &t) {
                Ok(true) => {
                    held(&self.state).counted.insert(t.clone(), now);
                    self.node.nudge();
                    self.changed(vec![t.clone()]);
                }
                Ok(false) => {}
                Err(e) => log::warn!("moves: count: {}", e.code()),
            }
            held(&self.state).dirty.remove(&t);
        }
        held(&self.state)
            .counted
            .retain(|_, x| now.duration_since(*x) < minute);
    }

    /// Asks each connected device which of the wanted files it has, and puts workers on it.
    fn look_around(&self) {
        for (dev, c) in self.node.linked() {
            let ask: Vec<String> = {
                let mut s = held(&self.state);
                let now = Instant::now();
                let roots: Vec<String> = s
                    .order
                    .iter()
                    .filter(|r| {
                        s.asked.get(&(dev.clone(), r.to_string())).is_none_or(|t| {
                            now.duration_since(*t) > Duration::from_secs(20)
                                && !s.moves.get(*r).is_some_and(|m| m.holders.contains_key(&dev))
                        })
                    })
                    .cloned()
                    .collect();
                for r in &roots {
                    s.asked.insert((dev.clone(), r.clone()), now);
                }
                if s.worked.insert(c.stable_id()) {
                    for slot in 0..SMALL_AT_ONCE {
                        tokio::spawn(self.clone().worker(dev.clone(), c.clone(), slot));
                    }
                }
                roots
            };
            if !ask.is_empty() {
                let (me, dev) = (self.clone(), dev.clone());
                tokio::spawn(async move {
                    match me.node.ask(&c, &Msg::Who { roots: ask.clone() }).await {
                        Ok(Msg::Has { roots }) => {
                            let mut s = held(&me.state);
                            for (r, n) in roots {
                                if let Some(m) = s.moves.get_mut(&r) {
                                    m.holders.insert(dev.clone(), n);
                                }
                            }
                            drop(s);
                            me.work.notify_waiters();
                        }
                        _ => {
                            let mut s = held(&me.state);
                            for r in ask {
                                s.asked.remove(&(dev.clone(), r));
                            }
                        }
                    }
                });
            }
        }
    }

    /// Why this file may not move now from this device. None: it may.
    fn stopped(&self, s: &State, m: &Move, way: Way) -> Option<&'static str> {
        let a = s.around;
        let log = &self.node.log;
        if s.all_paused || s.paused.contains(&m.want.root) {
            return Some("paused");
        }
        let low = self.settings.get(log, "low_battery").as_u64().unwrap_or(20);
        if !a.charging
            && (a.battery as u64) < low
            && self.settings.on(log, "pause_low_battery")
            && !m.want.tapped
        {
            return Some("battery");
        }
        let big = self.settings.get(log, "big_from").as_u64().unwrap_or(keep::SMALL);
        if !a.wifi && m.want.size > big && self.settings.on(log, "big_on_wifi") && !m.want.anyway {
            return Some("wifi");
        }
        if way == Way::Relay && m.want.size > RELAY_UP_TO && !m.want.anyway {
            return Some("relay");
        }
        None
    }

    fn pick(&self, dev: &str, slot: usize) -> Option<Job> {
        let way = self.node.way(dev);
        let mut s = held(&self.state);
        let s = &mut *s;
        let now = Instant::now();
        // What a player waits for goes before everything, also when all is paused.
        let mut at = 0;
        while at < s.urgent.len() {
            let (root, i) = s.urgent[at].clone();
            let Some(m) = s.moves.get_mut(&root).filter(|m| m.holders.contains_key(dev)) else {
                at += 1;
                continue;
            };
            if m.left.is_none() {
                match self.load(m) {
                    Some(job) => return Some(job),
                    None => {
                        at += 1;
                        continue;
                    }
                }
            }
            let left = m.left.get_or_insert_default();
            if let Some(n) = left.iter().position(|x| *x == i) {
                left.remove(n);
                m.flying.insert(i);
                m.from = Some(dev.into());
                s.urgent.remove(at);
                return Some(Job::Piece(root, i, m.came.clone()));
            }
            if m.flying.contains(&i) {
                at += 1;
            } else {
                s.urgent.remove(at);
            }
        }
        for n in 0..s.order.len() {
            let root = &s.order[n];
            let Some(m) = s.moves.get(root) else { continue };
            if !m.holders.contains_key(dev) || m.done.is_some() || m.not_before.is_some_and(|t| t > now) {
                continue;
            }
            if slot >= PER_DEVICE && m.want.size > SMALL_FILE {
                continue;
            }
            if self.stopped(s, m, way).is_some() {
                continue;
            }
            let root = root.clone();
            let Some(m) = s.moves.get_mut(&root) else { continue };
            m.problem = None;
            if m.left.is_none() {
                match self.load(m) {
                    Some(job) => {
                        m.from = Some(dev.into());
                        return Some(job);
                    }
                    None if m.left.is_none() => continue,
                    None => {}
                }
            }
            if let Some(i) = m.left.get_or_insert_default().pop_front() {
                m.flying.insert(i);
                m.from = Some(dev.into());
                return Some(Job::Piece(root, i, m.came.clone()));
            }
        }
        None
    }

    /// Finds out which pieces of a file are missing, or that its list is.
    fn load(&self, m: &mut Move) -> Option<Job> {
        let files = &self.node.files;
        match files.known(&m.want.root) {
            Ok(Some(k)) if k.whole => {
                m.done.get_or_insert_with(Instant::now);
                None
            }
            Ok(Some(_)) => {
                m.left = files.wanted(&m.want.root).ok().map(VecDeque::from);
                if let Some(l) = m.left.as_mut() {
                    l.retain(|i| !m.flying.contains(i));
                }
                None
            }
            Ok(None) if !m.listing => {
                m.listing = true;
                Some(if m.want.size <= PIECE as u64 {
                    Job::Small(m.want.clone())
                } else {
                    Job::List(m.want.clone())
                })
            }
            _ => None,
        }
    }

    async fn worker(self, dev: String, c: Connection, slot: usize) {
        loop {
            let more = self.work.notified();
            tokio::pin!(more);
            more.as_mut().enable();
            if c.close_reason().is_some() {
                break;
            }
            let Some(job) = self.pick(&dev, slot) else {
                tokio::select! {
                    _ = more => {}
                    _ = c.closed() => break,
                    _ = tokio::time::sleep(Duration::from_secs(5)) => {}
                }
                continue;
            };
            self.do_job(&dev, &c, job).await;
        }
        if slot == 0 {
            let mut s = held(&self.state);
            s.worked.remove(&c.stable_id());
            for m in s.moves.values_mut() {
                m.holders.remove(&dev);
            }
            s.asked.retain(|(d, _), _| *d != dev);
        }
        self.poke();
    }

    async fn do_job(&self, dev: &str, c: &Connection, job: Job) {
        let (root, piece, out) = match job {
            Job::List(w) => (
                w.root.clone(),
                None,
                self.node.get_list(c, &w.root, &w.name).await,
            ),
            Job::Small(w) => (w.root.clone(), None, self.small(c, &w).await),
            Job::Piece(root, i, came) => {
                let out = self.node.get_piece(c, &root, i, &came).await;
                (root, Some(i), out)
            }
        };
        let whole = match &out {
            Ok(()) => {
                let (me, r) = (self.clone(), root.clone());
                match tokio::task::spawn_blocking(move || me.finish(&r))
                    .await
                    .map_err(link)
                {
                    Ok(Ok(x)) => Ok(x),
                    Ok(Err(e)) | Err(e) => Err(e),
                }
            }
            Err(_) => Ok(false),
        };
        self.after(dev, &root, piece, &out, &whole);
        if out.is_ok() {
            self.arrived.notify_waiters();
            if let Ok(true) = whole {
                self.poke();
            }
        } else {
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
        self.work.notify_waiters();
    }

    fn after(&self, dev: &str, root: &str, piece: Option<u64>, out: &Result<()>, whole: &Result<bool>) {
        let mut s = held(&self.state);
        if let Some(m) = s.moves.get_mut(root) {
            match piece {
                Some(i) => {
                    m.flying.remove(&i);
                    if out.is_err() {
                        if let Some(l) = m.left.as_mut() {
                            l.push_front(i);
                        }
                    }
                }
                None => m.listing = false,
            }
            match out.as_ref().err().or(whole.as_ref().err()) {
                None => {
                    if let Ok(true) = whole {
                        m.done = Some(Instant::now());
                    }
                }
                // It is not there, or not what it was: another device may have it.
                Some(
                    CoreError::Missing | CoreError::Damaged | CoreError::Changed | CoreError::Refused(_),
                ) => {
                    m.holders.remove(dev);
                    if m.holders.is_empty() {
                        m.problem = Some("not_found");
                    }
                }
                Some(CoreError::Link(_)) => {}
                Some(e) => {
                    // This disk is full or may not be written: it goes on by itself when there is room.
                    m.problem = Some(e.code());
                    m.not_before = Some(Instant::now() + Duration::from_secs(20));
                }
            }
        }
    }

    /// A file of one piece: its list can be worked out from its bytes, so one question is enough.
    async fn small(&self, c: &Connection, w: &Want) -> Result<()> {
        let files = self.node.files.clone();
        if w.size == 0 {
            return files.expect(&w.root, 0, &[], &w.name);
        }
        let (_s, mut r, Msg::Sending { bytes }) = self
            .node
            .put(
                c,
                &Msg::Piece {
                    root: w.root.clone(),
                    i: 0,
                    have: 0,
                },
            )
            .await?
        else {
            return Err(CoreError::Damaged);
        };
        if bytes != w.size {
            return Err(CoreError::Damaged);
        }
        let b = crate::node::raw(&mut r, bytes as usize).await?;
        let w = w.clone();
        tokio::task::spawn_blocking(move || {
            files.expect(&w.root, w.size, blake3::hash(&b).as_bytes(), &w.name)?;
            files.put_piece(&w.root, 0, &b)
        })
        .await
        .map_err(link)?
    }

    /// After a piece: is the file whole? Then it gets its name and its things know.
    fn finish(&self, root: &str) -> Result<bool> {
        let files = &self.node.files;
        let (n, of) = files.progress(root)?;
        let things = files.log.things_of(root)?;
        if n < of {
            self.dirty(things);
            return Ok(false);
        }
        if files.whole(root)? {
            return Ok(true);
        }
        if !files.finish(root)? {
            return Ok(false);
        }
        let tree: bool = files.log.lock().query_row(
            "SELECT EXISTS(SELECT 1 FROM roots WHERE root=?1 AND tree=1)",
            [root],
            |r| r.get(0),
        )?;
        if tree {
            if let Err(e) = folder::learn(files, root) {
                log::warn!("moves: a folder's list is no good: {}", e.code());
            }
        }
        self.dirty(things.clone());
        self.changed(things);
        Ok(true)
    }

    /// Everything that moves or waits, for the Transfers page and the cards.
    pub fn transfers(&self) -> Vec<Transfer> {
        let linked: HashSet<String> = self.node.linked().into_iter().map(|x| x.0).collect();
        let files = &self.node.files;
        let title = |thing: &str| {
            files
                .log
                .thing(thing)
                .ok()
                .flatten()
                .map(|t| if t.yes("sealed") { String::new() } else { t.name() })
                .unwrap_or_default()
        };
        let mut out = vec![];
        let mut s = held(&self.state);
        let order = s.order.clone();
        let mut roots: Vec<String> = order;
        roots.extend(
            s.moves
                .iter()
                .filter(|(_, m)| m.done.is_some())
                .map(|(r, _)| r.clone()),
        );
        let mut seen = HashSet::new();
        for root in roots {
            if !seen.insert(root.clone()) || out.len() > 200 {
                continue;
            }
            let Some(m) = s.moves.get(&root) else { continue };
            if m.want.role == "thumb" || (m.want.tree && m.want.size < SMALL_FILE) {
                continue;
            }
            let way = m.from.as_ref().map(|d| self.node.way(d)).unwrap_or_default();
            let ways: Vec<Way> = m.holders.keys().map(|d| self.node.way(d)).collect();
            let stop = if m.holders.is_empty() {
                None
            } else {
                let best = if ways.iter().any(|w| *w != Way::Relay) {
                    Way::Direct
                } else {
                    Way::Relay
                };
                self.stopped(&s, m, best)
            };
            let paused = s.all_paused || s.paused.contains(&root);
            let (n, _) = files.progress(&root).unwrap_or_default();
            let (state, problem) = if m.done.is_some() {
                ("done", None)
            } else if paused {
                ("paused", None)
            } else if let Some(p) = m.problem {
                ("failed", Some(p))
            } else if let Some(p) = stop {
                ("waiting", Some(p))
            } else if m.holders.is_empty() {
                ("waiting", Some("asleep"))
            } else {
                ("moving", None)
            };
            out.push(Transfer {
                id: root.clone(),
                thing: m.want.thing.clone(),
                title: if m.want.role == "in" {
                    m.want.name.clone()
                } else {
                    title(&m.want.thing)
                },
                from: m.from.clone().or_else(|| self.likely(&m.want.thing)),
                done: if m.done.is_some() {
                    m.want.size
                } else {
                    (n * PIECE as u64).min(m.want.size)
                },
                size: m.want.size,
                way,
                state: state.into(),
                problem: problem.map(str::to_string),
                speed: 0,
                to: None,
            });
        }
        // The speed is the bytes that came since the last look, smoothed over a few seconds.
        let now = Instant::now();
        for t in out.iter_mut() {
            if let Some(m) = s.moves.get_mut(&t.id) {
                let (at, was, v) = m.speed;
                let dt = now.duration_since(at).as_secs_f64();
                if dt > 0.4 {
                    let n = m.came.load(Ordering::Relaxed);
                    let new = (n - was) as f64 / dt;
                    let v = if v == 0.0 { new } else { v * 0.6 + new * 0.4 };
                    m.speed = (now, n, v);
                }
                if t.state == "moving" {
                    t.speed = m.speed.2 as u64;
                }
            }
        }
        drop(s);
        let mut sending = held(&self.node.sending);
        sending.retain(|_, x| x.at.elapsed() < Duration::from_secs(20));
        for ((dev, root), x) in sending.iter() {
            let Some(thing) = files.log.things_of(root).ok().and_then(|t| t.into_iter().next()) else {
                continue;
            };
            let Some(k) = files.known(root).ok().flatten() else {
                continue;
            };
            if k.size <= SMALL_FILE {
                continue;
            }
            let quiet = x.at.elapsed() > Duration::from_secs(5);
            let done = x.done >= x.of;
            if quiet && !done {
                continue; // it went another way, or the other side stopped
            }
            out.push(Transfer {
                id: format!("{root}>{dev}"),
                title: title(&thing),
                thing,
                to: Some(dev.clone()),
                from: None,
                done: (x.done * PIECE as u64).min(k.size),
                size: k.size,
                speed: if done { 0 } else { x.speed() },
                way: if linked.contains(dev) {
                    self.node.way(dev)
                } else {
                    Way::None
                },
                state: if done { "done" } else { "moving" }.into(),
                problem: None,
            });
        }
        out
    }

    /// The device that most likely has it: the one that dropped it, or one that says so.
    fn likely(&self, thing: &str) -> Option<String> {
        let t = self.node.log.thing(thing).ok().flatten()?;
        let me = self.node.id();
        t.f.iter()
            .filter_map(|(k, v)| {
                k.strip_prefix("on/")
                    .filter(|d| *d != me && v["all"].as_bool() == Some(true))
                    .map(str::to_string)
            })
            .next()
            .or(Some(t.by).filter(|b| *b != me))
    }

    /// Lets go of files here that other devices keep. Each one only after one of them said yes.
    pub async fn free(&self, list: Vec<keep::Free>) -> Result<Freed> {
        let mut out = Freed::default();
        let mut things: HashSet<String> = HashSet::new();
        for f in list {
            match self.let_go(&f.root).await {
                Ok(bytes) => {
                    out.files += 1;
                    out.bytes += bytes;
                }
                Err(_) => out.kept += 1,
            }
            things.insert(f.thing);
        }
        let me = self.clone();
        let all: Vec<String> = things.into_iter().collect();
        let list = all.clone();
        tokio::task::spawn_blocking(move || {
            for t in &all {
                let _ = keep::count(&me.node.files, t);
            }
        })
        .await
        .map_err(link)?;
        self.node.nudge();
        self.changed(list);
        Ok(out)
    }

    async fn let_go(&self, root: &str) -> Result<u64> {
        let node = &self.node;
        if !node.asking.begin(root) {
            return Err(CoreError::NoCopy);
        }
        for (_, c) in node.linked() {
            if let Ok(Msg::Yes) = node.ask(&c, &Msg::KeepAsk { root: root.into() }).await {
                let mut bytes = Ok(0);
                let (files, r) = (node.files.clone(), root.to_string());
                let gone = node.asking.commit(root, || {
                    let _ = files.log.lock().execute("DELETE FROM wants WHERE root=?1", [&r]);
                    bytes = files.forget(&r);
                });
                return if gone { bytes } else { Err(CoreError::NoCopy) };
            }
        }
        node.asking.end(root);
        Err(CoreError::NoCopy)
    }

    /// Lets go by itself: what is older than this device keeps, or what is over its limit.
    pub async fn tidy(&self) -> Result<Freed> {
        let k = keep_of(&self.node.log, &self.node.id())?;
        let used = self.node.files.used()?;
        let over = if k.limit > 0 {
            used.saturating_sub(k.limit)
        } else {
            0
        };
        if k.mode != "recent" && over == 0 {
            return Ok(Freed::default());
        }
        let mut list = keep::could_go(&self.node.files, &k, None)?;
        if k.mode != "recent" {
            let mut sum = 0;
            list.retain(|f| {
                let take = sum < over;
                sum += f.size;
                take
            });
        }
        if list.is_empty() {
            return Ok(Freed::default());
        }
        self.free(list).await
    }

    /// Waits until a file is whole here. For tests and for the command line.
    pub async fn wait_whole(&self, root: &str, most: Duration) -> Result<()> {
        let until = Instant::now() + most;
        loop {
            let more = self.arrived.notified();
            if self.node.files.whole(root)? {
                return Ok(());
            }
            if Instant::now() > until {
                return Err(CoreError::Missing);
            }
            let _ = tokio::time::timeout(Duration::from_millis(500), more).await;
        }
    }
}

impl Move {
    fn new(want: Want) -> Move {
        Move {
            want,
            holders: HashMap::new(),
            left: None,
            flying: HashSet::new(),
            listing: false,
            came: Arc::new(AtomicU64::new(0)),
            speed: (Instant::now(), 0, 0.0),
            from: None,
            problem: None,
            not_before: None,
            done: None,
        }
    }
}

impl crate::node::Sent {
    fn speed(&self) -> u64 {
        (self.bytes as f64 / self.since.elapsed().as_secs_f64().max(0.5)) as u64
    }
}
