//! A thing for a friend. Near: one page on this Wi-Fi that any browser opens. Far: a link that opens in their
//! yfme, sealed all the way, once, for a day.
use crate::engine::Engine;
use crate::folder;
use crate::log::DAY;
use crate::node::{b64, own_addresses, unb64, Msg};
use crate::thing::{mime_of, Drop, DropFile, FileRef, Thing};
use crate::{held, hex, hidden, keep, link, CoreError, Result};
use axum::body::{Body, Bytes};
use axum::extract::{Request, State};
use axum::http::{header, Method, Response, StatusCode};
use serde_json::{json, Map, Value};
use std::collections::HashSet;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

/// The website that is opened when yfme is not there yet. What follows `#` never reaches it.
const SITE: &str = "https://qa-p1.github.io/yfme/#g=";

pub struct One {
    pub name: String,
    pub size: u64,
    path: PathBuf,
}

struct Near {
    path: String,
    url: String,
    thing: String,
    title: String,
    from: String,
    files: Vec<One>,
    /// A folder goes as a zip that is made while it is sent.
    folder: Option<Vec<(PathBuf, String, u64, u64)>>,
    folder_size: u64,
    /// Files made in the clear for this gift only.
    plain: Vec<PathBuf>,
    text: String,
    sent: Arc<AtomicU64>,
    done: AtomicU64,
    seen: AtomicU64,
    started: Instant,
    task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

struct Far {
    secret: String,
    link: String,
    thing: String,
    until: u64,
    what: Value,
    roots: HashSet<String>,
    /// The friend has all of it.
    taken: bool,
    /// The device that opened the link first. It is for nobody else.
    friend: Option<String>,
}

#[derive(Default)]
pub struct Gifts {
    near: Mutex<Option<Arc<Near>>>,
    far: Mutex<Option<Far>>,
}

fn random() -> String {
    let b: [u8; 16] = rand::random();
    hex(&b)
}

impl Gifts {
    pub fn state(&self) -> Value {
        if let Some(n) = held(&self.near).as_ref() {
            let size = if n.folder.is_some() {
                n.folder_size
            } else {
                n.files.iter().map(|f| f.size).sum()
            };
            return json!({ "thing": n.thing, "far": false, "url": n.url, "sent": n.sent.load(Ordering::Relaxed), "size": size,
                "done": n.done.load(Ordering::Relaxed), "seen": n.seen.load(Ordering::Relaxed), "secs": n.started.elapsed().as_secs() });
        }
        if let Some(f) = held(&self.far).as_ref() {
            return json!({ "thing": f.thing, "far": true, "url": f.link, "until": f.until, "done": f.taken as u64 });
        }
        Value::Null
    }

    pub fn busy(&self) -> bool {
        held(&self.near).is_some()
    }

    pub fn stop(&self) {
        if let Some(n) = held(&self.near).take() {
            if let Some(t) = held(&n.task).take() {
                t.abort();
            }
            for p in &n.plain {
                let _ = std::fs::remove_file(p);
            }
        }
        *held(&self.far) = None;
    }

    /// What a friend with this secret may have.
    pub fn opens(&self, secret: &str, who: &str, now: u64) -> Option<(Value, HashSet<String>)> {
        let mut far = held(&self.far);
        if far.as_ref().is_some_and(|f| f.until < now) {
            *far = None;
        }
        // Compared as hashes, so the time it takes says nothing.
        let same = |a: &str, b: &str| blake3::hash(a.as_bytes()) == blake3::hash(b.as_bytes());
        let f = far.as_mut().filter(|f| !f.taken && same(&f.secret, secret))?;
        if f.friend.get_or_insert_with(|| who.to_string()).as_str() != who {
            return None;
        }
        Some((f.what.clone(), f.roots.clone()))
    }

