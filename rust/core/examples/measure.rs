#![allow(clippy::unwrap_used, clippy::expect_used, clippy::print_stdout)]
//! Measures the rows of the Speed table that need no phone and no screen: two devices on this machine, one with
//! 100,000 made-up things. `dart run tool/measure.dart` calls it and shows the numbers beside their targets.
//!
//! `cargo run --release -p yfme_core --example measure -- [things] [megabytes]` writes one JSON object.
//! `… -- fill <folder> <things>` only makes such a chat.
use serde_json::{json, Map, Value};
use std::io::{Read, Write};
use std::path::Path;
use std::time::{Duration, Instant};
use yfme_core::commands::Call;
use yfme_core::engine::{Config, Engine};
use yfme_core::near;

const WORDS: &[&str] = &[
    "tomato", "rent", "cabin", "dentist", "holiday", "pasta", "receipt", "garden", "train", "music",
    "winter", "paint", "ladder", "ticket", "birthday", "lamp", "coffee", "window", "river", "letter",
];

fn config(dir: &Path, name: &str) -> Config {
    Config {
        dir: dir.to_string_lossy().into(),
        name: name.into(),
        kind: "linux".into(),
        locale: "en_GB".into(),
        own_near: true,
        ..Default::default()
    }
}

async fn call(e: &Engine, v: Value) -> Value {
    let c: Call = serde_json::from_value(v).unwrap();
    e.call(c).await.unwrap()
}
async fn run(e: &Engine, v: Value) -> Value {
    call(e, json!({ "q": "run", "command": v })).await
}

/// Middle and the slowest but five in a hundred, in milliseconds.
fn spread(mut v: Vec<f64>) -> Value {
    v.sort_by(f64::total_cmp);
    let at = |p: f64| (v[((v.len() - 1) as f64 * p) as usize] * 100.0).round() / 100.0;
    json!({ "middle": at(0.5), "p95": at(0.95), "worst": at(1.0), "tries": v.len() })
}
fn ms(t: Instant) -> f64 {
    t.elapsed().as_secs_f64() * 1000.0
}

fn hears(a: &Engine, b: &Engine) {
    let (port, w) = near::saying(&b.node);
    let get = |k: &str| w.iter().find(|x| x.0 == k).map(|x| x.1.clone());
    a.near(&[near::Heard {
        h: get("h").unwrap(),
        addrs: vec!["127.0.0.1".parse().unwrap()],
        port,
        id: get("id"),
        name: get("name"),
        kind: get("kind"),
    }]);
}

fn fill(e: &Engine, things: usize) {
    let mut batch = vec![];
    let start = e.log.now() - things as u64 * 600_000;
    for i in 0..things {
        let id = yfme_core::log::new_id();
        let w = |n: usize| WORDS[(i / WORDS.len().pow(n as u32) + n * 7) % WORDS.len()];
        let kind = ["text", "photo", "link", "note", "file", "text", "text", "reel"][i % 8];
        batch.push((id.clone(), "kind".to_string(), json!(kind)));
        batch.push((id.clone(), "at".to_string(), json!(start + i as u64 * 600_000)));
        batch.push((
            id,
            "text".to_string(),
            json!(format!("{} {} {} number {i}", w(0), w(1), w(2))),
        ));
        if batch.len() >= 15_000 {
            e.log.set_all(&batch).unwrap();
            batch.clear();
        }
    }
    e.log.set_all(&batch).unwrap();
}

/// How long until `ok` on the other device. Looked at every half millisecond.
async fn until(what: &str, mut ok: impl FnMut() -> bool) -> f64 {
    let t = Instant::now();
    while !ok() {
        assert!(t.elapsed() < Duration::from_secs(900), "{what} did not come");
        tokio::time::sleep(Duration::from_micros(500)).await;
    }
    ms(t)
}

