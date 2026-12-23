//! What a real core answers, written to `test/fixtures/real`, where a Dart test builds every model and every page from it. So
//! the pages, which are made on the story, cannot expect what the core does not give.
//!
//! `YFME_WRITE=1 cargo test -p yfme_core --test answers` writes the files anew. Without it this test only looks whether they
//! still have the shape of what the core gives.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering::Relaxed;
use std::sync::{Arc, Mutex};
use yfme_core::engine::Engine;
use yfme_core::log::DAY;

/// Maps whose keys are data: names of kinds, days, devices.
const OPEN: &[&str] = &[
    "days",
    "tags",
    "kinds",
    "all_kinds",
    "taking",
    "per_euro",
    "rates",
    "bad",
    "words_of",
    "jobs",
];

fn shape(v: &Value, under: &str) -> Value {
    match v {
        Value::Null => json!("?"),
        Value::Bool(_) => json!("yes or no"),
        Value::Number(_) => json!("number"),
        Value::String(_) => json!("text"),
        Value::Array(a) => json!([a.iter().map(|x| shape(x, "")).fold(json!("?"), both)]),
        Value::Object(m) if OPEN.contains(&under) => {
            json!({ "*": m.values().map(|x| shape(x, "")).fold(json!("?"), both) })
        }
        // Days are names too, and tomorrow they are others.
        Value::Object(m) if !m.is_empty() && m.keys().all(|k| k.len() == 10 && k.split('-').count() == 3) => {
            json!({ "*": m.values().map(|x| shape(x, "")).fold(json!("?"), both) })
        }
        // Which jobs were done and what is where depends on the moment.
        Value::Object(m) => m
            .iter()
            .filter(|(k, _)| !k.starts_with("job/") && !k.starts_with("on/"))
            .map(|(k, x)| match k.strip_prefix("ver/") {
                Some(_) => ("ver/*".into(), shape(x, "")),
                None => (k.clone(), shape(x, k)),
            })
            .collect(),
    }
}

fn both(a: Value, b: Value) -> Value {
    match (a, b) {
        (Value::String(x), y) | (y, Value::String(x)) if x == "?" => y,
        (Value::Object(mut x), Value::Object(y)) => {
            for (k, v) in y {
                let old = x.remove(&k).unwrap_or(json!("?"));
                x.insert(k, both(old, v));
            }
            Value::Object(x)
        }
        (Value::Array(x), Value::Array(y)) => json!([both(x[0].clone(), y[0].clone())]),
        (x, _) => x,
    }
}

struct Notes {
    all: BTreeMap<String, Value>,
    names: Vec<(String, String)>,
}

impl Notes {
    fn name(&mut self, id: impl AsRef<str>, name: &str) {
        self.names.push((id.as_ref().into(), name.into()));
    }
    fn keep(&mut self, name: &str, v: Value) {
        self.all.insert(name.into(), v);
    }
    /// Names in place of random ids, so that a person can read it.
    fn plain(&self, v: &Value) -> Value {
        let mut s = v.to_string();
        for (id, name) in &self.names {
            s = s.replace(id, name);
        }
        serde_json::from_str(&s).unwrap()
    }
}

fn wav(p: &Path, secs: u32) {
    let n = secs * 16_000;
    let mut b = b"RIFF".to_vec();
    b.extend((36 + n * 2).to_le_bytes());
    b.extend(b"WAVEfmt ");
    for x in [16u32, 1 | 1 << 16, 16_000, 32_000, 2 | 16 << 16] {
        b.extend(x.to_le_bytes());
    }
    b.extend(b"data");
    b.extend((n * 2).to_le_bytes());
    for i in 0..n {
        b.extend((((i as f32 / 20.0).sin() * 9000.0) as i16).to_le_bytes());
    }
    std::fs::write(p, b).unwrap();
}