    /// The friend says that all of it arrived. The link is used up.
    pub fn taken(&self, secret: &str, who: &str) -> bool {
        match held(&self.far).as_mut() {
            Some(f) if f.secret == secret && f.friend.as_deref() == Some(who) => {
                f.taken = true;
                true
            }
            _ => false,
        }
    }
}

/// What the page shows and what a friend gets: never where it was kept, tags, reminders or devices.
fn fit_for_a_friend(t: &Thing) -> Value {
    let mut f = Map::new();
    for k in ["text", "title", "place", "page"] {
        if let Some(v) = t.f.get(k) {
            f.insert(k.into(), v.clone());
        }
    }
    for (k, v) in t.f.iter().filter(|(k, _)| k.starts_with("p/")) {
        f.insert(k.clone(), v.clone());
    }
    if let Some(l) = t.f.get("link") {
        f.insert("link".into(), l.clone());
    }
    let files: Vec<FileRef> = t
        .files()
        .into_iter()
        .filter(|x| matches!(x.role.as_str(), "main" | "page" | "part" | "thumb" | "sound"))
        .collect();
    json!({ "kind": t.kind, "at": t.at, "f": f, "files": files })
}

impl Engine {
    fn wait_for(&self, id: &str) -> CoreError {
        let _ = keep::tap(&self.files, id, None, false);
        self.mover.poke();
        CoreError::Missing
    }

    pub(crate) fn gift_over(&self) {
        self.gifts.stop();
        self.node.set_gift(None);
    }

    pub async fn gift_near(&self, id: &str) -> Result<Value> {
        self.gift_over();
        let me = self.clone();
        let i = id.to_string();
        let near = tokio::task::spawn_blocking(move || me.pack_near(&i))
            .await
            .map_err(link)??;
        let ip = own_addresses()
            .into_iter()
            .find(|a| a.is_ipv4() && !a.is_loopback())
            .ok_or(CoreError::Link("no network".into()))?;
        let l = tokio::net::TcpListener::bind((std::net::Ipv4Addr::UNSPECIFIED, 0)).await?;
        let port = l.local_addr()?.port();
        let near = Arc::new(Near {
            url: format!("http://{ip}:{port}/{}/", near.path),
            ..near
        });
        let app = axum::Router::new()
            .fallback(answer)
            .with_state((near.clone(), self.clone()));
        *held(&near.task) = Some(tokio::spawn(async move {
            let _ = axum::serve(l, app).await;
        }));
        *held(&self.gifts.near) = Some(near);
        self.refresh();
        Ok(self.gifts.state())
    }

    fn pack_near(&self, id: &str) -> Result<Near> {
        let mut plain = vec![];
        let out = self.pack_near_into(id, &mut plain);
        match out {
            Ok(n) => Ok(Near { plain, ..n }),
            Err(e) => {
                for p in plain {
                    let _ = std::fs::remove_file(p);
                }
                Err(e)
            }
        }
    }

    fn pack_near_into(&self, id: &str, plain: &mut Vec<PathBuf>) -> Result<Near> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let (mut files, mut list, mut size) = (vec![], None, 0);
        for f in t.files().into_iter().filter(|f| f.role == "main") {
            if f.tree {
                let tree = if f.sealed {
                    hidden::tree(&self.files, &self.seal, &f.root)?
                } else {
                    folder::read(&self.files, &f.root).map_err(|_| self.wait_for(id))?
                };
                let mut out = vec![];
                for e in &tree.files {
                    let k = self
                        .files
                        .known(&e.root)?
                        .filter(|k| k.whole)
                        .ok_or_else(|| self.wait_for(id))?;
                    let path = if f.sealed {
                        let p = hidden::open_for_now(&self.files, &self.seal, &e.root)?;
                        plain.push(p.clone());
                        p
                    } else {
                        k.path
                    };
                    size += e.size;
                    out.push((path, format!("{}/{}", t.name(), e.p), e.size, e.ms));
                }
                list = Some(out);
                continue;
            }
            let k = self
                .files
                .known(&f.root)?
                .filter(|k| k.whole)
                .ok_or_else(|| self.wait_for(id))?;
            let path = if f.sealed {
                let p = hidden::open_for_now(&self.files, &self.seal, &f.root)?;
                plain.push(p.clone());
                p
            } else {
                k.path
            };
            // Where a photo was taken is nobody's business but the person's.
            let clean = matches!(mime_of(&f.name), "image/jpeg" | "image/png" | "image/webp")
                .then(|| crate::image_tools::without_place(&path).ok().flatten())
                .flatten();
            let path = match clean {
                Some(b) => {
                    let p = self.files.scratch();
                    plain.push(p.clone());
                    std::fs::write(&p, b)?;
                    p
                }
                None => path,
            };
            files.push(One {
                name: f.name,
                size: std::fs::metadata(&path)?.len(),
                path,
            });
        }
        let link = t.f.get("link").and_then(|l| l["url"].as_str()).unwrap_or("");
        let text = [
            t.text("text"),
            &crate::versions::note_text(&t.f),
            if files.is_empty() { link } else { "" },
        ]
        .iter()
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect::<Vec<_>>();
        let mut text = text;
        text.dedup();
        Ok(Near {
            path: random(),
            url: String::new(),
            thing: id.into(),
            title: t.name(),
            from: self.node.name(),
            files,
            folder: list,
            folder_size: size,
            plain: vec![],
            text: text.join("\n\n"),
            sent: Arc::default(),
            done: AtomicU64::new(0),
            seen: AtomicU64::new(0),
            started: Instant::now(),
            task: Mutex::default(),
        })
    }