/// A plain copy over a socket of this machine, written to the disk and flushed, as the thing to compare with.
fn plain(from: &Path, to: &Path) -> f64 {
    let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let at = l.local_addr().unwrap();
    let from = from.to_path_buf();
    let t = Instant::now();
    let s = std::thread::spawn(move || {
        let (mut c, _) = l.accept().unwrap();
        std::io::copy(&mut std::fs::File::open(from).unwrap(), &mut c).unwrap();
    });
    let mut c = std::net::TcpStream::connect(at).unwrap();
    let mut f = std::fs::File::create(to).unwrap();
    let mut b = vec![0; 1 << 20];
    loop {
        let n = c.read(&mut b).unwrap();
        if n == 0 {
            break;
        }
        f.write_all(&b[..n]).unwrap();
    }
    f.sync_all().unwrap();
    s.join().unwrap();
    ms(t)
}

#[tokio::main]
async fn main() {
    let words: Vec<String> = std::env::args().skip(1).collect();
    if let [what, dir, n] = &words[..] {
        assert_eq!(what, "fill");
        let e = Engine::start(config(Path::new(dir), "Desk PC")).await.unwrap();
        fill(&e, n.parse().unwrap());
        e.stop().await;
        return;
    }
    let mut args = std::env::args().skip(1).map(|a| a.parse::<usize>().unwrap());
    let (things, megabytes) = (args.next().unwrap_or(100_000), args.next().unwrap_or(1024));
    let mut out = Map::new();
    let (da, db) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());

    let a = Engine::start(config(da.path(), "Desk PC")).await.unwrap();
    let t = Instant::now();
    fill(&a, things);
    out.insert("things".into(), json!(things));
    out.insert("filling_s".into(), json!(t.elapsed().as_secs_f64().round()));
    a.stop().await;
    drop(a);

    // Opening: from nothing to the first page.
    let mut open = vec![];
    for _ in 0..5 {
        let t = Instant::now();
        let e = Engine::start(config(da.path(), "Desk PC")).await.unwrap();
        e.state();
        call(&e, json!({ "q": "things", "limit": 60 })).await;
        open.push(ms(t));
        e.stop().await;
        drop(e);
        tokio::time::sleep(Duration::from_millis(300)).await;
    }
    out.insert("open_core_ms".into(), spread(open));

    let a = Engine::start(config(da.path(), "Desk PC")).await.unwrap();
    let b = Engine::start(config(db.path(), "Laptop")).await.unwrap();
    for e in [&a, &b] {
        run(e, json!({ "t": "setting", "name": "away", "value": false })).await;
    }

    // Every page of the chat, as fast scrolling asks for them.
    let (mut pages, mut before) = (vec![], Value::Null);
    loop {
        let t = Instant::now();
        let p = call(&a, json!({ "q": "things", "before": before, "limit": 60 })).await;
        pages.push(ms(t));
        before = p["before"].clone();
        if before.is_null() {
            break;
        }
    }
    out.insert("page_ms".into(), spread(pages));

    let mut find = vec![];
    for q in [
        "tomato",
        "ren",
        "cabin holiday",
        "number 4711",
        "photos of the garden",
        "pasta from last week",
        "t",
        "winter paint ladder",
        "nothing like this",
        "\"coffee lamp\"",
    ] {
        for _ in 0..5 {
            let t = Instant::now();
            call(&a, json!({ "q": "find", "text": q, "limit": 60 })).await;
            find.push(ms(t));
        }
    }
    out.insert("find_ms".into(), spread(find));

    run(&a, json!({ "t": "pair.show" })).await;
    let s = a.state();
    hears(&b, &a);
    let t = Instant::now();
    run(
        &b,
        json!({ "t": "pair.code", "device": s["me"]["id"], "code": s["offer"]["code"] }),
    )
    .await;
    hears(&a, &b);
    let mut said = 0;
    until("the whole chat", || {
        let n = b.log.counts().unwrap().things as usize;
        if t.elapsed().as_secs() / 20 > said {
            said += 1;
            eprintln!("after {} s: {n} things", t.elapsed().as_secs());
        }
        n >= things
    })
    .await;
    out.insert("first_sync_s".into(), json!((ms(t) / 100.0).round() / 10.0));
    if megabytes == 0 {
        // Only that a new device gets the chat.
        println!("{}", Value::Object(out));
        return;
    }
    tokio::time::sleep(Duration::from_secs(3)).await;

    let mut text = vec![];
    for i in 0..60 {
        let t = Instant::now();
        let id = call(
            &a,
            json!({ "q": "drop", "drop": { "text": format!("on its way {i}") } }),
        )
        .await;
        let id = id.as_str().unwrap();
        until("a text", || b.log.get(id, "text").unwrap().is_some()).await;
        text.push(ms(t));
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    out.insert("text_ms".into(), spread(text));

    let mut copy = vec![];
    for i in 0..60 {
        let words = format!("copied {i}");
        let t = Instant::now();
        run(&a, json!({ "t": "clip.take", "copied": { "text": words } })).await;
        until("a copied text", || b.state()["clip"]["text"] == json!(words)).await;
        copy.push(ms(t));
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    out.insert("copy_ms".into(), spread(copy));

    // A file that cannot be packed smaller and is new to both.
    run(
        &b,
        json!({ "t": "device.keep", "id": b.log.me, "keep": { "mode": "all", "up_to": 0, "limit": 0 } }),
    )
    .await;
    let src = tempfile::tempdir().unwrap();
    let film = src.path().join("film.mp4");
    {
        let mut f = std::fs::File::create(&film).unwrap();
        let mut b = vec![0u8; 1 << 20];
        for _ in 0..megabytes {
            rand::Rng::fill(&mut rand::rng(), &mut b[..]);
            f.write_all(&b).unwrap();
        }
        f.sync_all().unwrap();
    }
    let speed = |took: f64| (megabytes as f64 * 1.048_576 / (took / 1000.0)).round();
    let p = plain(&film, &src.path().join("copy.mp4"));
    out.insert("plain_mb_s".into(), json!(speed(p)));
    let t = Instant::now();
    let id = call(
        &a,
        json!({ "q": "drop", "drop": { "files": [{ "path": film }] } }),
    )
    .await;
    let id = id.as_str().unwrap().to_string();
    until("a file taken in", || a.log.get(&id, "files").unwrap().is_some()).await;
    out.insert("taking_in_mb_s".into(), json!(speed(ms(t))));
    let t = Instant::now();
    let root = a.log.get(&id, "files").unwrap().unwrap()[0]["root"]
        .as_str()
        .unwrap()
        .to_string();
    until("a file", || b.files.whole(&root).unwrap()).await;
    out.insert("file_mb_s".into(), json!(speed(ms(t))));

    #[cfg(target_os = "linux")]
    {
        // With nothing to do: how much of one processor core both take, over 20 seconds.
        let ticks = || {
            let s = std::fs::read_to_string("/proc/self/stat").unwrap();
            let f: Vec<&str> = s.rsplit(") ").next().unwrap().split(' ').collect();
            f[11].parse::<f64>().unwrap() + f[12].parse::<f64>().unwrap()
        };
        tokio::time::sleep(Duration::from_secs(5)).await;
        let from = ticks();
        tokio::time::sleep(Duration::from_secs(20)).await;
        out.insert(
            "idle_percent".into(),
            json!(((ticks() - from) / 20.0 / 2.0 * 100.0).round() / 100.0),
        );
        let m = std::fs::read_to_string("/proc/self/status").unwrap();
        let kb: f64 = m
            .lines()
            .find_map(|l| l.strip_prefix("VmRSS:"))
            .unwrap()
            .trim()
            .trim_end_matches(" kB")
            .parse()
            .unwrap();
        out.insert("memory_two_devices_mb".into(), json!((kb / 1024.0).round()));
    }
    a.stop().await;
    b.stop().await;
    println!("{}", Value::Object(out));
}
