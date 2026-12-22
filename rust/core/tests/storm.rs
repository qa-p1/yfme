#![allow(clippy::unwrap_used, clippy::expect_used)]
//! When things go wrong. Four devices, each a process of its own that can really be killed, drop, change, remove and free
//! things for a minute, while links are cut, devices die and one has hardly any room. Then all is quiet, and: the same
//! chat on all, every file has a whole copy, nothing that was dropped is lost and nothing that was removed is back.
//!
//! `STORM_SECS` makes it longer, `STORM_SEED` repeats one.
use rand::rngs::StdRng;
use rand::{Rng, SeedableRng};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::io::{BufRead, Write};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Duration, Instant};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader, Lines};
use tokio::process::{Child, ChildStdin, ChildStdout, Command as Run};
use yfme_core::commands::Call;
use yfme_core::engine::{Config, Engine};
use yfme_core::{folder, near};

// ---- one device ----

/// Not a test by itself: the storm starts this program again with a folder, and speaks with it over a pipe.
#[test]
fn device() {
    let Ok(dir) = std::env::var("STORM_DIR") else {
        return;
    };
    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async move {
        let core = Engine::start(Config {
            dir: dir.clone(),
            name: std::env::var("STORM_NAME").unwrap(),
            kind: "linux".into(),
            locale: "en_GB".into(),
            own_near: true,
            ..Default::default()
        })
        .await
        .unwrap();
        say(&json!({ "n": 0 }));
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<String>();
        std::thread::spawn(move || {
            for l in std::io::stdin().lock().lines() {
                if l.map(|l| tx.send(l).is_err()).unwrap_or(true) {
                    break;
                }
            }
        });
        while let Some(l) = rx.recv().await {
            let v: Value = serde_json::from_str(&l).unwrap();
            let core = core.clone();
            tokio::spawn(async move {
                let r = answer(&core, &v["call"]).await;
                say(&match r {
                    Ok(x) => json!({ "n": v["n"], "ok": x }),
                    Err(e) => json!({ "n": v["n"], "no": e }),
                });
            });
        }
    });
}

/// Not `println!`, which a test keeps to itself.
fn say(v: &Value) {
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(format!("\n{v}\n").as_bytes());
    let _ = o.flush();
}

async fn answer(core: &Engine, v: &Value) -> Result<Value, String> {
    match v["storm"].as_str() {
        Some("saying") => {
            let (port, w) = near::saying(&core.node);
            let mut m: serde_json::Map<String, Value> = w.into_iter().map(|(k, v)| (k, json!(v))).collect();
            m.insert("port".into(), json!(port));
            m.insert("addrs".into(), json!(["127.0.0.1"]));
            Ok(Value::Object(m))
        }
        Some("cut") => {
            for (_, c) in core.node.linked() {
                c.close(0u32.into(), b"storm");
            }
            Ok(Value::Null)
        }
        Some("have") => Ok(json!(core.log.have().map_err(|e| e.code().to_string())?)),
        // Every file of a thing that is whole here, read again from the disk.
        Some("whole") => {
            let core = core.clone();
            let v = v.clone();
            tokio::task::spawn_blocking(move || {
                let mut out = vec![];
                for f in v["files"].as_array().into_iter().flatten() {
                    let root = f["root"].as_str().unwrap_or("");
                    let ok = |r: &str| {
                        core.files.whole(r).unwrap_or(false) && core.files.verify(r).unwrap_or(false)
                    };
                    if !ok(root) {
                        continue;
                    }
                    out.push(root.to_string());
                    if f["tree"] == true {
                        let t = folder::read(&core.files, root).unwrap();
                        out.extend(t.files.iter().map(|x| x.root.clone()).filter(|r| ok(r)));
                    }
                }
                json!(out)
            })
            .await
            .map_err(|e| e.to_string())
        }
        // The roots inside a folder, from whoever has its list.
        Some("tree") => Ok(
            match folder::read(&core.files, v["root"].as_str().unwrap_or("")) {
                Ok(t) => json!(t.files.iter().map(|x| x.root.clone()).collect::<Vec<_>>()),
                Err(_) => Value::Null,
            },
        ),
        _ => {
            let c: Call = serde_json::from_value(v.clone()).map_err(|e| e.to_string())?;
            core.call(c).await.map_err(|e| e.code().to_string())
        }
    }
}

// ---- the storm ----

fn done(v: &Value) -> Result<Value, String> {
    match v.get("no") {
        Some(e) => Err(e.as_str().unwrap_or("").into()),
        None => Ok(v["ok"].clone()),
    }
}

struct Dev {
    name: String,
    dir: PathBuf,
    child: Child,
    to: ChildStdin,
    from: Lines<BufReader<ChildStdout>>,
    n: u64,
    /// Answers that came while another one was waited for.
    early: HashMap<u64, Value>,
    /// The person's own files, which yfme copies from.
    own: PathBuf,
}