    pub async fn gift_far(&self, id: &str) -> Result<Value> {
        self.gift_over();
        if !self.settings.on(&self.log, "away") {
            return Err(CoreError::NotSupported("away"));
        }
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        if t.files().iter().any(|f| f.sealed) {
            return Err(CoreError::Locked);
        }
        let what = fit_for_a_friend(&t);
        let mut roots = HashSet::new();
        for f in serde_json::from_value::<Vec<FileRef>>(what["files"].clone())? {
            if !self.files.whole(&f.root)? {
                return Err(self.wait_for(id));
            }
            if f.tree {
                for e in folder::read(&self.files, &f.root)?.files {
                    if !self.files.whole(&e.root)? {
                        return Err(self.wait_for(id));
                    }
                    roots.insert(e.root);
                }
            }
            roots.insert(f.root);
        }
        for (_, v) in t.f.iter().filter(|(k, _)| k.starts_with("p/")) {
            if let Some(r) = v["file"]["root"].as_str() {
                roots.insert(r.into());
            }
        }
        let secret = random();
        let until = self.log.now() + DAY;
        let at = self.node.at();
        let addrs: Vec<String> = at.ip_addrs().map(|a| a.to_string()).collect();
        let relay = at.relay_urls().next().map(|u| u.to_string());
        let data = json!({ "v": 1, "id": self.log.me, "k": secret, "a": addrs, "r": relay, "n": self.node.name(), "x": until });
        let link = format!("{SITE}{}", b64(data.to_string().as_bytes()));
        *held(&self.gifts.far) = Some(Far {
            secret,
            link,
            thing: id.into(),
            until,
            what,
            roots,
            taken: false,
            friend: None,
        });
        let me = Arc::downgrade(&self.0);
        self.node.set_gift(Some(Arc::new(move |s, who| {
            let me = Engine(me.upgrade()?);
            if let Some(s) = s.strip_prefix("done:") {
                if me.gifts.taken(s, who) {
                    me.refresh();
                }
                return None;
            }
            me.gifts.opens(s, who, me.log.now())
        })));
        self.refresh();
        Ok(self.gifts.state())
    }

