//! One device on the network. `iroh` gives the encrypted link, finds the way through home routers, and
//! knows the other side by its key. This file decides who may talk and what is said.
use crate::files::{pieces, valid_root, Files, PIECE};
use crate::log::{Have, Log, Op};
use crate::pair::{proof, same, Offer, Typed};
use crate::place::Handing;
use crate::seal::{Seal, Wrapped};
use crate::{held, hex, link, unhex, CoreError, Result, PROTOCOL};
use iroh::address_lookup::MemoryLookup;
use iroh::endpoint::{presets, Connection, RecvStream, SendStream};
use iroh::{Endpoint, EndpointAddr, EndpointId, RelayMode, RelayUrl, SecretKey};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::net::{IpAddr, SocketAddr};
use std::str::FromStr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant};
use tokio::sync::{oneshot, Notify, Semaphore};
use tokio::time::timeout;

pub const PAIR: &[u8] = b"yfme/1/pair";
pub const TALK: &[u8] = b"yfme/1";
pub const GIFT: &[u8] = b"yfme/1/gift";
pub const MAX: usize = 32 * 1024 * 1024;
const BATCH: usize = 2000;
/// A stream on which nothing comes for this long is over.
const SILENCE: Duration = Duration::from_secs(30);
/// How long a person has to answer "Put both chats together?".
const PATIENCE: Duration = Duration::from_secs(300);
const STREAMS: usize = 32;
const PAIRING: usize = 4;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "t", rename_all = "snake_case")]
pub enum Msg {
    JoinQr {
        name: String,
        #[serde(default)]
        kind: String,
        #[serde(default)]
        things: u64,
        proof: String,
    },
    JoinCode {
        name: String,
        #[serde(default)]
        kind: String,
        #[serde(default)]
        things: u64,
        spake: String,
    },
    CodeAnswer {
        spake: String,
    },
    CodeProof {
        proof: String,
    },
    Welcome {
        name: String,
        #[serde(default)]
        kind: String,
        #[serde(default)]
        things: u64,
        proof: String,
        /// The chat's key, sealed under the key of this pairing.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        key: Option<String>,
        /// Or, when it is locked, the key as the PIN opens it.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        wrapped: Option<Wrapped>,
        /// Which key it is, without saying the key.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        key_id: Option<String>,
    },
    /// The person agreed on the joining device, or not.
    Joined {
        yes: bool,
    },
    Sync {
        have: Have,
    },
    Ops {
        have: Have,
        ops: Vec<Op>,
        more: bool,
    },
    List {
        root: String,
    },
    Listed {
        size: u64,
        bytes: u64,
    },
    /// `have` is how many pieces the asker has, for the progress on this side.
    Piece {
        root: String,
        i: u64,
        #[serde(default)]
        have: u64,
    },
    Sending {
        bytes: u64,
    },
    Who {
        roots: Vec<String>,
    },
    Has {
        roots: BTreeMap<String, u64>,
    },
    KeepAsk {
        root: String,
    },
    Nudge {
        have: Have,
        #[serde(default)]
        now: u64,
    },
    Do {
        what: Value,
    },
    JobAsk {
        thing: String,
        job: String,
    },
    /// From a device that took the place of one of the person's (`place.rs`).
    Place {
        row: Vec<Handing>,
        name: String,
        #[serde(default)]
        kind: String,
    },
    /// Asked by a device whose copy of the chat's key is an old one.
    Key,
    KeyIs {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        key: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        wrapped: Option<Wrapped>,
    },
    /// Only on the gift link: what is this, and its secret.
    Gift {
        secret: String,
    },
    Given {
        thing: Value,
    },
    Yes,
    Ok,
    No {
        why: String,
    },
    Done,
    #[serde(other)]
    Unknown,
}

pub async fn say(s: &mut SendStream, m: &Msg) -> Result<()> {
    let b = serde_json::to_vec(m)?;
    let mut out = (b.len() as u32).to_be_bytes().to_vec();
    out.extend(b);
    timeout(SILENCE, s.write_all(&out))
        .await
        .map_err(link)?
        .map_err(link)
}

pub async fn hear(r: &mut RecvStream) -> Result<Msg> {
    hear_for(r, SILENCE).await
}

async fn hear_for(r: &mut RecvStream, wait: Duration) -> Result<Msg> {
    let mut n = [0u8; 4];
    timeout(wait, r.read_exact(&mut n))
        .await
        .map_err(link)?
        .map_err(link)?;
    let n = u32::from_be_bytes(n) as usize;
    if n > MAX {
        return Err(CoreError::Refused("too long"));
    }
    match serde_json::from_slice(&raw(r, n).await?)? {
        Msg::No { why } => Err(match why.as_str() {
            "gone" => CoreError::Gone,
            "code" => CoreError::WrongCode,
            "old" => CoreError::OldCode,
            "version" => CoreError::Refused("version"),
            "refused" => CoreError::Refused("refused"),
            "paused" => CoreError::Refused("paused"),
            _ => CoreError::Missing,
        }),
        m => Ok(m),
    }
}

pub async fn raw(r: &mut RecvStream, n: usize) -> Result<Vec<u8>> {
    // Grows as the bytes come: a false length costs nothing.
    let mut b = Vec::with_capacity(n.min(1 << 20));
    while b.len() < n {
        let mut part = vec![0u8; (n - b.len()).min(1 << 20)];
        timeout(SILENCE, r.read_exact(&mut part))
            .await
            .map_err(link)?
            .map_err(link)?;
        b.extend(part);
    }
    Ok(b)
}

/// How two devices are connected right now.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Way {
    #[default]
    None,
    Nearby,
    Direct,
    Relay,
}

/// A device in the same network that shows its pairing page.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Nearby {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub kind: String,
    #[serde(default)]
    pub addrs: Vec<SocketAddr>,
}

/// What happens on the link and matters to the rest of the core.
#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    /// These items changed because another device said so.
    Changed(Vec<String>),
    /// A device came or went, or the way to it changed.
    Links,
    /// The offer was used, changed or ran out.
    Offer,
    /// This device was removed from the chat and has to forget it.
    Gone,
    /// Two chats could become one. Answered with `answer_join`.
    AskJoin { name: String, theirs: u64, ours: u64 },
    /// A new device is in.
    Paired { id: String },
    /// Another device wants something done here.
    Do { from: String, what: Value },
}

pub type Hook = Arc<dyn Fn(Event) + Send + Sync>;
/// Asked before this device does a job for another one.
pub type JobHook = Arc<dyn Fn(&str, &str) -> bool + Send + Sync>;
/// Answers on the gift link.
/// Gets the secret and the device that asks.
pub type GiftHook = Arc<dyn Fn(&str, &str) -> Option<(Value, HashSet<String>)> + Send + Sync>;

pub struct Link {
    pub conn: Connection,
    /// Both sides may dial at the same moment. The one that the smaller id made is used; it is this one.
    pub first: bool,
    pub since: Instant,
    /// Milliseconds their clock is ahead of ours.
    pub ahead: i64,
}

/// Pieces that went to another device, for the progress on the sending side.
#[derive(Clone, Debug)]
pub struct Sent {
    pub done: u64,
    pub of: u64,
    pub bytes: u64,
    pub since: Instant,
    pub at: Instant,
}