impl Dev {
    async fn start(root: &Path, name: &str) -> Dev {
        let dir = root.join(name);
        let own = root.join(format!("{name}-own"));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::create_dir_all(&own).unwrap();
        let (child, to, from) = Dev::spawn(&dir, name);
        let mut d = Dev {
            name: name.into(),
            dir,
            child,
            to,
            from,
            n: 0,
            early: HashMap::new(),
            own,
        };
        d.hear(0).await.unwrap();
        d
    }
    fn spawn(dir: &Path, name: &str) -> (Child, ChildStdin, Lines<BufReader<ChildStdout>>) {
        let mut c = Run::new(std::env::current_exe().unwrap())
            .args(["device", "--exact", "--nocapture", "--test-threads=1"])
            .env("STORM_DIR", dir)
            .env("STORM_NAME", name)
            .env("YFME_OFFLINE", "1")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .kill_on_drop(true)
            .spawn()
            .unwrap();
        let (i, o) = (c.stdin.take().unwrap(), c.stdout.take().unwrap());
        (c, i, BufReader::new(o).lines())
    }
    async fn hear(&mut self, n: u64) -> Result<Value, String> {
        if let Some(v) = self.early.remove(&n) {
            return done(&v);
        }
        loop {
            let l = tokio::time::timeout(Duration::from_secs(60), self.from.next_line())
                .await
                .unwrap_or_else(|_| panic!("{} does not answer", self.name))
                .unwrap()
                .unwrap_or_else(|| panic!("{} ended by itself", self.name));
            let Ok(v) = serde_json::from_str::<Value>(&l) else {
                continue;
            };
            if v["n"] == n {
                return done(&v);
            }
            self.early.insert(v["n"].as_u64().unwrap_or(0), v);
        }
    }
    async fn call(&mut self, call: Value) -> Result<Value, String> {
        let n = self.post(call).await;
        self.hear(n).await
    }
    async fn post(&mut self, call: Value) -> u64 {
        self.n += 1;
        let l = format!("{}\n", json!({ "n": self.n, "call": call }));
        self.to.write_all(l.as_bytes()).await.unwrap();
        self.to.flush().await.unwrap();
        self.n
    }
    async fn run(&mut self, c: Value) -> Result<Value, String> {
        self.call(json!({ "q": "run", "command": c })).await
    }
    async fn drop(&mut self, d: Value) -> String {
        let id = self.call(json!({ "q": "drop", "drop": d })).await.unwrap();
        id.as_str().unwrap().to_string()
    }
    /// At once, as when the battery is taken out.
    async fn kill(&mut self) {
        self.child.kill().await.unwrap();
        let (c, t, f) = Dev::spawn(&self.dir, &self.name);
        (self.child, self.to, self.from) = (c, t, f);
        self.n = 0;
        self.early.clear();
        self.hear(0).await.unwrap();
    }
    async fn state(&mut self) -> Value {
        self.call(json!({ "q": "ask", "name": "state" })).await.unwrap()
    }
    /// The whole chat as this device sees it, without what is only about the device.
    async fn chat(&mut self, query: Value) -> BTreeMap<String, Value> {
        let mut out = BTreeMap::new();
        let mut before = Value::Null;
        loop {
            let p = self
                .call(json!({ "q": "things", "query": query, "before": before, "limit": 200 }))
                .await
                .unwrap();
            for t in p["things"].as_array().unwrap() {
                let mut t = t.clone();
                let o = t.as_object_mut().unwrap();
                o.remove("here");
                o.remove("devices");
                let f = o["f"].as_object_mut().unwrap();
                f.retain(|k, _| !k.starts_with("on/") && !k.starts_with("job/"));
                out.insert(o["id"].as_str().unwrap().to_string(), t);
            }
            before = p["before"].clone();
            if before.is_null() {
                return out;
            }
        }
    }
}

/// What the network would tell them: who is where now.
async fn meet(all: &mut [Dev]) {
    let mut say = vec![];
    for d in all.iter_mut() {
        say.push(d.call(json!({ "storm": "saying" })).await.unwrap());
    }
    for (i, d) in all.iter_mut().enumerate() {
        let list: Vec<&Value> = say
            .iter()
            .enumerate()
            .filter(|(j, _)| *j != i)
            .map(|x| x.1)
            .collect();
        d.run(json!({ "t": "near", "list": list })).await.unwrap();
    }
}

async fn pair(all: &mut [Dev], a: usize, b: usize) {
    all[a].run(json!({ "t": "pair.show" })).await.unwrap();
    let link = all[a].state().await["offer"]["link"].clone();
    all[b]
        .run(json!({ "t": "pair.join", "link": link }))
        .await
        .unwrap();
    meet(all).await;
}