fn picture(p: &Path, w: u32, h: u32) -> PathBuf {
    image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb([(x * 200 / w) as u8, (y * 220 / h) as u8, 90])
    })
    .save(p)
    .unwrap();
    p.into()
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_pages_get() {
    let a = app("Desk PC").await;
    let dir = tempfile::tempdir().unwrap();
    let mut c = config(dir.path(), "My phone");
    c.kind = "android".into();
    let core = Engine::start(c).await.unwrap();
    core.run(yfme_core::commands::Command::Setting {
        name: "away".into(),
        value: json!(false),
    })
    .await
    .unwrap();
    let lines: Arc<Mutex<Vec<Value>>> = Arc::default();
    let b = App { core, lines, dir };
    pair(&a, &b).await;
    let mut n = Notes {
        all: BTreeMap::new(),
        names: vec![],
    };
    n.name(&a.core.log.me, "pc");
    n.name(&b.core.log.me, "phone");
    let src = tempfile::tempdir().unwrap();
    let at = |x: &str| src.path().join(x);
    for x in [a.dir.path(), b.dir.path()] {
        n.name(x.to_string_lossy(), "/data");
    }
    n.name(src.path().to_string_lossy(), "/home/me");
    a.run(json!({ "t": "setting", "name": "set_up", "value": true }))
        .await
        .unwrap();
    for x in [&a, &b] {
        x.run(json!({ "t": "setting", "name": "words", "value": false }))
            .await
            .unwrap();
    }
    b.run(json!({ "t": "setting", "name": "set_up", "value": true }))
        .await
        .unwrap();
    let now = a.core.log.now();

    let coll = a.run(json!({ "t": "coll.put", "fields": { "name": "Recipes", "color": "plum", "icon": "cookingPot", "order": 1, "auto": true } })).await.unwrap();
    n.name(coll.as_str().unwrap(), "recipes");
    let coll = coll.as_str().unwrap().to_string();
    let mut ids: BTreeMap<&str, String> = BTreeMap::new();
    let photo = picture(&at("Kitchen.png"), 1600, 1200);
    let more = picture(&at("Garden.png"), 640, 480);
    std::fs::write(at("Lease.pdf"), {
        let i = image::DynamicImage::new_rgb8(300, 400);
        yfme_core::pdf_tools::from_pictures(&[(i.clone(), vec![]), (i, vec![])]).unwrap()
    })
    .unwrap();
    wav(&at("Voice.wav"), 3);
    std::fs::create_dir_all(at("Studio/Raw")).unwrap();
    std::fs::write(at("Studio/Raw/Clip 1.mov"), vec![1u8; 90_000]).unwrap();
    std::fs::write(at("Studio/read me.txt"), "hello").unwrap();
    std::fs::write(at("big.bin"), vec![9u8; 9_000_000]).unwrap();
    for (name, d) in [
        ("text", json!({ "text": "The spare key is with Sam" })),
        (
            "old",
            json!({ "text": "https://example.org/stove", "at": now - 400 * DAY, "more": { "save": null } }),
        ),
        ("code", json!({ "text": "git stash pop" })),
        ("sum", json!({ "text": "18% of 129" })),
        (
            "photo",
            json!({ "files": [{ "path": photo }], "note": "for the wall" }),
        ),
        (
            "photos",
            json!({ "files": [{ "path": more }, { "path": photo }] }),
        ),
        ("pdf", json!({ "files": [{ "path": at("Lease.pdf") }] })),
        (
            "voice",
            json!({ "kind": "voice", "files": [{ "path": at("Voice.wav") }] }),
        ),
        (
            "folder",
            json!({ "files": [{ "path": at("Studio"), "folder": true }] }),
        ),
        (
            "list",
            json!({ "kind": "list", "title": "Cabin", "text": "Firewood\nTickets", "more": { "todo": true } }),
        ),
        (
            "note",
            json!({ "kind": "note", "title": "Cabin", "more": { "p/a": { "o": "a", "t": "h", "s": "What to bring" }, "p/b": { "o": "b", "t": "check", "s": "Wood" } } }),
        ),
        (
            "dentist",
            json!({ "kind": "event", "text": "Dentist", "remind": { "at": now + 3 * 3_600_000, "text": "Dentist", "every": "week" } }),
        ),
        (
            "market",
            json!({ "kind": "event", "text": "Buy basil", "remind": { "text": "Buy basil", "place": { "lat": 1.0, "lon": 2.0, "metres": 100, "name": "the market" } } }),
        ),
        (
            "ondesk",
            json!({ "kind": "event", "text": "Tax", "remind": { "text": "Tax", "on": a.core.log.me } }),
        ),
        (
            "todo",
            json!({ "kind": "event", "text": "Call Sam", "remind": { "text": "Call Sam" } }),
        ),
        (
            "later",
            json!({ "kind": "note", "text": "For the birthday", "more": { "opens": now + 9 * DAY } }),
        ),
        (
            "place",
            json!({ "kind": "place", "title": "The lake", "more": { "place": { "lat": 47.1, "lon": 11.2, "metres": 0, "name": "The lake" } } }),
        ),
        (
            "contact",
            json!({ "kind": "contact", "title": "Sam Reed", "more": { "contact": { "name": "Sam Reed", "phones": ["+44 20 7946 0000"], "emails": ["sam@example.org"] } } }),
        ),
        (
            "reel",
            json!({ "text": "https://www.instagram.com/reel/abc/", "collections": [coll] }),
        ),
        ("failed", json!({ "text": "https://www.instagram.com/reel/def/" })),
        ("page", json!({ "text": "https://tinylife.example/cabin" })),
        (
            "ticket",
            json!({ "text": "Train ICE 512 to Munich, 14 May 2027, 09:41, coach 7, seat 42" }),
        ),
        (
            "receipt",
            json!({ "text": "Hardware Store\n12 March 2026\nTotal 129.00\n2 years warranty" }),
        ),
        ("hidden", json!({ "text": "a secret wombat" })),
        ("removed", json!({ "text": "an old list" })),
        (
            "copy",
            json!({ "kind": "clip", "text": "pinecone-742", "more": { "clip": "text", "app": "Notes" } }),
        ),
    ] {
        let id = a.drop(d).await;
        n.name(&id, name);
        ids.insert(name, id);
    }
    let id = |x: &str| ids[x].clone();
    a.until("the photo", &id("photo"), |t| {
        t["f"]["files"].as_array().is_some_and(|f| f.len() == 2)
    })
    .await;
    a.until("the pages", &id("pdf"), |t| t["f"]["files"][0]["count"] == 2)
        .await;
    a.until("the folder", &id("folder"), |t| t["f"]["files"][0]["count"] == 2)
        .await;
    std::fs::copy(at("Voice.wav"), at("reel.mp4")).unwrap();
    let small = picture(&at("reel.jpg"), 90, 160);
    a.run(json!({ "t": "saved", "thing": id("reel"), "result": { "state": "done", "kind": "reel", "title": "One-pot tomato pasta", "creator": "@nonna.cooks", "sound": "Tarantella",
        "caption": "One pot, 15 minutes.\n400 g pasta\n2 cloves garlic", "posted": "2026-02-11", "files": [
        { "path": at("reel.mp4"), "name": "One-pot tomato pasta.mp4", "w": 1080, "h": 1920, "ms": 42000 }, { "role": "thumb", "path": small, "name": "One-pot tomato pasta.mp4", "w": 90, "h": 160 }] } })).await.unwrap();
    a.run(json!({ "t": "saved", "thing": id("failed"), "result": { "state": "failed", "code": "needs_sign_in" } })).await.unwrap();
    std::fs::write(
        at("page.json"),
        json!([{ "t": "h", "s": "A tiny cabin" }, { "t": "p", "s": "It has one window." }]).to_string(),
    )
    .unwrap();
    a.run(json!({ "t": "saved", "thing": id("page"), "result": { "state": "done", "kind": "link", "title": "A tiny cabin", "read": "A tiny cabin. It has one window.",
        "page": { "minutes": 4, "words": 812 }, "files": [{ "role": "page", "path": at("page.json"), "name": "page.json" }] } })).await.unwrap();
    a.run(json!({ "t": "put", "thing": id("reel"), "fields": { "said": [{ "ms": 6000, "text": "add the tomatoes" }], "tag/dinner": true, "starred": true, "pinned": true } })).await.unwrap();
    a.run(json!({ "t": "read", "thing": id("photo"), "lines": [{ "text": "Hardware Store", "box": [0.1, 0.1, 0.5, 0.05] }] })).await.unwrap();
    a.run(json!({ "t": "set", "thing": id("page"), "field": "say/1", "value": "Ask Dad" }))
        .await
        .unwrap();
    // Older versions: of a file, and of a note written on two days.
    let new = picture(&at("Lighter.png"), 800, 600);
    a.run(json!({ "t": "edit.keep", "thing": id("photo"), "path": new, "name": "Kitchen.png", "version": true })).await.unwrap();
    a.core.log.skew.store(DAY as i64, Relaxed);
    a.run(json!({ "t": "set", "thing": id("note"), "field": "p/b", "value": { "o": "b", "t": "check", "s": "Dry wood", "done": true } })).await.unwrap();
    a.core.log.skew.store(0, Relaxed);
    a.run(json!({ "t": "remove", "ids": [id("removed")] }))
        .await
        .unwrap();
    a.run(json!({ "t": "lock.pin", "pin": "2580" })).await.unwrap();
    a.run(json!({ "t": "hide", "ids": [id("hidden")] }))
        .await
        .unwrap();
    let r = a.run(json!({ "t": "rule.put", "rule": { "when": { "kind": "photo" }, "then": [{ "do": "tag", "tag": "pictures" }], "on": true } })).await.unwrap();
    n.name(r.as_str().unwrap(), "rule1");
    std::fs::create_dir_all(at("Downloads")).unwrap();
    a.run(json!({ "t": "setting", "name": "watched", "value": [{ "path": at("Downloads"), "on": true, "to": null, "versions": false }] })).await.unwrap();
    let plugin = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../examples/plugins/print");
    a.run(json!({ "t": "plugin.add", "path": plugin })).await.unwrap();
    std::fs::create_dir_all(at("stick")).unwrap();
    a.run(json!({ "t": "backup.run", "folder": at("stick"), "password": "blue disk" }))
        .await
        .unwrap();
    a.wait("the backup", || a.events("backed_up").len() == 1).await;
    a.core.check_files(std::time::Duration::from_secs(5)).unwrap();
    // Something that waits, on its way here.
    b.run(json!({ "t": "device.wants", "id": a.core.log.me, "what": "files", "on": false }))
        .await
        .unwrap();
    a.wait("heard", || {
        a.core
            .log
            .get(&format!("device:{}", a.core.log.me), "wants/files")
            .unwrap()
            == Some(json!(false))
    })
    .await;
    let big = b.drop(json!({ "files": [{ "path": at("big.bin") }] })).await;
    n.name(&big, "big");
    a.until("the big one", &big, |t| t["f"]["files"].is_array()).await;
    a.run(json!({ "t": "move.pause", "id": big })).await.unwrap();
    a.run(json!({ "t": "get", "thing": big })).await.unwrap();
    a.wait("it waits", || {
        a.core.state()["transfers"]
            .as_array()
            .unwrap()
            .iter()
            .any(|t| t["id"] == json!(big))
    })
    .await;
    a.run(json!({ "t": "pair.show" })).await.unwrap();
    a.run(json!({ "t": "gift.start", "thing": id("photo") }))
        .await
        .unwrap();

    // Whether this machine has a clipboard at all is not what this is about.
    let state = |x: &App| {
        let mut s = x.core.state();
        s["clip"]["problem"] = Value::Null;
        s
    };
    n.keep("state", state(&a));
    n.keep("state_phone", state(&b));
    a.run(json!({ "t": "gift.stop" })).await.unwrap();
    n.keep(
        "things",
        a.call(json!({ "q": "things", "query": { "clips": true }, "limit": 200 }))
            .await
            .unwrap(),
    );
    n.keep(
        "things_hidden",
        a.call(json!({ "q": "things", "query": { "hidden": true } }))
            .await
            .unwrap(),
    );
    n.keep(
        "things_removed",
        a.call(json!({ "q": "things", "query": { "removed": true } }))
            .await
            .unwrap(),
    );
    n.keep(
        "find",
        a.call(json!({ "q": "find", "text": "tomato" })).await.unwrap(),
    );
    n.keep(
        "find_filters",
        a.call(json!({ "q": "find", "text": "photos from desk pc this month" }))
            .await
            .unwrap(),
    );
    let mut whole = Map::new();
    for (k, i) in ids.iter().map(|(k, v)| (*k, v)).chain([("big", &big)]) {
        whole.insert(k.into(), a.thing(i).await);
    }
    n.keep("thing", Value::Object(whole));
    let versions = a.ask("versions", json!({ "thing": id("photo") })).await;
    let made = a
        .ask(
            "edit_picture",
            json!({ "thing": id("photo"), "steps": [{ "do": "turn", "quarters": 1 }], "type": "jpeg" }),
        )
        .await;
    let page = a.ask("scan_page", json!({ "path": photo })).await;
    std::fs::write(
        at("_chat.txt"),
        "12/03/2026, 21:45 - Sam: hello\n12/03/2026, 21:46 - Sam: again\n",
    )
    .unwrap();
    let words = {
        let r = a.ask("backup", json!({})).await;
        r["words"].as_str().unwrap_or("").to_string()
    };
    for (name, args) in [
        ("backup", json!({})),
        ("bring_look", json!({ "path": at("_chat.txt") })),
        ("check_words", json!({ "words": format!("{words} wrongg") })),
        ("code", json!({ "text": "Your code is 482913" })),
        ("collections", json!({})),
        ("compare", json!({ "a": "one\ntwo", "b": "one\nthree" })),
        ("copy", json!({ "thing": id("photo") })),
        ("days", json!({})),
        ("days_left", json!({ "removed": now })),
        (
            "facts",
            json!({ "text": "12 March 2026\nTotal 129.00\n2 years warranty" }),
        ),
        ("file", json!({ "thing": id("folder"), "path": "Raw/Clip 1.mov" })),
        ("folder", json!({ "thing": id("folder"), "at": "" })),
        ("free", json!({})),
        ("id", json!({ "start": &id("photo")[..12] })),
        ("key", json!({})),
        ("languages", json!({})),
        ("may_watch", json!({ "path": at("Downloads") })),
        ("near", json!({})),
        ("old", json!({})),
        ("paper", json!({ "path": photo })),
        ("pdf", json!({ "do": "count", "things": [id("pdf")] })),
        ("picture_size", json!({ "path": photo })),
        ("plan", json!({})),
        ("plugins", json!({})),
        ("reminders", json!({})),
        (
            "restore_look",
            json!({ "folder": at("stick"), "password": "blue disk" }),
        ),
        ("rules", json!({})),
        (
            "rules_try",
            json!({ "rule": { "when": { "kind": "photo" }, "then": [] } }),
        ),
        ("scan_pdf", json!({ "pages": [page["path"]] })),
        ("storage", json!({})),
        ("suits", json!({ "thing": id("reel") })),
        ("sum", json!({ "text": "18% of 129" })),
        ("tags", json!({})),
        ("translate", json!({ "text": "Hello", "from": "en", "to": "de" })),
        ("twice", json!({})),
        ("versioned", json!({})),
        ("warranty", json!({ "bought": "2026-03-12", "months": 24 })),
        ("watched", json!({})),
        ("wave", json!({ "thing": id("voice"), "bars": 12 })),
        ("when", json!({ "text": "tomorrow at half nine call Sam" })),
        ("where", json!({ "thing": id("photo") })),
        ("blocks", json!({ "thing": id("page") })),
        ("boxes", json!({ "thing": id("receipt") })),
    ] {
        let v = a.ask(name, args).await;
        n.keep(name, v);
    }
    // What commands give back.
    let mut runs = Map::new();
    std::fs::create_dir_all(at("out")).unwrap();
    for (name, c) in [
        (
            "attach",
            json!({ "thing": id("text"), "files": [{ "path": picture(&at("extra.png"), 50, 40), "role": "thumb", "name": "extra" }] }),
        ),
        ("bring", json!({ "path": at("_chat.txt") })),
        ("clip.copy", json!({ "id": id("copy") })),
        ("clip.keys", json!({})),
        ("coll.put", json!({ "fields": { "name": "Walks" } })),
        ("free", json!({})),
        ("gift.start", json!({ "thing": id("photo") })),
        ("plugin.add", json!({ "path": plugin })),
        ("take_out", json!({ "to": at("out") })),
    ] {
        let mut c = c;
        c["t"] = json!(name);
        let v = a.run(c).await.unwrap();
        if name == "coll.put" {
            n.name(v.as_str().unwrap(), "walks");
        }
        if let Some(b) = v["batch"].as_str() {
            n.name(b, "batch1");
        }
        runs.insert(name.into(), v);
    }
    n.keep("runs", Value::Object(runs));
    n.keep("versions", versions);
    n.keep("edit_picture", made);
    n.keep("scan_page", page);

    let to = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../test/fixtures/real");
    let write = std::env::var("YFME_WRITE").is_ok();
    std::fs::create_dir_all(&to).unwrap();
    let mut wrong = vec![];
    for (name, v) in &n.all {
        let (p, v) = (to.join(format!("{name}.json")), n.plain(v));
        if write {
            std::fs::write(&p, serde_json::to_string_pretty(&v).unwrap() + "\n").unwrap();
            continue;
        }
        let old: Value = serde_json::from_slice(&std::fs::read(&p).unwrap_or(b"null".to_vec())).unwrap();
        if shape(&old, name) != shape(&v, name) {
            wrong.push(format!(
                "{name}:\n was {}\n is  {}",
                shape(&old, name),
                shape(&v, name)
            ));
        }
    }
    assert!(
        wrong.is_empty(),
        "the core answers in another shape. If that is meant, run this with YFME_WRITE=1.\n{}",
        wrong.join("\n")
    );
}