    /// Takes in what a friend's link holds, as a new thing of one's own.
    pub async fn gift_take(&self, text: &str) -> Result<String> {
        let data = text.split("#g=").nth(1).unwrap_or(text).trim();
        let v: Value = unb64(data)
            .and_then(|b| serde_json::from_slice(&b).ok())
            .ok_or(CoreError::NotOurs)?;
        let s = |k: &str| v[k].as_str().unwrap_or("").to_string();
        if v["v"] != json!(1) || s("k").len() != 32 {
            return Err(CoreError::NotOurs);
        }
        if v["x"].as_u64().unwrap_or(0) < self.log.now() {
            return Err(CoreError::OldCode);
        }
        let mut at = iroh::EndpointAddr::new(crate::node::parse_id(&s("id"))?);
        for a in v["a"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| a.as_str()?.parse().ok())
        {
            at = at.with_ip_addr(a);
        }
        if let Ok(u) = s("r").parse() {
            at = at.with_relay_url(u);
        }
        let c = self.node.dial_gift(at).await?;
        let thing = match self.node.ask(&c, &Msg::Gift { secret: s("k") }).await {
            Ok(Msg::Given { thing }) => thing,
            Err(e @ CoreError::Link(_)) => return Err(e),
            // Taken already, or their yfme has stopped giving it.
            _ => return Err(CoreError::OldCode),
        };
        let count = AtomicU64::new(0);
        let mut files: Vec<DropFile> = vec![];
        let refs: Vec<FileRef> = serde_json::from_value(thing["files"].clone()).unwrap_or_default();
        let total: u64 = refs.iter().map(|f| f.all.unwrap_or(f.size)).sum();
        let mut keep_refs: Vec<Value> = vec![];
        for f in &refs {
            self.fetch_gift(&c, &f.root, &f.name, total, &count).await?;
            if f.tree {
                folder::learn(&self.files, &f.root)?;
                for e in folder::read(&self.files, &f.root)?.files {
                    self.fetch_gift(&c, &e.root, &e.p, total, &count).await?;
                }
            }
            keep_refs.push(serde_json::to_value(FileRef {
                sealed: false,
                ..f.clone()
            })?);
        }
        let mut more = Map::new();
        for (k, x) in thing["f"].as_object().into_iter().flatten() {
            if matches!(k.as_str(), "title" | "place" | "page" | "link") || k.starts_with("p/") {
                if let Some(r) = x["file"]["root"].as_str() {
                    self.fetch_gift(&c, r, "part", total, &count).await?;
                }
                more.insert(k.clone(), x.clone());
            }
        }
        if !keep_refs.is_empty() {
            more.insert("files".into(), json!(keep_refs));
            files.clear();
        }
        more.insert(
            "friend".into(),
            json!(s("n").chars().take(60).collect::<String>()),
        );
        // Nothing more to download: it is all here.
        more.insert("save".into(), Value::Null);
        let id = self
            .drop(Drop {
                kind: match crate::thing::known_kind(thing["kind"].as_str().unwrap_or("text")) {
                    "clip" => "text", // nobody else puts something on this person's clipboards
                    k => k,
                }
                .into(),
                text: thing["f"]["text"].as_str().map(str::to_string),
                files,
                more,
                ..Default::default()
            })
            .await?;
        let i = id.clone();
        let me = self.clone();
        tokio::task::spawn_blocking(move || keep::count(&me.files, &i))
            .await
            .map_err(link)??;
        let _ = self
            .node
            .ask(
                &c,
                &Msg::Gift {
                    secret: format!("done:{}", s("k")),
                },
            )
            .await;
        self.changed(vec![id.clone()]);
        Ok(id)
    }

    async fn fetch_gift(
        &self,
        c: &iroh::endpoint::Connection,
        root: &str,
        name: &str,
        total: u64,
        count: &AtomicU64,
    ) -> Result<()> {
        if self.files.whole(root)? {
            return Ok(());
        }
        if self.files.known(root)?.is_none() {
            self.node.get_list(c, root, name).await?;
        }
        let mut told = Instant::now();
        for i in self.files.wanted(root)? {
            // A lost line is dialled again by the person; what is here stays here.
            self.node.get_piece(c, root, i, count).await?;
            if told.elapsed() > Duration::from_millis(400) {
                told = Instant::now();
                self.event(json!({ "t": "gift_coming", "done": count.load(Ordering::Relaxed), "of": total }));
            }
        }
        let (f, r) = (self.files.clone(), root.to_string());
        tokio::task::spawn_blocking(move || f.finish(&r))
            .await
            .map_err(link)??;
        // Its thing comes only when all is here.
        self.files.fresh(root, None)?;
        Ok(())
    }
}