fn bytes(r: &mut StdRng, most: usize) -> Vec<u8> {
    let n = r.random_range(1..most);
    let mut b = vec![0u8; n];
    r.fill(&mut b[..]);
    b
}

#[tokio::test(flavor = "multi_thread")]
async fn a_storm_loses_nothing() {
    if std::env::var("STORM_DIR").is_ok() {
        return;
    }
    let secs: u64 = std::env::var("STORM_SECS")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(60);
    let seed: u64 = std::env::var("STORM_SEED")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or_else(rand::random);
    eprintln!("STORM_SEED={seed}");
    let mut r = StdRng::seed_from_u64(seed);
    let root = tempfile::tempdir().unwrap();
    let mut all = vec![];
    for n in ["desk", "phone", "home", "laptop"] {
        all.push(Dev::start(root.path(), n).await);
    }
    for d in &mut all {
        d.run(json!({ "t": "setting", "name": "away", "value": false }))
            .await
            .unwrap();
    }
    // Things from before they were one chat have to live on too. The last one comes in the middle of it.
    let mut kept: BTreeSet<String> = BTreeSet::new();
    let mut gone: BTreeSet<String> = BTreeSet::new();
    let own = all[3].own.join("before.bin");
    std::fs::write(&own, bytes(&mut r, 9_000_000)).unwrap();
    kept.insert(all[3].drop(json!({ "files": [{ "path": own }] })).await);
    kept.insert(all[3].drop(json!({ "text": "written before they met" })).await);
    pair(&mut all, 0, 1).await;
    pair(&mut all, 0, 2).await;
    let ids: Vec<String> = {
        let mut v = vec![];
        for d in &mut all {
            v.push(d.state().await["me"]["id"].as_str().unwrap().to_string());
        }
        v
    };
    // The phone has room for almost nothing, Home keeps it all.
    for (i, k) in [
        (
            1,
            json!({ "mode": "small", "up_to": 2_000_000, "limit": 6_000_000 }),
        ),
        (2, json!({ "mode": "all", "up_to": 0, "limit": 0 })),
    ] {
        all[i]
            .run(json!({ "t": "device.keep", "id": ids[i], "keep": k }))
            .await
            .unwrap();
    }
    let from = Instant::now();
    let mut joined = false;
    let mut did: HashMap<&str, u32> = HashMap::new();
    let mut n = 0u32;
    while from.elapsed() < Duration::from_secs(secs) {
        n += 1;
        if !joined && from.elapsed() > Duration::from_secs(secs / 3) {
            // Both have a chat: it asks, and the person says yes.
            all[0].run(json!({ "t": "pair.show" })).await.unwrap();
            let link = all[0].state().await["offer"]["link"].clone();
            let d = &mut all[3];
            let join = d
                .post(json!({ "q": "run", "command": { "t": "pair.join", "link": link } }))
                .await;
            // The question comes in a moment; until then an answer goes nowhere.
            while !d.early.contains_key(&join) {
                d.run(json!({ "t": "pair.answer", "together": true }))
                    .await
                    .unwrap();
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
            assert_eq!(d.hear(join).await.map(|_| ()), Ok(()));
            joined = true;
            meet(&mut all).await;
        }
        let i = r.random_range(0..4);
        // The laptop's own chat is asked about while it joins, so that one is quiet until then.
        if i == 3 && !joined {
            continue;
        }
        let some: Option<String> = {
            let v: Vec<&String> = kept.iter().collect();
            (!v.is_empty()).then(|| v[r.random_range(0..v.len())].clone())
        };
        let own = all[i].own.clone();
        let what = match r.random_range(0..100) {
            0..=14 => {
                let words = format!("words {n} of {}", all[i].name);
                kept.insert(all[i].drop(json!({ "text": words })).await);
                "text"
            }
            15..=39 => {
                let f = own.join(format!("file {}.bin", r.random_range(0..40)));
                let most = if r.random_range(0..6) == 0 {
                    13_000_000
                } else {
                    400_000
                };
                std::fs::write(&f, bytes(&mut r, most)).unwrap();
                kept.insert(all[i].drop(json!({ "files": [{ "path": f }] })).await);
                "file"
            }
            40..=44 => {
                let d = own.join(format!("folder {n}"));
                for x in 0..r.random_range(1..6) {
                    std::fs::create_dir_all(d.join("in")).unwrap();
                    std::fs::write(d.join(format!("in/{x}.bin")), bytes(&mut r, 90_000)).unwrap();
                }
                kept.insert(
                    all[i]
                        .drop(json!({ "files": [{ "path": d, "folder": true }] }))
                        .await,
                );
                "folder"
            }
            45..=59 => {
                if let Some(t) = some {
                    let v =
                        json!({ "t": "set", "thing": t, "field": "note", "value": format!("because {n}") });
                    let _ = all[i].run(v).await;
                }
                "change"
            }
            60..=64 => {
                // Another picture of the same thing, as an edit makes it.
                if let Some(t) = some {
                    let f = own.join(format!("edit {n}.bin"));
                    std::fs::write(&f, bytes(&mut r, 200_000)).unwrap();
                    let v = json!({ "t": "edit.keep", "thing": t, "path": f, "name": format!("edit {n}.bin"), "version": true });
                    let _ = all[i].run(v).await;
                }
                "edit"
            }
            65..=72 => {
                if let Some(t) = some {
                    if all[i].run(json!({ "t": "remove", "ids": [t] })).await.is_ok() {
                        kept.remove(&t);
                        gone.insert(t);
                    }
                }
                "remove"
            }
            73..=74 => {
                all[i].run(json!({ "t": "empty" })).await.unwrap();
                "empty"
            }
            75..=79 => {
                if let Some(t) = some {
                    let _ = all[i].run(json!({ "t": "let_go", "thing": t })).await;
                }
                "let go"
            }
            80..=82 => {
                let _ = all[i].run(json!({ "t": "free" })).await;
                "free"
            }
            83..=86 => {
                if let Some(t) = some {
                    let _ = all[i].run(json!({ "t": "get", "thing": t })).await;
                }
                "get"
            }
            87..=93 => {
                all[i].call(json!({ "storm": "cut" })).await.unwrap();
                "cut"
            }
            94..=96 => {
                all[i].kill().await;
                "kill"
            }
            _ => {
                meet(&mut all).await;
                "meet"
            }
        };
        *did.entry(what).or_default() += 1;
        tokio::time::sleep(Duration::from_millis(r.random_range(0..120))).await;
    }
    eprintln!("did {did:?}, {} kept, {} gone", kept.len(), gone.len());

    // Quiet now. They find each other, and say when they are done.
    meet(&mut all).await;
    let quiet = Instant::now();
    let mut same = 0;
    while same < 6 {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let mut haves = vec![];
        let mut busy = vec![];
        for d in &mut all {
            haves.push(d.call(json!({ "storm": "have" })).await.unwrap());
            let s = d.state().await;
            if s["transfers"]
                .as_array()
                .unwrap()
                .iter()
                .any(|t| t["state"] == "moving")
                || s["taking"].as_object().is_some_and(|t| !t.is_empty())
            {
                busy.push((d.name.clone(), s["transfers"].clone(), s["taking"].clone()));
            }
        }
        let equal = haves.iter().all(|h| *h == haves[0]);
        same = if equal && busy.is_empty() { same + 1 } else { 0 };
        assert!(
            quiet.elapsed() < Duration::from_secs(120),
            "not quiet: {haves:#?}\n{busy:#?}"
        );
    }
    eprintln!("quiet after {:?}", quiet.elapsed());

    let first = all[0].chat(json!({})).await;
    let bin = all[0].chat(json!({ "removed": true })).await;
    for d in &mut all[1..] {
        let c = d.chat(json!({})).await;
        for id in first.keys().chain(c.keys()).collect::<BTreeSet<_>>() {
            assert_eq!(first.get(id), c.get(id), "{} sees another chat", d.name);
        }
        assert_eq!(
            bin,
            d.chat(json!({ "removed": true })).await,
            "{} removed other things",
            d.name
        );
    }
    for id in &kept {
        assert!(first.contains_key(id), "{id} is lost");
    }
    for id in &gone {
        assert!(!first.contains_key(id), "{id} is back");
    }
    for (id, t) in &first {
        let files = t["f"]["files"].clone();
        let mut need: BTreeSet<String> = BTreeSet::new();
        for f in files.as_array().into_iter().flatten() {
            need.insert(f["root"].as_str().unwrap().into());
            if f["tree"] == true {
                let mut list = Value::Null;
                for d in &mut all {
                    if list.is_null() {
                        list = d
                            .call(json!({ "storm": "tree", "root": f["root"] }))
                            .await
                            .unwrap();
                    }
                }
                need.extend(
                    list.as_array()
                        .unwrap()
                        .iter()
                        .map(|x| x.as_str().unwrap().to_string()),
                );
            }
        }
        let mut have: BTreeSet<String> = BTreeSet::new();
        for d in &mut all {
            let v = d.call(json!({ "storm": "whole", "files": files })).await.unwrap();
            have.extend(
                v.as_array()
                    .unwrap()
                    .iter()
                    .map(|x| x.as_str().unwrap().to_string()),
            );
        }
        let lost: Vec<_> = need.difference(&have).collect();
        assert!(lost.is_empty(), "no whole copy of {lost:?} in {id}: {t:#}");
    }
    let phone = all[1]
        .call(json!({ "q": "ask", "name": "storage" }))
        .await
        .unwrap();
    eprintln!("the phone holds {} of files", phone["files"]);
}