pub struct Inner {
    pub log: Arc<Log>,
    pub files: Arc<Files>,
    pub seal: Arc<Seal>,
    name: RwLock<String>,
    kind: String,
    key: SecretKey,
    ep: RwLock<Endpoint>,
    lookup: MemoryLookup,
    pub offer: Mutex<Option<Offer>>,
    pub links: Mutex<HashMap<String, Vec<Link>>>,
    pub nearby: Mutex<Vec<Nearby>>,
    answer: Mutex<Option<oneshot::Sender<bool>>>,
    hook: RwLock<Option<Hook>>,
    pub job_hook: RwLock<Option<JobHook>>,
    gift_hook: RwLock<Option<GiftHook>>,
    /// Counts the gifts, so that a line that was opened for an older one gives nothing more.
    gift_turn: AtomicU64,
    /// How many wrong codes came. Each one makes the next answer slower.
    wrong: AtomicU64,
    /// Pieces sent, for tests and for the speed on screen.
    pub sent: AtomicU64,
    pub sending: Mutex<HashMap<(String, String), Sent>>,
    /// What the person paused on its way to another device, as `<thing>><device>`.
    held_back: RwLock<HashSet<String>>,
    /// The questions this device has open about letting go of its own files.
    pub asking: crate::keep::Asking,
    keepers: Mutex<HashSet<String>>,
    wake: Notify,
    tell: Notify,
    paused: AtomicBool,
    /// The addresses of this device when it was last in front, and since when it is not.
    was: Mutex<(Vec<IpAddr>, Option<Instant>)>,
    closed: AtomicBool,
    pairing: Arc<Semaphore>,
}

#[derive(Clone)]
pub struct Node(pub Arc<Inner>);

impl std::ops::Deref for Node {
    type Target = Inner;
    fn deref(&self) -> &Inner {
        &self.0
    }
}

/// Which ways a device may use.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Ways {
    /// Outside the local network too.
    pub away: bool,
    /// The person's own relay, in place of the public ones.
    pub relay: String,
    /// No direct ways at all. Only tests ask for this.
    #[doc(hidden)]
    pub only_relay: bool,
}

pub struct Setup {
    pub log: Arc<Log>,
    pub files: Arc<Files>,
    pub seal: Arc<Seal>,
    pub name: String,
    pub kind: String,
    pub key: SecretKey,
    pub ways: Ways,
}

/// With `YFME_OFFLINE=1` nothing is asked from the network but the person's own devices.
pub fn offline() -> bool {
    std::env::var("YFME_OFFLINE").is_ok_and(|v| v == "1")
}

async fn bind(key: &SecretKey, ways: &Ways, lookup: &MemoryLookup) -> Result<Endpoint> {
    let own = RelayUrl::from_str(ways.relay.trim())
        .ok()
        .filter(|_| !ways.relay.trim().is_empty());
    let b = if !ways.away {
        Endpoint::builder(presets::Minimal)
    } else if let Some(u) = own {
        // Addresses are looked up in the local network and among those known already, nowhere else.
        Endpoint::builder(presets::Minimal).relay_mode(RelayMode::custom([u]))
    } else if offline() {
        Endpoint::builder(presets::Minimal)
    } else {
        Endpoint::builder(presets::N0)
    };
    let b = if ways.only_relay {
        b.clear_ip_transports()
    } else {
        b
    };
    b.secret_key(key.clone())
        .alpns(vec![PAIR.to_vec(), TALK.to_vec(), GIFT.to_vec()])
        .address_lookup(lookup.clone())
        .bind()
        .await
        .map_err(link)
}

pub fn parse_id(id: &str) -> Result<EndpointId> {
    EndpointId::from_str(id).map_err(|_| CoreError::NotOurs)
}

impl Node {
    pub async fn start(s: Setup) -> Result<Node> {
        let id = s.key.public().to_string();
        let lookup = MemoryLookup::new();
        let ep = bind(&s.key, &s.ways, &lookup).await?;
        let mine = format!("device:{id}");
        if s.log.get(&mine, "name")?.is_none() {
            s.log.set_all(&[
                (mine.clone(), "name".into(), json!(s.name)),
                (mine, "kind".into(), json!(s.kind)),
            ])?;
        }
        // Where the others were last time.
        if let Some(Value::Object(m)) = s.log.local("addrs")? {
            for (id, a) in m {
                if let (Ok(id), Ok(a)) = (parse_id(&id), serde_json::from_value::<EndpointAddr>(a)) {
                    if a.id == id {
                        lookup.add_endpoint_info(a);
                    }
                }
            }
        }
        let node = Node(Arc::new(Inner {
            log: s.log,
            files: s.files,
            seal: s.seal,
            name: RwLock::new(s.name),
            kind: s.kind,
            key: s.key,
            ep: RwLock::new(ep),
            lookup,
            offer: Mutex::default(),
            links: Mutex::default(),
            nearby: Mutex::default(),
            answer: Mutex::default(),
            hook: RwLock::new(None),
            job_hook: RwLock::new(None),
            gift_hook: RwLock::new(None),
            gift_turn: AtomicU64::new(0),
            wrong: AtomicU64::new(0),
            sent: AtomicU64::new(0),
            sending: Mutex::default(),
            held_back: RwLock::default(),
            asking: Default::default(),
            keepers: Mutex::default(),
            wake: Notify::new(),
            tell: Notify::new(),
            paused: AtomicBool::new(false),
            was: Mutex::new((own_addresses(), None)),
            closed: AtomicBool::new(false),
            pairing: Arc::new(Semaphore::new(PAIRING)),
        }));
        node.listen();
        tokio::spawn(node.clone().telling());
        Ok(node)
    }

    fn listen(&self) {
        let me = self.clone();
        let ep = me.ep();
        tokio::spawn(async move {
            while let Some(inc) = ep.accept().await {
                let me = me.clone();
                tokio::spawn(async move {
                    let Ok(Ok(c)) = timeout(Duration::from_secs(10), inc).await else {
                        return;
                    };
                    let _ = match c.alpn() {
                        PAIR => match me.pairing.clone().try_acquire_owned() {
                            Ok(_one) => me.welcome(c).await,
                            Err(_) => Ok(()),
                        },
                        TALK => me.met(c, false).await,
                        GIFT => me.gift(c).await,
                        _ => Ok(()),
                    };
                });
            }
        });
    }