fn escape(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            '&' => "&amp;".to_string(),
            '<' => "&lt;".into(),
            '>' => "&gt;".into(),
            '"' => "&quot;".into(),
            '\'' => "&#39;".into(),
            c => c.to_string(),
        })
        .collect()
}

pub fn size_words(n: u64) -> String {
    match n {
        0..1000 => format!("{n} B"),
        1000..1_000_000 => format!("{} KB", n / 1000),
        1_000_000..1_000_000_000 => format!("{:.0} MB", n as f64 / 1e6),
        _ => format!("{:.1} GB", n as f64 / 1e9),
    }
}

fn page(n: &Near) -> String {
    let mut rows = String::new();
    if n.folder.is_some() {
        rows += &format!(
            "<a class=go href=all.zip download>Get it all<span>{}</span></a>",
            size_words(n.folder_size)
        );
    }
    for (i, f) in n.files.iter().enumerate() {
        let src = format!("{i}/{}", url_name(&f.name));
        rows += &match mime_of(&f.name).split('/').next().unwrap_or("") {
            "image" if f.size < 40_000_000 => format!("<img src=\"{src}\" alt=\"\">"),
            "video" => format!("<video src=\"{src}\" controls playsinline preload=metadata></video>"),
            "audio" => format!("<audio src=\"{src}\" controls></audio>"),
            _ => String::new(),
        };
        rows += &format!(
            "<a class=go href=\"{src}?get\" download=\"{}\">{}<span>{}</span></a>",
            escape(&f.name),
            if n.files.len() == 1 {
                "Get it".into()
            } else {
                escape(&f.name)
            },
            size_words(f.size)
        );
    }
    let text = if n.text.is_empty() {
        String::new()
    } else {
        format!("<div class=text>{}</div>", escape(&n.text))
    };
    include_str!("../../../assets/web/gift.html")
        .replace("{title}", &escape(&n.title))
        .replace("{from}", &escape(&n.from))
        .replace("{text}", &text)
        .replace("{rows}", &rows)
}

