#![allow(dead_code, clippy::unwrap_used, clippy::expect_used)]
//! A whole core for tests, spoken to as the app does it.
use serde_json::{json, Value};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use yfme_core::commands::{Call, Command};
use yfme_core::engine::{Config, Engine};
use yfme_core::near;

pub struct App {
    pub core: Engine,
    pub lines: Arc<Mutex<Vec<Value>>>,
    pub dir: tempfile::TempDir,
}

pub fn config(dir: &Path, name: &str) -> Config {
    Config {
        dir: dir.to_string_lossy().into(),
        name: name.into(),
        kind: "linux".into(),
        locale: "en_GB".into(),
        own_near: true,
        ..Default::default()
    }
}

pub async fn app(name: &str) -> App {
    app_on(name, "linux").await
}

pub async fn app_on(name: &str, kind: &str) -> App {
    let dir = tempfile::tempdir().unwrap();
    let mut c = config(dir.path(), name);
    c.kind = kind.into();
    let core = Engine::start(c).await.unwrap();
    core.run(Command::Setting {
        name: "away".into(),
        value: json!(false),
    })
    .await
    .unwrap();
    let lines: Arc<Mutex<Vec<Value>>> = Arc::default();
    let l = lines.clone();
    core.listen(Arc::new(move |s| {
        l.lock().unwrap().push(serde_json::from_str(&s).unwrap());
        true
    }));
    App { core, lines, dir }
}

impl App {
    pub fn events(&self, t: &str) -> Vec<Value> {
        self.lines
            .lock()
            .unwrap()
            .iter()
            .filter(|l| l["event"]["t"] == t)
            .map(|l| l["event"].clone())
            .collect()
    }
    pub async fn wait(&self, what: &str, mut ok: impl FnMut() -> bool) {
        let t = Instant::now();
        while !ok() {
            assert!(t.elapsed() < Duration::from_secs(20), "{what}");
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    }
    pub async fn call(&self, v: Value) -> Result<Value, String> {
        let c: Call = serde_json::from_value(v).unwrap();
        self.core.call(c).await.map_err(|e| e.code().to_string())
    }
    pub async fn drop(&self, v: Value) -> String {
        self.call(json!({ "q": "drop", "drop": v }))
            .await
            .unwrap()
            .as_str()
            .unwrap()
            .to_string()
    }
    pub async fn thing(&self, id: &str) -> Value {
        self.call(json!({ "q": "thing", "id": id })).await.unwrap()
    }
    pub async fn run(&self, v: Value) -> Result<Value, String> {
        self.call(json!({ "q": "run", "command": v })).await
    }
    pub async fn ask(&self, name: &str, args: Value) -> Value {
        self.call(json!({ "q": "ask", "name": name, "args": args }))
            .await
            .unwrap()
    }
    pub async fn until(&self, what: &str, id: &str, ok: impl Fn(&Value) -> bool) -> Value {
        let t = Instant::now();
        loop {
            let v = self
                .call(json!({ "q": "thing", "id": id }))
                .await
                .unwrap_or_default();
            if ok(&v) {
                return v;
            }
            assert!(t.elapsed() < Duration::from_secs(20), "{what}: {v:#}");
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    }
    pub fn hears(&self, other: &App) {
        let (port, w) = near::saying(&other.core.node);
        let get = |k: &str| w.iter().find(|x| x.0 == k).map(|x| x.1.clone());
        self.core.near(&[near::Heard {
            h: get("h").unwrap(),
            addrs: vec!["127.0.0.1".parse().unwrap()],
            port,
            id: get("id"),
            name: get("name"),
            kind: get("kind"),
        }]);
    }
}

/// As a person does it: the code on one screen, typed on the other.
pub async fn pair(a: &App, b: &App) {
    a.run(json!({ "t": "pair.show" })).await.unwrap();
    let s = a.core.state();
    b.hears(a);
    assert_eq!(b.core.state()["nearby"][0]["name"], s["me"]["name"]);
    b.run(json!({ "t": "pair.code", "device": s["me"]["id"], "code": s["offer"]["code"] }))
        .await
        .unwrap();
    b.hears(a);
    a.hears(b);
}

pub fn find_in_files(dir: &Path, words: &[&str]) -> Vec<String> {
    let mut out = vec![];
    for e in std::fs::read_dir(dir).unwrap().flatten() {
        if e.file_type().unwrap().is_dir() {
            out.extend(find_in_files(&e.path(), words));
            continue;
        }
        let name = e.file_name().to_string_lossy().to_string();
        if name == "core.lock" || name == "yfme.sock" || name.ends_with("-shm") {
            continue; // held by the core; Windows lets nobody read them, and none holds words
        }
        let b = std::fs::read(e.path()).unwrap();
        for w in words {
            let name = e.file_name().to_string_lossy().contains(w);
            if name || b.windows(w.len()).any(|x| x.eq_ignore_ascii_case(w.as_bytes())) {
                out.push(format!("{w} in {}", e.path().display()));
            }
        }
    }
    out
}