    pub fn ep(&self) -> Endpoint {
        self.ep.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn id(&self) -> String {
        self.log.me.clone()
    }

    pub(crate) fn key(&self) -> &SecretKey {
        &self.key
    }

    /// Whose place this device took, and whose that one had: oldest first.
    pub fn places(&self) -> Vec<Handing> {
        let v = self.log.local("places").ok().flatten();
        v.and_then(|v| serde_json::from_value(v).ok()).unwrap_or_default()
    }

    /// This device takes the place of another. The others hear it when they are met, wherever they were found last.
    pub fn take_places(&self, row: Vec<Handing>, ways: &Value) -> Result<()> {
        self.log.set_local("places", &json!(row))?;
        self.log.set_local("places_told", &json!([]))?;
        for a in ways.as_object().into_iter().flatten().map(|(_, a)| a) {
            if let Ok(a) = serde_json::from_value::<EndpointAddr>(a.clone()) {
                self.remember(&a);
            }
        }
        Ok(())
    }

    /// Tells a device whose place this one took, once. True when it was not told before and took this one in.
    async fn tell_place(&self, c: &Connection) -> Result<bool> {
        let (them, row) = (c.remote_id().to_string(), self.places());
        let told = self.log.local("places_told")?;
        let mut told: Vec<String> = told
            .and_then(|v| serde_json::from_value(v).ok())
            .unwrap_or_default();
        if row.is_empty() || told.contains(&them) {
            return Ok(false);
        }
        let go = async {
            let (mut s, mut r) = c.open_bi().await.map_err(link)?;
            let m = Msg::Place {
                row,
                name: self.name(),
                kind: self.kind.clone(),
            };
            say(&mut s, &m).await?;
            hear(&mut r).await
        };
        if !matches!(
            timeout(Duration::from_secs(10), go).await.map_err(link)??,
            Msg::Done
        ) {
            return Ok(false);
        }
        told.push(them);
        self.log.set_local("places_told", &json!(told))?;
        Ok(true)
    }

    pub fn name(&self) -> String {
        self.name.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn set_name(&self, n: &str) {
        *self.name.write().unwrap_or_else(|e| e.into_inner()) = n.into();
    }

    pub fn kind(&self) -> &str {
        &self.kind
    }

    /// These go to nobody until the person says so. Only those with a device in them count here.
    pub fn hold_back(&self, all: &HashSet<String>) {
        *self.held_back.write().unwrap_or_else(|e| e.into_inner()) =
            all.iter().filter(|x| x.contains('>')).cloned().collect();
    }

    fn holds_back(&self, root: &str, them: &str) -> bool {
        let all = self.held_back.read().unwrap_or_else(|e| e.into_inner());
        !all.is_empty()
            && self
                .log
                .things_of(root)
                .is_ok_and(|t| t.iter().any(|t| all.contains(&format!("{t}>{them}"))))
    }

    pub fn on(&self, h: Hook) {
        *self.hook.write().unwrap_or_else(|e| e.into_inner()) = Some(h);
    }

    fn emit(&self, e: Event) {
        let h = self.hook.read().unwrap_or_else(|e| e.into_inner()).clone();
        if let Some(h) = h {
            h(e);
        }
    }

    /// Changes the ways: away from home on or off, another relay. Connections are made anew.
    pub async fn set_ways(&self, w: &Ways) -> Result<()> {
        let new = bind(&self.key, w, &self.lookup).await?;
        let old = std::mem::replace(&mut *self.ep.write().unwrap_or_else(|e| e.into_inner()), new);
        held(&self.links).clear();
        self.listen();
        tokio::spawn(async move { old.close().await });
        self.emit(Event::Links);
        self.wake.notify_waiters();
        Ok(())
    }

    /// Where this device is: every address of its own in the local network, and its relay.
    pub fn at(&self) -> EndpointAddr {
        let ep = self.ep();
        let mut a = ep.addr();
        for s in ep.bound_sockets() {
            if s.is_ipv4() {
                a = a.with_ip_addr(([127, 0, 0, 1], s.port()).into());
                for ip in own_addresses() {
                    a = a.with_ip_addr((ip, s.port()).into());
                }
            }
        }
        a
    }

    pub async fn stop(&self) {
        self.closed.store(true, Ordering::SeqCst);
        self.wake.notify_waiters();
        self.tell.notify_one();
        held(&self.links).clear();
        *self.hook.write().unwrap_or_else(|e| e.into_inner()) = None;
        *self.job_hook.write().unwrap_or_else(|e| e.into_inner()) = None;
        *self.gift_hook.write().unwrap_or_else(|e| e.into_inner()) = None;
        self.ep().close().await;
    }

    // ---- pairing ----

    pub fn show_offer(&self) -> Offer {
        let o = Offer::new();
        *held(&self.offer) = Some(o.clone());
        self.emit(Event::Offer);
        o
    }

    pub fn hide_offer(&self) {
        *held(&self.offer) = None;
        self.emit(Event::Offer);
    }

    /// What the QR holds. The part after `#` never goes to a website.
    pub fn offer_link(&self, o: &Offer) -> String {
        let at = self.at();
        let ips: Vec<String> = at
            .ip_addrs()
            .filter(|a| !a.ip().is_loopback() || cfg!(test))
            .take(4)
            .map(|a| a.to_string())
            .collect();
        let v = json!({
            "v": PROTOCOL, "id": self.id(), "k": hex(&o.secret), "a": ips,
            "r": at.relay_urls().next().map(|r| r.to_string()), "n": self.name(), "x": self.log.now() + o.left().as_millis() as u64,
        });
        format!(
            "https://qa-p1.github.io/yfme/#p={}",
            b64(v.to_string().as_bytes())
        )
    }

    /// Reads a scanned code. It says so when the code is old, or is not from yfme at all.
    pub fn read_link(&self, text: &str) -> Result<(EndpointAddr, [u8; 32], String)> {
        let data = text
            .trim()
            .split_once("#p=")
            .map(|x| x.1)
            .ok_or(CoreError::NotOurs)?;
        let v: Value = unb64(data)
            .and_then(|b| serde_json::from_slice(&b).ok())
            .ok_or(CoreError::NotOurs)?;
        if v["v"].as_u64() != Some(PROTOCOL as u64) {
            return Err(CoreError::Refused("version"));
        }
        // Clocks may differ by some minutes. The other side is strict about its five.
        if v["x"].as_u64().unwrap_or(0) + 10 * 60_000 < self.log.now() {
            return Err(CoreError::OldCode);
        }
        let mut at = EndpointAddr::new(parse_id(v["id"].as_str().unwrap_or(""))?);
        for a in v["a"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| a.as_str()?.parse::<SocketAddr>().ok())
        {
            at = at.with_ip_addr(a);
        }
        if let Some(r) = v["r"].as_str().and_then(|r| RelayUrl::from_str(r).ok()) {
            at = at.with_relay_url(r);
        }
        let k = v["k"]
            .as_str()
            .and_then(unhex)
            .and_then(|k| k.try_into().ok())
            .ok_or(CoreError::NotOurs)?;
        Ok((at, k, v["n"].as_str().unwrap_or("").to_string()))
    }

    fn things(&self) -> u64 {
        self.log
            .counts()
            .map(|c| c.things + c.hidden + c.removed)
            .unwrap_or(0)
    }

    pub async fn join_qr(&self, at: EndpointAddr, secret: [u8; 32]) -> Result<()> {
        let them = at.id.to_string();
        let c = self.dial_pair(at.clone()).await?;
        let (mut s, mut r) = c.open_bi().await.map_err(link)?;
        let p = proof(&secret, "join", &self.id(), &them);
        say(
            &mut s,
            &Msg::JoinQr {
                name: self.name(),
                kind: self.kind.clone(),
                things: self.things(),
                proof: p,
            },
        )
        .await?;
        self.welcomed(&mut s, &mut r, &secret, at).await
    }

    pub async fn join_code(&self, at: EndpointAddr, code: &str) -> Result<()> {
        let them = at.id.to_string();
        let c = self.dial_pair(at.clone()).await?;
        let (mut s, mut r) = c.open_bi().await.map_err(link)?;
        let (t, mine) = Typed::start(code, true, &self.id(), &them);
        say(
            &mut s,
            &Msg::JoinCode {
                name: self.name(),
                kind: self.kind.clone(),
                things: self.things(),
                spake: mine,
            },
        )
        .await?;
        let Msg::CodeAnswer { spake } = hear(&mut r).await? else {
            return Err(CoreError::Refused("out of turn"));
        };
        let key = t.finish(&spake)?;
        say(
            &mut s,
            &Msg::CodeProof {
                proof: proof(&key, "join", &self.id(), &them),
            },
        )
        .await?;
        self.welcomed(&mut s, &mut r, &key, at).await
    }

    async fn dial_pair(&self, at: EndpointAddr) -> Result<Connection> {
        if at.id.to_string() == self.id() {
            return Err(CoreError::NotOurs);
        }
        // What is hidden here will be sealed with the other chat's key, so it has to be open.
        if !self.seal.is_open() && !self.log.sealed()?.is_empty() {
            return Err(CoreError::Locked);
        }
        timeout(Duration::from_secs(15), self.ep().connect(at, PAIR))
            .await
            .map_err(link)?
            .map_err(link)
    }

    async fn welcomed(
        &self,
        s: &mut SendStream,
        r: &mut RecvStream,
        key: &[u8; 32],
        at: EndpointAddr,
    ) -> Result<()> {
        let them = at.id.to_string();
        let Msg::Welcome {
            name,
            kind,
            things,
            proof: p,
            key: chat,
            wrapped,
            key_id: which,
        } = hear(r).await?
        else {
            return Err(CoreError::Refused("out of turn"));
        };
        if !same(&p, &proof(key, "show", &self.id(), &them)) {
            return Err(CoreError::WrongCode);
        }
        let ours = self.things();
        if ours > 0 && things > 0 && !self.log.trusts(&them)? {
            let (tx, rx) = oneshot::channel();
            *held(&self.answer) = Some(tx);
            self.emit(Event::AskJoin {
                name: name.clone(),
                theirs: things,
                ours,
            });
            if !matches!(
                timeout(PATIENCE - Duration::from_secs(10), rx).await,
                Ok(Ok(true))
            ) {
                say(s, &Msg::Joined { yes: false }).await?;
                return Err(CoreError::Refused("not joined"));
            }
        }
        let new = match chat.as_deref().and_then(unhex) {
            Some(k) => Some(
                crate::seal::unseal(key, &k, b"yfme/chat")?
                    .try_into()
                    .map_err(|_| CoreError::Damaged)?,
            ),
            None => None,
        };
        // Before anything is said to be done: a locked chat of ours cannot be sealed again.
        self.take_key(new, wrapped, which)?;
        say(s, &Msg::Joined { yes: true }).await?;
        hear(r).await?;
        self.add(&them, &name, &kind)?;
        self.remember(&at);
        self.emit(Event::Paired { id: them });
        self.wake.notify_waiters();
        Ok(())
    }

    /// The person's answer to "Put both chats together?".
    pub fn answer_join(&self, together: bool) {
        if let Some(tx) = held(&self.answer).take() {
            let _ = tx.send(together);
        }
    }

    /// A device of the person's comes back under another id.
    fn placed(&self, them: &str, row: &[Handing], name: &str, kind: &str) -> Result<()> {
        let set = crate::place::accept(&self.log, them, row)?;
        self.add(them, name, kind)?;
        self.log.set_all(&set)?;
        self.tell.notify_one();
        self.emit(Event::Changed(vec!["all".into()]));
        Ok(())
    }

    fn add(&self, id: &str, name: &str, kind: &str) -> Result<()> {
        let item = format!("device:{id}");
        let name: String = name.chars().filter(|c| !c.is_control()).take(60).collect();
        self.log.set_all(&[
            (
                item.clone(),
                "name".into(),
                json!(if name.is_empty() { "Device".into() } else { name }),
            ),
            (item, "kind".into(), json!(kind)),
        ])?;
        Ok(())
    }

    async fn welcome(&self, c: Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        let (mut s, mut r) = timeout(Duration::from_secs(10), c.accept_bi())
            .await
            .map_err(link)?
            .map_err(link)?;
        // One try is used up before anything is checked, so many connections at once gain nothing.
        let mut old = false;
        let offer = {
            let mut o = held(&self.offer);
            match o.as_mut() {
                Some(x) if x.good() => {
                    x.tries -= 1;
                    Some(x.clone())
                }
                Some(_) => {
                    old = true;
                    None
                }
                None => None,
            }
        };
        let answer = async {
            let offer = offer.ok_or(if old {
                CoreError::OldCode
            } else {
                CoreError::WrongCode
            })?;
            let (name, kind, key, p) = match hear_for(&mut r, Duration::from_secs(10)).await? {
                Msg::JoinQr {
                    name, kind, proof, ..
                } => (name, kind, offer.secret, proof),
                Msg::JoinCode {
                    name, kind, spake, ..
                } => {
                    let (t, mine) = Typed::start(&offer.code, false, &them, &self.id());
                    let key = t.finish(&spake)?;
                    say(&mut s, &Msg::CodeAnswer { spake: mine }).await?;
                    let Msg::CodeProof { proof } = hear_for(&mut r, Duration::from_secs(10)).await? else {
                        return Err(CoreError::WrongCode);
                    };
                    (name, kind, key, proof)
                }
                _ => return Err(CoreError::Refused("out of turn")),
            };
            if !same(&p, &proof(&key, "join", &them, &self.id())) {
                // A new code comes after three tries, so the tries themselves have to be few: whoever guesses waits.
                let n = self.wrong.fetch_add(1, Ordering::SeqCst).min(8);
                tokio::time::sleep(Duration::from_millis(100 << n).min(Duration::from_secs(20))).await;
                return Err(CoreError::WrongCode);
            }
            self.wrong.store(0, Ordering::SeqCst);
            if self.log.is_gone(&them)? {
                return Err(CoreError::Gone);
            }
            // It works once, whatever the person on the other side answers.
            *held(&self.offer) = None;
            self.emit(Event::Offer);
            let chat = match self.seal.key() {
                Ok(k) => Some(hex(&crate::seal::seal(&key, &k, b"yfme/chat")?)),
                Err(_) => None,
            };
            let p = proof(&key, "show", &them, &self.id());
            let hello = Msg::Welcome {
                name: self.name(),
                kind: self.kind.clone(),
                things: self.things(),
                proof: p,
                key: chat,
                wrapped: self.seal.wrapped(&self.log)?,
                key_id: self
                    .log
                    .shared("key_id")?
                    .and_then(|v| v.as_str().map(str::to_string)),
            };
            say(&mut s, &hello).await?;
            match hear_for(&mut r, PATIENCE).await? {
                Msg::Joined { yes: true } => {
                    self.add(&them, &name, &kind)?;
                    say(&mut s, &Msg::Done).await?;
                    self.emit(Event::Paired { id: them.clone() });
                    self.wake.notify_waiters();
                    Ok(())
                }
                _ => Err(CoreError::Refused("not joined")),
            }
        }
        .await;
        if let Err(e) = &answer {
            let why = match e {
                CoreError::Gone => "gone",
                CoreError::OldCode => "old",
                _ => "code",
            };
            let _ = say(&mut s, &Msg::No { why: why.into() }).await;
            self.emit(Event::Offer);
        }
        let _ = s.finish();
        let _ = timeout(Duration::from_secs(10), c.closed()).await;
        answer
    }

    /// From now on hidden things are sealed with another key: that of the chat this device joined.
    fn take_key(&self, new: Option<[u8; 32]>, wrapped: Option<Wrapped>, which: Option<String>) -> Result<()> {
        let hidden = self.log.sealed()?;
        let laid = new.filter(|_| wrapped.is_none());
        if hidden.is_empty() && new.is_none() && wrapped.is_none() {
            return Ok(());
        }
        let mut set: Vec<(String, String, Value)> = vec![];
        if !hidden.is_empty() {
            let (old, new) = (self.seal.key()?, new.ok_or(CoreError::Locked)?);
            for (id, sealed) in hidden {
                set.extend(crate::hidden::again(&self.files, &id, &sealed, &old, &new)?);
            }
        }
        if let Some(w) = &wrapped {
            set.push(("set:lock".into(), "v".into(), serde_json::to_value(w)?));
        } else if self.seal.has_pin(&self.log) {
            set.push(("set:lock".into(), "v".into(), Value::Null));
        }
        if let Some(k) = new {
            set.push(("set:key_id".into(), "v".into(), json!(key_id(&k))));
        } else if wrapped.is_some() {
            // Locked over there. What this chat said of its own old key must not stand against it.
            set.push(("set:key_id".into(), "v".into(), json!(which)));
        }
        // The new key is on the disk before the first value that only it opens, and the old one until the last is written.
        if let Some(k) = &laid {
            self.seal.ready(k)?;
        }
        self.log.set_all(&set)?;
        if let Some(k) = laid {
            self.seal.take(k, true)?;
        }
        if wrapped.is_some() {
            self.seal.forget(); // opened by that chat's PIN from now on
        }
        Ok(())
    }

    // ---- talking ----

    /// A connection to one of the person's devices, made by either side.
    async fn met(&self, c: Connection, dialed: bool) -> Result<()> {
        let them = c.remote_id().to_string();
        if self.log.trusts(&them)? {
            if self.log.next_of(&them)?.is_some() {
                // It was not deleted after all. Then both are there.
                self.log.set(&format!("device:{them}"), "next", Value::Null)?;
                self.tell.notify_one();
            }
            let mine = dialed == (self.id() < them);
            let first = {
                let mut l = held(&self.links);
                let all = l.entry(them.clone()).or_default();
                all.retain(|x| x.conn.close_reason().is_none());
                all.push(Link {
                    conn: c.clone(),
                    first: mine,
                    since: Instant::now(),
                    ahead: 0,
                });
                all.sort_by_key(|x| !x.first);
                all.len() == 1
            };
            if dialed && !mine {
                // The other one is as good. This one goes when nothing needs it any more.
                let (me, c, them) = (self.clone(), c.clone(), them.clone());
                tokio::spawn(async move {
                    tokio::time::sleep(Duration::from_secs(60)).await;
                    let spare = held(&me.links)
                        .get(&them)
                        .is_some_and(|l| l.iter().any(|x| x.first && x.conn.close_reason().is_none()));
                    if spare {
                        c.close(0u32.into(), b"spare");
                    }
                });
            }
            if first {
                self.emit(Event::Links);
                self.catch_up(&them);
            }
            self.remember_way(&c);
        }
        let done = self.serve(c.clone()).await;
        {
            let mut l = held(&self.links);
            if let Some(all) = l.get_mut(&them) {
                all.retain(|x| x.conn.stable_id() != c.stable_id() && x.conn.close_reason().is_none());
                if all.is_empty() {
                    l.remove(&them);
                }
            }
        }
        self.emit(Event::Links);
        self.wake.notify_waiters();
        done
    }

    /// Keeps the address that worked, for the next start.
    fn remember_way(&self, c: &Connection) {
        let mut at = EndpointAddr::new(c.remote_id());
        for p in c.paths().iter() {
            match p.remote_addr() {
                iroh::TransportAddr::Ip(a) => at = at.with_ip_addr(*a),
                iroh::TransportAddr::Relay(u) => at = at.with_relay_url(u.clone()),
                _ => {}
            }
        }
        self.remember(&at);
    }

    fn remember(&self, at: &EndpointAddr) {
        if at.is_empty() {
            return;
        }
        self.lookup.add_endpoint_info(at.clone());
        let mut m = match self.log.local("addrs") {
            Ok(Some(Value::Object(m))) => m,
            _ => Default::default(),
        };
        if let Ok(v) = serde_json::to_value(at) {
            m.insert(at.id.to_string(), v);
            let _ = self.log.set_local("addrs", &Value::Object(m));
        }
    }

    /// A device was found in the local network.
    pub fn found(&self, at: EndpointAddr) {
        self.lookup.add_endpoint_info(at);
        self.wake.notify_waiters();
    }

    /// The list of devices with an open pairing page.
    pub fn set_nearby(&self, list: Vec<Nearby>) {
        let mine = self.id();
        let list: Vec<Nearby> = list
            .into_iter()
            .filter(|n| n.id != mine && !self.log.trusts(&n.id).unwrap_or(true))
            .collect();
        let mut n = held(&self.nearby);
        if *n != list {
            *n = list;
            drop(n);
            self.emit(Event::Links);
        }
    }

    pub fn way(&self, id: &str) -> Way {
        let Some(c) = self.conn(id) else { return Way::None };
        let paths = c.paths();
        let used = paths
            .iter()
            .find(|p| p.is_selected())
            .or_else(|| paths.iter().next());
        match used.map(|p| p.remote_addr().clone()) {
            Some(iroh::TransportAddr::Ip(a)) if is_local(a.ip()) || own_addresses().contains(&a.ip()) => {
                Way::Nearby
            }
            Some(iroh::TransportAddr::Ip(_)) => Way::Direct,
            Some(_) => Way::Relay,
            None => Way::Direct,
        }
    }

    /// How many milliseconds their clock is ahead of this one, as far as they said.
    pub fn ahead(&self, id: &str) -> i64 {
        held(&self.links)
            .get(id)
            .and_then(|l| l.iter().map(|x| x.ahead).find(|a| *a != 0))
            .unwrap_or(0)
    }

    /// Open connections, with the id of the device.
    ///
    /// Never one that was removed, also when its line is still up: it would be asked whether it keeps a file, and told what is new.
    pub fn linked(&self) -> Vec<(String, Connection)> {
        let ids: Vec<String> = held(&self.links).keys().cloned().collect();
        ids.into_iter()
            .filter_map(|id| self.conn(&id).map(|c| (id, c)))
            .collect()
    }

    pub fn conn(&self, id: &str) -> Option<Connection> {
        if !self.log.trusts(id).unwrap_or(false) {
            return None;
        }
        held(&self.links)
            .get(id)?
            .iter()
            .find(|l| l.conn.close_reason().is_none())
            .map(|l| l.conn.clone())
    }

    async fn serve(&self, c: Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        let slots = Arc::new(Semaphore::new(STREAMS));
        while let Ok((mut s, mut r)) = c.accept_bi().await {
            // Asked for every request, so a device removed a moment ago is out at once.
            if !self.log.trusts(&them)? {
                if let Ok(Msg::Place { row, name, kind }) = hear_for(&mut r, Duration::from_secs(10)).await {
                    if self.placed(&them, &row, &name, &kind).is_ok() {
                        self.remember_way(&c);
                        let _ = say(&mut s, &Msg::Done).await;
                        let _ = s.finish();
                        self.emit(Event::Links);
                        self.connect_all();
                        continue;
                    }
                }
                let gone = self.log.is_gone(&them)?;
                let why = if gone { "gone" } else { "unknown" };
                let _ = say(&mut s, &Msg::No { why: why.into() }).await;
                let _ = s.finish();
                if gone {
                    let _ = timeout(Duration::from_secs(5), s.stopped()).await;
                    c.close(0u32.into(), b"gone");
                    break;
                }
                continue;
            }
            let Ok(slot) = slots.clone().acquire_owned().await else {
                break;
            };
            let (me, them) = (self.clone(), them.clone());
            tokio::spawn(async move {
                let _slot = slot;
                if let Err(e) = me.answer(&them, &mut s, &mut r).await {
                    let why = match e {
                        CoreError::Refused(w) => w,
                        CoreError::Changed => "changed",
                        _ => "missing",
                    };
                    let _ = say(&mut s, &Msg::No { why: why.into() }).await;
                }
                let _ = s.finish();
                // The other side has read it all before the stream is let go.
                let _ = timeout(SILENCE, s.stopped()).await;
            });
        }
        Ok(())
    }

    fn taken(&self, ops: &[Op]) -> Result<()> {
        if ops.is_empty() {
            return Ok(());
        }
        let a = self.log.apply(ops)?;
        if a.new > 0 {
            if self.log.is_gone(&self.id())? {
                self.emit(Event::Gone);
            }
            if self.log.next_of(&self.id())?.is_some() {
                self.log
                    .set(&format!("device:{}", self.id()), "next", Value::Null)?;
            }
            self.emit(Event::Changed(a.items.into_iter().collect()));
            // What came from one device may be new to another.
            self.tell.notify_one();
        }
        Ok(())
    }

    async fn answer(&self, them: &str, s: &mut SendStream, r: &mut RecvStream) -> Result<()> {
        match hear(r).await? {
            Msg::Sync { have } => {
                let ops = self.log.missing(&have, BATCH)?;
                let mut after = have.clone();
                for o in &ops {
                    after.insert(o.dev.clone(), o.seq);
                }
                let more = self.log.ahead_of(&after)?;
                say(
                    s,
                    &Msg::Ops {
                        have: self.log.have()?,
                        ops,
                        more,
                    },
                )
                .await?;
                if let Msg::Ops { ops, .. } = hear(r).await? {
                    self.taken(&ops)?;
                }
                self.log.note_peer(them, &after)?;
                say(s, &Msg::Done).await
            }
            Msg::Nudge { have, now } => {
                if now > 0 {
                    for l in held(&self.links).get_mut(them).into_iter().flatten() {
                        l.ahead = now as i64 - self.log.now() as i64;
                    }
                }
                self.log.note_peer(them, &have)?;
                let mine = self.log.have()?;
                if have.iter().any(|(d, n)| mine.get(d).copied().unwrap_or(0) < *n) {
                    self.catch_up(them);
                }
                say(s, &Msg::Ok).await
            }
            Msg::List { root } => self.give_list(s, &root).await,
            Msg::Piece { root, i, have } => {
                if self.holds_back(&root, them) {
                    return Err(CoreError::Refused("paused"));
                }
                self.give_piece(s, &root, i).await?;
                self.sent.fetch_add(1, Ordering::Relaxed);
                if let Some(k) = self.files.known(&root)? {
                    let mut all = held(&self.sending);
                    let of = pieces(k.size);
                    let x = all.entry((them.to_string(), root)).or_insert(Sent {
                        done: have,
                        of,
                        bytes: 0,
                        since: Instant::now(),
                        at: Instant::now(),
                    });
                    x.done = (x.done + 1).max(have + 1).min(of);
                    x.bytes += PIECE as u64;
                    x.at = Instant::now();
                }
                Ok(())
            }
            Msg::Who { roots } => {
                let mut out = BTreeMap::new();
                for root in roots.into_iter().filter(|r| valid_root(r)).take(500) {
                    if self.holds_back(&root, them) {
                        continue;
                    }
                    let (n, of) = self.files.progress(&root)?;
                    if n > 0 || (of == 0 && self.files.whole(&root)?) {
                        out.insert(root, n);
                    }
                }
                say(s, &Msg::Has { roots: out }).await
            }
            Msg::KeepAsk { root } => {
                let (me, them) = (self.clone(), them.to_string());
                let yes = tokio::task::spawn_blocking(move || -> Result<bool> {
                    if !valid_root(&root) || !crate::keep::fresh(&me.files, &root)? {
                        return Ok(false);
                    }
                    let has = || crate::keep::vouch(&me.files, &root, &them).unwrap_or(false);
                    Ok(me.asking.answer(&root, &me.id(), &them, has))
                })
                .await
                .map_err(link)??;
                say(
                    s,
                    &if yes {
                        Msg::Yes
                    } else {
                        Msg::No {
                            why: "no_copy".into(),
                        }
                    },
                )
                .await
            }
            Msg::Do { what } => {
                self.emit(Event::Do {
                    from: them.to_string(),
                    what,
                });
                say(s, &Msg::Ok).await
            }
            Msg::JobAsk { thing, job } => {
                let h = self.job_hook.read().unwrap_or_else(|e| e.into_inner()).clone();
                let yes = h.is_some_and(|h| h(&thing, &job));
                say(
                    s,
                    &if yes {
                        Msg::Yes
                    } else {
                        Msg::No { why: "no".into() }
                    },
                )
                .await
            }
            // It is known here already, through another device.
            Msg::Place { .. } => say(s, &Msg::Done).await,
            Msg::Key => {
                // Once there is a PIN, the key goes to another device only as the PIN opens it.
                let wrapped = self.seal.wrapped(&self.log)?;
                let key = if wrapped.is_none() {
                    self.seal.key().ok().map(|k| hex(&k))
                } else {
                    None
                };
                say(s, &Msg::KeyIs { key, wrapped }).await
            }
            Msg::Unknown => {
                say(
                    s,
                    &Msg::No {
                        why: "unknown".into(),
                    },
                )
                .await
            }
            _ => Err(CoreError::Refused("unknown")),
        }
    }

    async fn give_list(&self, s: &mut SendStream, root: &str) -> Result<()> {
        let k = self.files.known(root)?.ok_or(CoreError::Missing)?;
        say(
            s,
            &Msg::Listed {
                size: k.size,
                bytes: k.list.len() as u64,
            },
        )
        .await?;
        s.write_all(&k.list).await.map_err(link)
    }

    async fn give_piece(&self, s: &mut SendStream, root: &str, i: u64) -> Result<()> {
        let (me, r) = (self.clone(), root.to_string());
        let b = tokio::task::spawn_blocking(move || me.files.piece(&r, i))
            .await
            .map_err(link)??;
        say(
            s,
            &Msg::Sending {
                bytes: b.len() as u64,
            },
        )
        .await?;
        for part in b.chunks(256 * 1024) {
            timeout(SILENCE, s.write_all(part))
                .await
                .map_err(link)?
                .map_err(link)?;
        }
        Ok(())
    }

    /// One question on its own stream.
    pub async fn ask(&self, c: &Connection, m: &Msg) -> Result<Msg> {
        let (s, _r, a) = self.put(c, m).await?;
        drop(s);
        Ok(a)
    }

    /// Asks, and waits for the first answer. A connection can be dead without anyone having noticed, as
    /// after a change of network. So when nothing comes for a while, it is tried, and closed if it is.
    pub async fn put(&self, c: &Connection, m: &Msg) -> Result<(SendStream, RecvStream, Msg)> {
        let quiet = Duration::from_secs(4);
        let go = async {
            let (mut s, mut r) = c.open_bi().await.map_err(link)?;
            say(&mut s, m).await?;
            let a = hear(&mut r).await?;
            Ok((s, r, a))
        };
        tokio::pin!(go);
        if let Ok(out) = timeout(quiet, &mut go).await {
            return out;
        }
        let probe = async {
            let (mut s, mut r) = c.open_bi().await.map_err(link)?;
            say(&mut s, &Msg::Who { roots: vec![] }).await?;
            hear(&mut r).await
        };
        tokio::select! {
            out = &mut go => return out,
            p = timeout(quiet, probe) => {
                if p.is_err() {
                    log::info!("link: a dead connection was closed");
                    c.close(0u32.into(), b"dead");
                    return Err(CoreError::Link("dead".into()));
                }
            }
        }
        go.await
    }

    pub async fn connect(&self, id: &str) -> Result<Connection> {
        if let Some(c) = self.conn(id) {
            return Ok(c);
        }
        if !self.log.trusts(id)? {
            return Err(CoreError::Refused("not one of your devices"));
        }
        let at = EndpointAddr::new(parse_id(id)?);
        let c = timeout(Duration::from_secs(20), self.ep().connect(at, TALK))
            .await
            .map_err(link)?
            .map_err(link)?;
        if self.tell_place(&c).await.unwrap_or(false) {
            // It knows this one from the next line on.
            c.close(0u32.into(), b"place");
            return Err(CoreError::Link("again".into()));
        }
        let (me, c2) = (self.clone(), c.clone());
        tokio::spawn(async move { me.met(c2, true).await });
        Ok(c)
    }

    /// Keeps a connection to every device of the person: again after a loss, at once, then after 1, 2, 4, 8
    /// and every 30 seconds, and right away when something changes.
    pub fn connect_all(&self) {
        let Ok(all) = self.log.others() else { return };
        for id in all {
            if !held(&self.keepers).insert(id.clone()) {
                continue;
            }
            let me = self.clone();
            tokio::spawn(async move {
                let mut tries = 0u32;
                while !me.closed.load(Ordering::SeqCst)
                    && me.log.trusts(&id).unwrap_or(false)
                    && me.log.next_of(&id).is_ok_and(|n| n.is_none())
                {
                    let woken = me.wake.notified();
                    tokio::pin!(woken);
                    woken.as_mut().enable();
                    if me.paused.load(Ordering::SeqCst) {
                        woken.await;
                        tries = 0;
                        continue;
                    }
                    let c = match me.conn(&id) {
                        Some(c) => Ok(c),
                        None => me.connect(&id).await,
                    };
                    if let Ok(c) = c {
                        tries = 0;
                        c.closed().await;
                        tokio::time::sleep(Duration::from_millis(50)).await;
                        continue;
                    }
                    let wait = if tries < 4 { 1 << tries } else { 30 };
                    tries += 1;
                    tokio::select! {
                        _ = tokio::time::sleep(Duration::from_secs(wait)) => {}
                        _ = &mut woken => tries = 0,
                    }
                }
                held(&me.keepers).remove(&id);
            });
        }
    }

    /// The app is in front again, or the network changed.
    pub async fn resume(&self) {
        self.paused.store(false, Ordering::SeqCst);
        // New sockets only where they are needed: after a while away the system may have taken the old ones,
        // and in another network they lead nowhere.
        let now = own_addresses();
        let (moved, away) = {
            let mut w = held(&self.was);
            let out = (
                w.0 != now,
                w.1.take().is_some_and(|t| t.elapsed() > Duration::from_secs(10)),
            );
            w.0 = now;
            out
        };
        if moved || away {
            self.ep().network_change().await;
        }
        self.connect_all();
        self.wake.notify_waiters();
        self.tell.notify_one();
    }

    /// The system will stop this app soon: say goodbye, so the others need not wait to notice.
    pub fn pause(&self) {
        self.paused.store(true, Ordering::SeqCst);
        held(&self.was).1 = Some(Instant::now());
        for (_, all) in held(&self.links).drain() {
            for l in all {
                l.conn.close(0u32.into(), b"pause");
            }
        }
        self.emit(Event::Links);
    }

    /// Tells the others that there is something new, 50 ms after a change.
    pub fn nudge(&self) {
        self.tell.notify_one();
    }

    async fn telling(self) {
        let mut last = Have::new();
        loop {
            // Once a minute also when nothing changed: whatever a broken link swallowed comes to light then.
            let news = timeout(Duration::from_secs(60), self.tell.notified())
                .await
                .is_ok();
            if self.closed.load(Ordering::SeqCst) {
                return;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
            let Ok(have) = self.log.have() else { continue };
            if news && have == last && !have.is_empty() {
                continue;
            }
            last.clone_from(&have);
            self.let_go_of_removed();
            for (them, c) in self.linked() {
                let (me, have) = (self.clone(), have.clone());
                tokio::spawn(async move {
                    let now = me.log.now();
                    match me.ask(&c, &Msg::Nudge { have, now }).await {
                        Ok(_) => {}
                        Err(CoreError::Gone) => me.emit(Event::Gone),
                        Err(_) => me.catch_up(&them),
                    }
                });
            }
        }
    }

    /// Closes the lines to devices that were removed. An honest one dials again, hears that it is out, and forgets the chat.
    fn let_go_of_removed(&self) {
        let mut l = held(&self.links);
        l.retain(|id, all| {
            let ours = self.log.trusts(id).unwrap_or(true);
            if !ours {
                for x in all {
                    x.conn.close(0u32.into(), b"removed");
                }
            }
            ours
        });
    }

    /// Syncs with a device. Two devices often have two connections, and when the one in use breaks, the other goes on:
    /// then it is asked again there, because no new connection comes that would.
    fn catch_up(&self, them: &str) {
        let (me, them) = (self.clone(), them.to_string());
        tokio::spawn(async move {
            for n in 0..6 {
                let Some(c) = me.conn(&them) else { return };
                match me.sync(&c).await {
                    Ok(()) => return,
                    Err(CoreError::Gone) => return me.emit(Event::Gone),
                    Err(e) => log::info!("link: a sync broke off: {}", e.code()),
                }
                tokio::time::sleep(Duration::from_millis(200 << n)).await;
            }
        });
    }

    /// Both devices end with everything either of them had.
    pub async fn sync(&self, c: &Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        loop {
            let (mut s, mut r, Msg::Ops { have, ops, more }) = self
                .put(
                    c,
                    &Msg::Sync {
                        have: self.log.have()?,
                    },
                )
                .await?
            else {
                return Err(CoreError::Refused("out of turn"));
            };
            self.taken(&ops)?;
            let mine = self.log.missing(&have, BATCH)?;
            let mut after = have;
            for o in &mine {
                after.insert(o.dev.clone(), o.seq);
            }
            let more_mine = self.log.ahead_of(&after)?;
            say(
                &mut s,
                &Msg::Ops {
                    have: Have::new(),
                    ops: mine,
                    more: more_mine,
                },
            )
            .await?;
            hear(&mut r).await?;
            let _ = s.finish();
            self.log.note_peer(&them, &after)?;
            if !more && !more_mine {
                break;
            }
        }
        self.right_key(c).await
    }

    /// After two chats became one, a third device may still hold the key of the old one.
    async fn right_key(&self, c: &Connection) -> Result<()> {
        let Some(want) = self
            .log
            .shared("key_id")?
            .and_then(|v| v.as_str().map(str::to_string))
        else {
            return Ok(());
        };
        let Ok(k) = self.seal.key() else { return Ok(()) };
        if key_id(&k) == want {
            return Ok(());
        }
        let Msg::KeyIs { key, wrapped } = self.ask(c, &Msg::Key).await? else {
            return Ok(());
        };
        match key
            .as_deref()
            .and_then(unhex)
            .and_then(|k| <[u8; 32]>::try_from(k).ok())
        {
            Some(new) if key_id(&new) == want => {
                // What was hidden here meanwhile is sealed with the old key, and nobody else will ever have that.
                let mut set = vec![];
                for (id, v) in self.log.sealed()? {
                    if let Ok(x) = crate::hidden::again(&self.files, &id, &v, &k, &new) {
                        set.extend(x);
                    }
                }
                if wrapped.is_none() {
                    self.seal.ready(&new)?;
                }
                if !set.is_empty() {
                    self.log.set_all(&set)?;
                    self.nudge();
                }
                self.seal.take(new, wrapped.is_none())
            }
            _ if wrapped.is_some() => {
                self.seal.forget();
                Ok(())
            }
            _ => Ok(()),
        }
    }

    // ---- files ----

    /// Gets the list of a file's pieces from a device that has it.
    pub async fn get_list(&self, c: &Connection, root: &str, name: &str) -> Result<()> {
        if !valid_root(root) {
            return Err(CoreError::Damaged);
        }
        let (_s, mut r, Msg::Listed { size, bytes }) = self.put(c, &Msg::List { root: root.into() }).await?
        else {
            return Err(CoreError::Missing);
        };
        if bytes as usize > MAX * 8 || bytes != pieces(size) * 32 {
            return Err(CoreError::Damaged);
        }
        let list = raw(&mut r, bytes as usize).await?;
        self.files.expect(root, size, &list, name)
    }

    /// Gets one piece, checks it, writes it. `count` is told of bytes as they arrive.
    pub async fn get_piece(&self, c: &Connection, root: &str, i: u64, count: &AtomicU64) -> Result<()> {
        let have = self.files.progress(root)?.0;
        let (_s, mut r, Msg::Sending { bytes }) = self
            .put(
                c,
                &Msg::Piece {
                    root: root.into(),
                    i,
                    have,
                },
            )
            .await?
        else {
            return Err(CoreError::Damaged);
        };
        if bytes as usize > PIECE {
            return Err(CoreError::Damaged);
        }
        let mut b = Vec::with_capacity(bytes as usize);
        while b.len() < bytes as usize {
            let mut part = vec![0u8; (bytes as usize - b.len()).min(256 * 1024)];
            timeout(SILENCE, r.read_exact(&mut part))
                .await
                .map_err(link)?
                .map_err(link)?;
            count.fetch_add(part.len() as u64, Ordering::Relaxed);
            b.extend(part);
        }
        let (me, root) = (self.clone(), root.to_string());
        tokio::task::spawn_blocking(move || me.files.put_piece(&root, i, &b))
            .await
            .map_err(link)?
    }

    // ---- a present for a friend ----

    /// What is given away now, or nothing any more.
    pub fn set_gift(&self, h: Option<GiftHook>) {
        *self.gift_hook.write().unwrap_or_else(|e| e.into_inner()) = h;
        self.gift_turn.fetch_add(1, Ordering::SeqCst);
    }

    /// Someone who is not one of the person's devices. They get one thing and nothing else.
    async fn gift(&self, c: Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        let mut allowed: HashSet<String> = HashSet::new();
        let mut turn = 0;
        while let Ok(Ok((mut s, mut r))) = timeout(PATIENCE, c.accept_bi()).await {
            let now = self.gift_turn.load(Ordering::SeqCst);
            if now != turn {
                allowed.clear(); // the person stopped giving it
                turn = now;
            }
            let done = match hear(&mut r).await? {
                Msg::Gift { secret } => {
                    let h = self.gift_hook.read().unwrap_or_else(|e| e.into_inner()).clone();
                    match h.and_then(|h| h(&secret, &them)) {
                        Some((thing, roots)) => {
                            allowed = roots;
                            say(&mut s, &Msg::Given { thing }).await
                        }
                        None => Err(CoreError::Missing),
                    }
                }
                Msg::List { root } if allowed.contains(&root) => self.give_list(&mut s, &root).await,
                Msg::Piece { root, i, .. } if allowed.contains(&root) => {
                    self.give_piece(&mut s, &root, i).await
                }
                _ => Err(CoreError::Refused("refused")),
            };
            if done.is_err() {
                let _ = say(
                    &mut s,
                    &Msg::No {
                        why: "missing".into(),
                    },
                )
                .await;
            }
            let _ = s.finish();
        }
        Ok(())
    }

    /// Opens the link to someone who gives a thing.
    pub async fn dial_gift(&self, at: EndpointAddr) -> Result<Connection> {
        timeout(Duration::from_secs(30), self.ep().connect(at, GIFT))
            .await
            .map_err(link)?
            .map_err(link)
    }
}

pub fn key_id(k: &[u8; 32]) -> String {
    hex(&blake3::derive_key("yfme key id", k)[..8])
}

fn is_local(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(a) => a.is_private() || a.is_loopback() || a.is_link_local(),
        IpAddr::V6(a) => {
            a.is_loopback()
                || a.is_unique_local()
                || a.is_unicast_link_local()
                || a.to_ipv4_mapped().is_some_and(|a| is_local(IpAddr::V4(a)))
        }
    }
}

/// The addresses of this device in its local networks. Asks the system which one it would use to go out,
/// without sending anything.
pub fn own_addresses() -> Vec<IpAddr> {
    let mut out = vec![];
    for (from, to) in [("0.0.0.0:0", "192.0.2.1:9"), ("[::]:0", "[2001:db8::1]:9")] {
        if let Ok(s) = std::net::UdpSocket::bind(from).and_then(|s| s.connect(to).map(|_| s)) {
            if let Ok(a) = s.local_addr() {
                if !a.ip().is_loopback() && !a.ip().is_unspecified() {
                    out.push(a.ip());
                }
            }
        }
    }
    out
}

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

/// Base64 for links, without filling.
pub fn b64(b: &[u8]) -> String {
    let mut out = String::with_capacity(b.len().div_ceil(3) * 4);
    for c in b.chunks(3) {
        let n = (c[0] as u32) << 16
            | (c.get(1).copied().unwrap_or(0) as u32) << 8
            | c.get(2).copied().unwrap_or(0) as u32;
        for i in 0..=c.len() {
            out.push(B64[(n >> (18 - 6 * i) & 63) as usize] as char);
        }
    }
    out
}

pub fn unb64(s: &str) -> Option<Vec<u8>> {
    let s = s.trim().trim_end_matches('=');
    let mut out = Vec::with_capacity(s.len() * 3 / 4);
    let (mut n, mut bits) = (0u32, 0);
    for c in s.bytes() {
        n = n << 6 | B64.iter().position(|x| *x == c)? as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((n >> bits & 255) as u8);
        }
    }
    Some(out)
}