fn url_name(s: &str) -> String {
    s.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_') {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

fn say_code(c: StatusCode) -> Response<Body> {
    let mut r = Response::new(Body::empty());
    *r.status_mut() = c;
    r
}

async fn answer(State((n, core)): State<(Arc<Near>, Engine)>, r: Request) -> Response<Body> {
    let path = r.uri().path().trim_start_matches('/').to_string();
    let Some((p, rest)) = path.split_once('/') else {
        return say_code(StatusCode::NOT_FOUND);
    };
    if blake3::hash(p.as_bytes()) != blake3::hash(n.path.as_bytes())
        || !matches!(*r.method(), Method::GET | Method::HEAD)
    {
        return say_code(StatusCode::NOT_FOUND);
    }
    let head = r.method() == Method::HEAD;
    let make = |b: axum::http::response::Builder, body: Body| {
        b.body(body)
            .unwrap_or_else(|_| say_code(StatusCode::INTERNAL_SERVER_ERROR))
    };
    if rest.is_empty() {
        n.seen.fetch_add(1, Ordering::Relaxed);
        core.refresh();
        let b = Response::builder()
            .header(header::CONTENT_TYPE, "text/html; charset=utf-8")
            .header(header::CACHE_CONTROL, "no-store")
            .header(
                "content-security-policy",
                "default-src 'none'; img-src 'self'; media-src 'self'; style-src 'unsafe-inline'",
            )
            .header("referrer-policy", "no-referrer");
        return make(b, Body::from(page(&n)));
    }
    if rest == "all.zip" {
        let Some(list) = n.folder.clone() else {
            return say_code(StatusCode::NOT_FOUND);
        };
        let b = Response::builder()
            .header(header::CONTENT_TYPE, "application/zip")
            .header(
                header::CONTENT_DISPOSITION,
                format!("attachment; filename=\"{}.zip\"", ascii(&n.title)),
            );
        if head {
            return make(b, Body::empty());
        }
        return make(b, zipped(list, n.clone(), core));
    }
    let Some(f) = rest
        .split('/')
        .next()
        .and_then(|i| i.parse::<usize>().ok())
        .and_then(|i| n.files.get(i))
    else {
        return say_code(StatusCode::NOT_FOUND);
    };
    let range = match crate::serve::range(
        r.headers().get(header::RANGE).and_then(|v| v.to_str().ok()),
        f.size,
    ) {
        Some(Err(())) => return say_code(StatusCode::RANGE_NOT_SATISFIABLE),
        Some(Ok((a, b))) => Some((a, b + 1)),
        None => None,
    };
    let (from, to) = range.unwrap_or((0, f.size));
    let mut b = Response::builder()
        .header(header::CONTENT_TYPE, mime_of(&f.name))
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CONTENT_LENGTH, to - from)
        .header("x-content-type-options", "nosniff")
        .header("content-security-policy", "sandbox");
    if r.uri().query() == Some("get") {
        b = b.header(header::CONTENT_DISPOSITION, "attachment");
    }
    if range.is_some() {
        b = b.status(StatusCode::PARTIAL_CONTENT).header(
            header::CONTENT_RANGE,
            format!("bytes {from}-{}/{}", to.saturating_sub(1), f.size),
        );
    }
    if head {
        return make(b, Body::empty());
    }
    let (tx, rx) = tokio::sync::mpsc::channel::<std::io::Result<Bytes>>(4);
    let (path, n) = (f.path.clone(), n.clone());
    let get = r.uri().query() == Some("get");
    let of = f.size;
    tokio::task::spawn_blocking(move || {
        let run = || -> std::io::Result<()> {
            let mut file = std::fs::File::open(&path)?;
            file.seek(SeekFrom::Start(from))?;
            let mut left = to - from;
            let mut buf = vec![0; 256 * 1024];
            while left > 0 {
                let k = buf.len().min(left as usize);
                file.read_exact(&mut buf[..k])?;
                if tx.blocking_send(Ok(Bytes::copy_from_slice(&buf[..k]))).is_err() {
                    return Ok(());
                }
                left -= k as u64;
                if get {
                    n.sent.fetch_add(k as u64, Ordering::Relaxed);
                }
            }
            if get && to == of {
                n.done.fetch_add(1, Ordering::Relaxed);
                core.refresh();
            }
            Ok(())
        };
        if let Err(e) = run() {
            let _ = tx.blocking_send(Err(e));
        }
    });
    make(b, Body::from_stream(Stream(rx)))
}

fn ascii(s: &str) -> String {
    s.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, ' ' | '.' | '-' | '_') {
                c
            } else {
                '_'
            }
        })
        .take(80)
        .collect()
}

struct Stream(tokio::sync::mpsc::Receiver<std::io::Result<Bytes>>);

impl futures_core::Stream for Stream {
    type Item = std::io::Result<Bytes>;
    fn poll_next(
        mut self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
    ) -> std::task::Poll<Option<Self::Item>> {
        self.0.poll_recv(cx)
    }
}

/// What the zip writes goes straight to the friend. Nothing is stored on the way.
struct Out {
    tx: tokio::sync::mpsc::Sender<std::io::Result<Bytes>>,
    sent: Arc<AtomicU64>,
}

impl Write for Out {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> {
        self.tx
            .blocking_send(Ok(Bytes::copy_from_slice(b)))
            .map_err(|_| std::io::Error::from(std::io::ErrorKind::BrokenPipe))?;
        self.sent.fetch_add(b.len() as u64, Ordering::Relaxed);
        Ok(b.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

/// Writes files into a zip without compressing them, larger than 4 GB too.
pub fn zip_to(out: impl Write, list: &[(PathBuf, String, u64, u64)]) -> Result<()> {
    let bad = |_| CoreError::Damaged;
    let mut z = zip::ZipWriter::new_stream(std::io::BufWriter::with_capacity(256 * 1024, out));
    for (path, name, size, ms) in list {
        let o = zip::write::SimpleFileOptions::default()
            .compression_method(zip::CompressionMethod::Stored)
            .large_file(*size >= 0xffff_0000)
            .last_modified_time(zip_time(*ms));
        z.start_file(name.as_str(), o).map_err(bad)?;
        std::io::copy(&mut std::fs::File::open(path)?, &mut z)?;
    }
    z.finish().map_err(bad)?;
    Ok(())
}

fn zip_time(ms: u64) -> zip::DateTime {
    let (y, m, d) = crate::time::civil((ms / DAY) as i64);
    let s = ms / 1000 % 86400;
    zip::DateTime::from_date_and_time(
        y.clamp(1980, 2107) as u16,
        m as u8,
        d as u8,
        (s / 3600) as u8,
        (s / 60 % 60) as u8,
        (s % 60) as u8,
    )
    .unwrap_or_default()
}

fn zipped(list: Vec<(PathBuf, String, u64, u64)>, n: Arc<Near>, core: Engine) -> Body {
    let (tx, rx) = tokio::sync::mpsc::channel(4);
    let out = Out {
        tx: tx.clone(),
        sent: n.sent.clone(),
    };
    tokio::task::spawn_blocking(move || match zip_to(out, &list) {
        Ok(()) => {
            n.done.fetch_add(1, Ordering::Relaxed);
            core.refresh();
        }
        Err(_) => {
            let _ = tx.blocking_send(Err(std::io::Error::from(std::io::ErrorKind::Other)));
        }
    });
    Body::from_stream(Stream(rx))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_zip_made_while_sending_opens() {
        let d = tempfile::tempdir().unwrap();
        let mut list = vec![];
        for (n, b) in [
            ("a.txt", vec![b'x'; 300_000]),
            ("sub/ü b.txt", b"hello".to_vec()),
            ("empty", vec![]),
        ] {
            let p = d.path().join(n.replace('/', "_"));
            std::fs::write(&p, &b).unwrap();
            list.push((p, format!("Trip/{n}"), b.len() as u64, 1_773_300_000_000));
        }
        let mut out = vec![];
        zip_to(&mut out, &list).unwrap();
        let mut z = zip::ZipArchive::new(std::io::Cursor::new(out)).unwrap();
        assert_eq!(z.len(), 3);
        let mut s = String::new();
        z.by_name("Trip/sub/ü b.txt")
            .unwrap()
            .read_to_string(&mut s)
            .unwrap();
        assert_eq!(
            (s.as_str(), z.by_name("Trip/a.txt").unwrap().size()),
            ("hello", 300_000)
        );
    }

    #[test]
    fn a_gift_opens_once_and_only_with_its_secret() {
        let g = Gifts::default();
        *held(&g.far) = Some(Far {
            secret: "s".into(),
            link: String::new(),
            thing: "t".into(),
            until: 100,
            what: json!({}),
            roots: ["r".to_string()].into(),
            taken: false,
            friend: None,
        });
        assert!(g.opens("x", "sam", 50).is_none());
        assert!(g.opens("s", "sam", 50).is_some());
        assert!(g.opens("s", "somebody", 50).is_none() && g.opens("s", "sam", 51).is_some());
        assert!(!g.taken("x", "sam") && !g.taken("s", "somebody") && g.taken("s", "sam"));
        assert!(g.opens("s", "sam", 60).is_none());
        *held(&g.far) = Some(Far {
            secret: "s".into(),
            link: String::new(),
            thing: "t".into(),
            until: 100,
            what: json!({}),
            roots: HashSet::new(),
            taken: false,
            friend: None,
        });
        assert!(g.opens("s", "sam", 101).is_none() && g.state().is_null());
    }

    #[test]
    fn names_are_never_read_as_a_page() {
        assert_eq!(
            escape("<img src=x onerror='a'>"),
            "&lt;img src=x onerror=&#39;a&#39;&gt;"
        );
        assert_eq!(url_name("a b/ü\".jpg"), "a%20b%2F%C3%BC%22.jpg");
        assert_eq!(
            (
                size_words(999),
                size_words(18_400_000),
                size_words(48_000_000_000)
            ),
            ("999 B".into(), "18 MB".into(), "48.0 GB".into())
        );
    }
}
