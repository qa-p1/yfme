//! What the pages ask of the core, in the shape that they read: `FakeCore` gives the same.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Duration;
use yfme_core::log::DAY;

fn picture(p: &Path, w: u32, h: u32) -> PathBuf {
    image::RgbImage::from_fn(w, h, |x, y| image::Rgb([(x % 256) as u8, (y % 256) as u8, 90]))
        .save(p)
        .unwrap();
    p.into()
}

fn pdf(p: &Path, pages: u32) -> PathBuf {
    let i = image::DynamicImage::new_rgb8(200, 300);
    let all: Vec<_> = (0..pages).map(|_| (i.clone(), vec![])).collect();
    std::fs::write(p, yfme_core::pdf_tools::from_pictures(&all).unwrap()).unwrap();
    p.into()
}

fn line<'a>(s: &'a Value, id: &str) -> Option<&'a Value> {
    s["transfers"].as_array().unwrap().iter().find(|t| t["id"] == id)
}

#[tokio::test(flavor = "multi_thread")]
async fn links_are_lines_of_the_transfers() {
    let a = app("Desk PC").await;
    let id = a
        .drop(json!({ "text": "https://www.instagram.com/reel/abc/" }))
        .await;
    let save = format!("save/{id}");
    let s = a.core.state();
    assert_eq!(line(&s, &save).unwrap()["state"], "waiting");
    a.wait("asked to save", || a.events("save_wanted").len() == 1)
        .await;
    a.run(json!({ "t": "saved", "thing": id, "result": { "state": "saving", "part": 0.5, "size": 1000 } }))
        .await
        .unwrap();
    let s = a.core.state();
    let l = line(&s, &save).unwrap();
    assert_eq!(
        (l["state"].as_str(), l["done"].as_u64(), l["size"].as_u64()),
        (Some("moving"), Some(500), Some(1000))
    );
    a.run(json!({ "t": "saved", "thing": id, "result": { "state": "failed", "code": "needs_sign_in" } }))
        .await
        .unwrap();
    let s = a.core.state();
    let l = line(&s, &save).unwrap();
    assert_eq!(
        (l["state"].as_str(), l["problem"].as_str(), l["thing"].as_str()),
        (Some("failed"), Some("needs_sign_in"), Some(id.as_str()))
    );
    // "Try again" raises the wish once more.
    a.run(json!({ "t": "move.retry", "id": save })).await.unwrap();
    a.wait("asked again", || a.events("save_wanted").len() == 2).await;
    assert_eq!(
        a.events("save_wanted")[1]["url"],
        "https://www.instagram.com/reel/abc/"
    );
    assert_eq!(a.thing(&id).await["f"]["save"]["state"], "wait");
    let d = tempfile::tempdir().unwrap();
    std::fs::write(d.path().join("reel.mp4"), vec![1u8; 5000]).unwrap();
    a.run(json!({ "t": "saved", "thing": id, "result": { "state": "done", "title": "Pasta", "files": [{ "path": d.path().join("reel.mp4") }] } })).await.unwrap();
    let s = a.core.state();
    let l = line(&s, &save).unwrap();
    assert_eq!(
        (l["state"].as_str(), l["title"].as_str(), l["size"].as_u64()),
        (Some("done"), Some("Pasta"), Some(5000))
    );
    assert_eq!(s["settings"]["save_captions"], true);
    assert_eq!(s["settings"]["files_dir"], json!(a.dir.path().join("files")));
}

#[tokio::test(flavor = "multi_thread")]
async fn several_files_are_one_line_and_wait_for_the_person() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let me = b.core.log.me.clone();
    b.run(json!({ "t": "device.wants", "id": me, "what": "files", "on": false }))
        .await
        .unwrap();
    let d = tempfile::tempdir().unwrap();
    let top = d.path().join("Studio");
    std::fs::create_dir_all(top.join("clips")).unwrap();
    for n in 0..5u8 {
        std::fs::write(top.join(format!("clips/{n}.bin")), vec![n; 700_000]).unwrap();
    }
    std::fs::write(top.join("read me.txt"), "hello").unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": top, "folder": true }] }))
        .await;
    // It shows there with its list. Its files stay where they are, because this device wants none.
    b.until("the list", &id, |t| t["f"]["files"][0]["count"] == 6)
        .await;
    let mut inside = Value::Null;
    for _ in 0..200 {
        inside = b.ask("folder", json!({ "thing": id, "at": "" })).await;
        if inside["here"] == true {
            break;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert_eq!(inside["files"], 6);
    tokio::time::sleep(Duration::from_millis(1500)).await;
    assert!(b.thing(&id).await["here"].as_f64().unwrap() < 0.1);
    // One file out of it is a line of its own, and opens by its name.
    let path = json!({ "thing": id, "path": "clips/3.bin" });
    assert_eq!(
        b.call(json!({ "q": "ask", "name": "file", "args": path })).await,
        Err("not_found".into())
    );
    let mut out = Err(String::new());
    for _ in 0..200 {
        out = b.call(json!({ "q": "ask", "name": "file", "args": path })).await;
        if out.is_ok() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    if out.is_err() {
        println!("DEBUG {:#} {:#}", b.core.state()["transfers"], b.thing(&id).await);
    }
    let p = PathBuf::from(out.unwrap()["path"].as_str().unwrap());
    assert_eq!(
        (p.file_name().unwrap().to_str(), std::fs::read(&p).unwrap().len()),
        (Some("3.bin"), 700_000)
    );
    assert!(line(&b.core.state(), &format!("{id}/clips/3.bin")).is_some());
    // Paused, the rest does not move. Then the other device sends it here, and it comes.
    b.run(json!({ "t": "move.pause", "id": id })).await.unwrap();
    a.run(json!({ "t": "do", "device": me, "what": { "t": "get", "thing": id } }))
        .await
        .unwrap();
    b.wait("one line for all of it", || {
        line(&b.core.state(), &id)
            .is_some_and(|l| l["state"] == "paused" && l["files"] == 6 && l["title"] == "Studio")
    })
    .await;
    b.run(json!({ "t": "move.pause", "id": id, "paused": false }))
        .await
        .unwrap();
    b.until("all of it", &id, |t| t["here"] == 1.0).await;
    // The last file is here a moment before its line says so.
    b.wait("the line is done", || {
        line(&b.core.state(), &id).is_some_and(|l| l["state"] == "done")
    })
    .await;
    let s = b.core.state();
    let l = line(&s, &id).unwrap();
    assert_eq!(
        (l["state"].as_str(), l["done"].as_u64(), l["size"].as_u64()),
        (Some("done"), Some(3_500_005), Some(3_500_005))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_paused_way_out_stays_paused() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let d = tempfile::tempdir().unwrap();
    let f = d.path().join("big.bin");
    std::fs::write(&f, vec![7u8; 60_000_000]).unwrap();
    let to = b.core.log.me.clone();
    let id = a.drop(json!({ "files": [{ "path": f }] })).await;
    let out = format!("{id}>{to}");
    a.run(json!({ "t": "move.pause", "id": out })).await.unwrap();
    b.until("the thing", &id, |t| t["f"]["files"].is_array()).await;
    b.run(json!({ "t": "get", "thing": id })).await.unwrap();
    tokio::time::sleep(Duration::from_secs(2)).await;
    assert!(b.thing(&id).await["here"].as_f64().unwrap() < 0.5);
    a.run(json!({ "t": "move.pause", "id": out, "paused": false }))
        .await
        .unwrap();
    b.run(json!({ "t": "move.retry", "id": id })).await.unwrap();
    b.until("it goes on", &id, |t| t["here"] == 1.0).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn older_versions_and_what_was_read_in_them() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let one = picture(&d.path().join("one.png"), 900, 900);
    let id = a.drop(json!({ "files": [{ "path": one }] })).await;
    a.until("taken", &id, |t| t["f"]["files"][0]["w"] == 900).await;
    assert_eq!(a.ask("versioned", json!({})).await, json!({ "things": [] }));
    a.run(json!({ "t": "put", "thing": id, "fields": { "read": "old words", "said": [{ "ms": 1, "text": "x" }], "job/words": { "done": 1 }, "job/picture": { "done": 1 } } })).await.unwrap();
    let two = picture(&d.path().join("two.png"), 300, 300);
    a.run(json!({ "t": "edit.keep", "thing": id, "path": two, "name": "two.png", "version": true }))
        .await
        .unwrap();
    let t = a
        .until("the new one", &id, |t| t["f"]["files"][0]["w"] == 300)
        .await;
    assert_eq!(
        (
            t["f"]["read"].as_str() == Some("old words"),
            t["f"].get("said"),
            t["f"].get("job/picture")
        ),
        (false, None, None)
    );
    let v = a.ask("versioned", json!({})).await;
    assert_eq!(
        (v["things"][0]["thing"].as_str(), v["things"][0]["count"].as_u64()),
        (Some(id.as_str()), Some(1))
    );
    assert!(v["things"][0]["last"].is_u64());
    // The older one back: read again too.
    a.run(json!({ "t": "put", "thing": id, "fields": { "read": "new words" } }))
        .await
        .unwrap();
    let old = a.ask("versions", json!({ "thing": id })).await["versions"][0]["id"].clone();
    a.run(json!({ "t": "version.back", "thing": id, "version": old }))
        .await
        .unwrap();
    let t = a.thing(&id).await;
    assert_eq!(
        (
            t["f"]["files"][0]["w"].as_u64(),
            t["f"]["read"].as_str() == Some("new words")
        ),
        (Some(900), false)
    );
    // A note that was written on two days.
    let note = a.drop(json!({ "kind": "note", "text": "first" })).await;
    a.core
        .log
        .skew
        .store(DAY as i64, std::sync::atomic::Ordering::Relaxed);
    a.run(json!({ "t": "set", "thing": note, "field": "text", "value": "second" }))
        .await
        .unwrap();
    let v = a.ask("versioned", json!({})).await;
    assert_eq!(
        (
            v["things"].as_array().unwrap().len(),
            v["things"].as_array().unwrap().iter().any(|x| x["thing"] == note)
        ),
        (2, true),
        "{v:#}"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn numbers_of_all_devices_together() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let d = tempfile::tempdir().unwrap();
    let c = a
        .run(json!({ "t": "coll.put", "fields": { "name": "Cabin" } }))
        .await
        .unwrap();
    let p = pdf(&d.path().join("Lease.pdf"), 3);
    let size = p.metadata().unwrap().len();
    let id = a
        .drop(json!({ "files": [{ "path": p }], "collections": [c] }))
        .await;
    a.drop(json!({ "text": "bring wood", "collections": [c] })).await;
    a.until("the pages are counted", &id, |t| t["f"]["files"][0]["count"] == 3)
        .await;
    b.until("there too", &id, |t| t["f"]["files"][0]["count"] == 3)
        .await;
    let s = b.ask("storage", json!({})).await;
    assert_eq!(s["all_kinds"]["file"], size, "{s:#}");
    assert!(s["all"].as_u64().unwrap() >= size);
    let l = b.ask("collections", json!({})).await;
    let x = &l["collections"][0];
    assert_eq!(
        (x["count"].as_u64(), &x["kinds"], x["bytes"].as_u64()),
        (Some(2), &json!({ "file": 1, "text": 1 }), Some(size))
    );
    // Only what has words.
    a.run(json!({ "t": "set", "thing": id, "field": "read", "value": "deposit" }))
        .await
        .unwrap();
    let w = a
        .call(json!({ "q": "things", "query": { "words": true } }))
        .await
        .unwrap();
    assert_eq!(
        (
            w["things"].as_array().unwrap().len(),
            w["things"][0]["id"].as_str()
        ),
        (1, Some(id.as_str()))
    );
    // Every device says when it last looked at its files.
    assert!(a.core.check_files(Duration::from_secs(5)).unwrap());
    assert!(a.core.state()["me"]["checked"].is_u64());
    b.wait("the other hears of it", || {
        b.core.state()["devices"][0]["checked"].is_u64()
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn what_comes_up_what_is_to_do_and_who_rings() {
    let a = app("Desk PC").await;
    let now = a.core.log.now();
    a.drop(json!({ "text": "Dentist", "remind": { "at": now + 3_600_000, "text": "Dentist" } }))
        .await;
    a.drop(json!({ "text": "Call Sam", "remind": { "text": "Call Sam" } }))
        .await;
    assert_eq!(
        a.core.state()["counts"]["reminders"],
        1,
        "one with a time, the other is to do"
    );
    let l = a
        .drop(json!({ "kind": "list", "title": "Shopping", "text": "Basil\nBread" }))
        .await;
    assert_eq!(
        a.ask("reminders", json!({})).await["todo"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    a.run(json!({ "t": "set", "thing": l, "field": "todo", "value": true }))
        .await
        .unwrap();
    assert_eq!(
        a.ask("reminders", json!({})).await["todo"]
            .as_array()
            .unwrap()
            .len(),
        3
    );
    assert_eq!(
        a.ask("plan", json!({})).await["rings"].as_array().unwrap().len(),
        1
    );
    a.run(json!({ "t": "device.wants", "id": a.core.log.me, "what": "rings", "on": false }))
        .await
        .unwrap();
    assert_eq!(
        a.ask("plan", json!({})).await,
        json!({ "rings": [], "places": [], "on": [] })
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn watched_folders_are_told_to_the_others() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let d = tempfile::tempdir().unwrap();
    let folder = json!({ "path": d.path(), "on": true, "to": null, "versions": false });
    a.run(json!({ "t": "setting", "name": "watched", "value": [folder] }))
        .await
        .unwrap();
    b.wait("the folder", || {
        let all = b.core.watch_state().unwrap();
        all["folders"].as_array().unwrap().iter().any(|w| {
            w["device"] == a.core.log.me
                && w["path"] == json!(d.path())
                && w["there"] == true
                && w["sent"] == 0
        })
    })
    .await;
    assert!(a.ask("watched", json!({})).await["folders"][0]
        .get("device")
        .is_none());
}

#[tokio::test(flavor = "multi_thread")]
async fn files_of_a_thing_and_beside_it() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    // Dropped together without roles: each one is a file of its own.
    let two = [
        picture(&d.path().join("a.png"), 40, 40),
        picture(&d.path().join("b.png"), 50, 50),
    ];
    let id = a
        .drop(json!({ "files": [{ "path": two[0] }, { "path": two[1] }] }))
        .await;
    let t = a.until("both", &id, |t| t["f"]["files"][1]["w"].is_u64()).await;
    assert_eq!(
        (
            t["f"]["files"][0]["role"].as_str(),
            t["f"]["files"][1]["role"].as_str()
        ),
        (Some("main"), Some("main"))
    );
    let lines = d.path().join("lines.json");
    std::fs::write(&lines, "[]").unwrap();
    let photo = picture(&d.path().join("shot.png"), 60, 30);
    let got = a
        .run(json!({ "t": "attach", "thing": id, "files": [{ "path": lines, "role": "part" }, { "path": photo, "role": "part", "name": "1-shot.png" }] }))
        .await
        .unwrap();
    assert_eq!(
        (got["files"][0]["mime"].as_str(), got["files"][0]["name"].as_str()),
        (Some("application/json"), Some("lines.json"))
    );
    assert_eq!(
        (got["files"][1]["mime"].as_str(), got["files"][1]["w"].as_u64()),
        (Some("image/png"), Some(60))
    );
    assert!(
        lines.exists() && photo.exists(),
        "a file that may not be taken is left alone"
    );
    let t = a.thing(&id).await;
    assert_eq!(t["f"]["files"].as_array().unwrap().len(), 4);
    let small = picture(&d.path().join("x.png"), 20, 20);
    a.run(
        json!({ "t": "attach", "thing": id, "files": [{ "path": small, "role": "thumb", "name": "a.png" }] }),
    )
    .await
    .unwrap();
    let t = a.thing(&id).await;
    let thumb = t["f"]["files"]
        .as_array()
        .unwrap()
        .iter()
        .find(|f| f["role"] == "thumb")
        .unwrap()
        .clone();
    assert_eq!(thumb["mime"], "image/png");
    // Notes beside paragraphs are words, and go out with the rest.
    a.run(json!({ "t": "set", "thing": id, "field": "say/2", "value": "ask Dad about windows" }))
        .await
        .unwrap();
    let f = a.call(json!({ "q": "find", "text": "windows" })).await.unwrap();
    assert_eq!(f["words"][0]["thing"]["id"], id);
    let out = tempfile::tempdir().unwrap();
    let r = a.run(json!({ "t": "take_out", "to": out.path() })).await.unwrap();
    let all = std::fs::read_to_string(Path::new(r["folder"].as_str().unwrap()).join("things.json")).unwrap();
    assert!(all.contains("ask Dad about windows"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_wifi_is_found_by_its_name_and_not_by_its_password() {
    let a = app("Desk PC").await;
    let wifi = json!({ "kind": "code", "title": "Guests", "text": "WIFI:T:WPA;S:Attic;P:marzipan;;" });
    a.call(json!({ "q": "drop", "drop": wifi })).await.unwrap();
    let found = |text: &'static str| a.call(json!({ "q": "find", "text": text }));
    assert_eq!(
        found("attic").await.unwrap()["words"].as_array().unwrap().len(),
        1
    );
    assert!(found("marzipan").await.unwrap()["words"]
        .as_array()
        .unwrap()
        .is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn the_lock_says_at_once_and_knows_its_key() {
    let a = app("Desk PC").await;
    a.run(json!({ "t": "lock.pin", "pin": "2580" })).await.unwrap();
    let key = a.ask("key", json!({})).await["key"].as_str().unwrap().to_string();
    a.run(json!({ "t": "lock.close" })).await.unwrap();
    let wrong = "ab".repeat(32);
    assert_eq!(
        a.run(json!({ "t": "lock.open", "key": wrong })).await,
        Err("wrong_password".into())
    );
    assert_eq!(a.core.state()["lock"]["open"], false);
    for _ in 0..5 {
        assert_eq!(
            a.run(json!({ "t": "lock.open", "pin": "0000" })).await,
            Err("wrong_password".into())
        );
    }
    // The state was told before the answer came back.
    let last = a
        .lines
        .lock()
        .unwrap()
        .iter()
        .rev()
        .find(|l| l["e"] == "state")
        .unwrap()
        .clone();
    assert!(
        last["state"]["lock"]["wait"].as_u64().unwrap() > 20_000,
        "{last:#}"
    );
    a.run(json!({ "t": "lock.open", "key": key })).await.unwrap();
    assert_eq!(a.core.state()["lock"]["open"], true);
}

#[tokio::test(flavor = "multi_thread")]
async fn exports_phones_and_addresses() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let z = d.path().join("WhatsApp Chat.zip");
    let mut w = zip::ZipWriter::new(std::fs::File::create(&z).unwrap());
    w.start_file("_chat.txt", zip::write::SimpleFileOptions::default())
        .unwrap();
    w.write_all("12/03/2026, 21:45 - Sam: hello\n12/03/2026, 21:46 - Sam: again\n".as_bytes())
        .unwrap();
    w.finish().unwrap();
    let l = a.ask("bring_look", json!({ "path": z })).await;
    assert_eq!(
        (l["from"].as_str(), l["things"].as_u64()),
        (Some("whatsapp"), Some(2))
    );
    let n = a.ask("near", json!({})).await;
    assert!(n["port"].as_u64().unwrap() > 0 && n["words"]["h"].as_str().unwrap().len() == 16);
    assert!(n["words"].get("name").is_none());
    a.run(json!({ "t": "pair.show" })).await.unwrap();
    assert_eq!(a.ask("near", json!({})).await["words"]["name"], "Desk PC");
    // A second start hands over the address it was opened with.
    let mut s = None;
    for _ in 0..100 {
        s = yfme_core::local::Line::open(a.dir.path()).await.ok();
        if s.is_some() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(30)).await;
    }
    let mut s = s.unwrap();
    s.ask(&json!({ "open": "yfme://thing/abc" }))
        .await
        .unwrap()
        .unwrap();
    s.ask(&json!({ "open": "chat", "paths": ["/tmp/a b.pdf"] }))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(a.events("open_files")[0]["paths"], json!(["/tmp/a b.pdf"]));
    s.ask(&json!({ "open": "chat" })).await.unwrap().unwrap();
    assert_eq!(
        (
            a.events("open_link")[0]["link"].as_str(),
            a.events("open_window")[0]["window"].as_str()
        ),
        (Some("yfme://thing/abc"), Some("chat"))
    );
    // A code from a message goes when the person said that codes go.
    a.run(json!({ "t": "setting", "name": "codes_after", "value": 10 }))
        .await
        .unwrap();
    let c = a.drop(json!({ "kind": "clip", "text": "482913", "until": 3_600_000, "more": { "clip": "text", "facts": [{ "f": "code", "v": "482913" }] } })).await;
    let t = a.thing(&c).await;
    let left = t["f"]["until"].as_u64().unwrap() - t["at"].as_u64().unwrap();
    assert_eq!(left, 600_000);
    // Without the model there are no words while recording, and that is said.
    assert_eq!(
        a.call(json!({ "q": "ask", "name": "hear", "args": { "path": z, "lang": "en", "hint": "Start a scan." } }))
            .await,
        Err("no_model".into())
    );
    let p = picture(&d.path().join("page.png"), 300, 400);
    assert!(a.ask("scan_page", json!({ "path": p })).await["path"].is_string());
}

/// iPhones, Macs and Windows have a reader of their own that knows more alphabets. The app asks it, once for each picture.
#[tokio::test(flavor = "multi_thread")]
async fn the_systems_own_reader_is_asked_once() {
    let a = app_on("Mac", "macos").await;
    let at = |n: &str| a.dir.path().join(n);
    let photo = a
        .drop(json!({ "kind": "photo", "files": [{ "path": picture(&at("a.png"), 60, 40) }] }))
        .await;
    a.wait("asked", || !a.events("words_wanted").is_empty()).await;
    let r = a.ask("to_read", json!({})).await;
    assert_eq!(
        (r["thing"].as_str(), r["pdf"].as_bool()),
        (Some(photo.as_str()), Some(false))
    );
    assert!(Path::new(r["path"].as_str().unwrap()).is_file());
    let line = |t: &str| json!([{ "text": t, "box": [0.1, 0.2, 0.3, 0.1] }]);
    let read = |id: &str, t: &str| json!({ "t": "read", "thing": id, "lines": line(t) });
    a.run(read(&photo, "Привет, мир")).await.unwrap();
    assert_eq!(a.thing(&photo).await["f"]["read"], "Привет, мир");
    let b = a.ask("boxes", json!({ "thing": photo })).await;
    assert_eq!(b["lines"].as_array().unwrap().len(), 1);
    assert_eq!(a.ask("to_read", json!({})).await["thing"], json!(null), "once");
    // Less than what stands there is not taken.
    a.run(read(&photo, "Прив")).await.unwrap();
    assert_eq!(a.thing(&photo).await["f"]["read"], "Привет, мир");

    // The pages of a scan. A text file needs nobody.
    std::fs::write(at("b.txt"), "plain words that need no reader").unwrap();
    let text = a
        .drop(json!({ "kind": "file", "files": [{ "path": at("b.txt") }] }))
        .await;
    a.until("the text", &text, |t| t["f"]["read"].is_string()).await;
    let scan = a
        .drop(json!({ "kind": "scan", "files": [{ "path": pdf(&at("c.pdf"), 1) }] }))
        .await;
    a.until("the scan", &scan, |t| t["f"]["job/words"]["done"].is_u64())
        .await;
    let r = a.ask("to_read", json!({})).await;
    assert_eq!(
        (r["thing"].as_str(), r["pdf"].as_bool()),
        (Some(scan.as_str()), Some(true))
    );
    // Hidden meanwhile: it is not asked for, and what was read is not written down.
    a.run(json!({ "t": "lock.pin", "pin": "2580" })).await.unwrap();
    a.run(json!({ "t": "hide", "ids": [scan] })).await.unwrap();
    assert_eq!(a.ask("to_read", json!({})).await["thing"], json!(null));

    // Another picture in the same thing is another picture.
    a.run(json!({ "t": "edit.keep", "thing": photo, "path": picture(&at("d.png"), 50, 50), "name": "d.png", "version": true }))
        .await
        .unwrap();
    a.until("read again", &photo, |t| t["f"]["job/words"]["done"].is_u64())
        .await;
    assert_eq!(a.ask("to_read", json!({})).await["thing"], json!(photo));
    a.run(json!({ "t": "setting", "name": "words", "value": false }))
        .await
        .unwrap();
    assert_eq!(
        a.ask("to_read", json!({})).await["thing"],
        json!(null),
        "switched off"
    );

    let l = app("Desk PC").await;
    let id = l
        .drop(json!({ "kind": "photo", "files": [{ "path": picture(&at("e.png"), 60, 40) }] }))
        .await;
    l.until("read", &id, |t| t["f"]["job/words"]["done"].is_u64())
        .await;
    assert_eq!(
        l.ask("to_read", json!({})).await["thing"],
        json!(null),
        "Linux has none"
    );
}

/// "Put new recipes here": asked until three were taken, and then by itself.
#[tokio::test(flavor = "multi_thread")]
async fn new_things_go_into_the_collection_they_suit() {
    let a = app("Desk PC").await;
    let means = |id: &str, v: [f32; 3]| {
        let l = v.iter().map(|x| x * x).sum::<f32>().sqrt();
        let v = yfme_core::jobs::meaning::pack(&v.map(|x| x / l));
        let db = a.core.log.lock_for_tests();
        db.execute(
            "INSERT OR REPLACE INTO vectors VALUES(?1,0,'meaning',?2)",
            rusqlite::params![id, v],
        )
        .unwrap();
    };
    let coll = a
        .run(json!({ "t": "coll.put", "fields": { "name": "Recipes" } }))
        .await
        .unwrap();
    let coll = coll.as_str().unwrap().to_string();
    let inside = format!("in/{coll}");
    let mut old = vec![];
    for i in 0..5 {
        let id = a
            .drop(json!({ "text": format!("recipe {i}"), "collections": if i < 4 { vec![&coll] } else { vec![] } }))
            .await;
        means(&id, [1.0, 0.1 * i as f32, 0.0]);
        old.push(id);
    }
    a.run(json!({ "t": "coll.put", "id": coll, "fields": { "auto": true } }))
        .await
        .unwrap();
    a.core.jobs.sort_in(&a.core, &old[4]).unwrap();
    assert_eq!(
        a.thing(&old[4]).await["f"]["fits"],
        json!(null),
        "it was there before"
    );
    tokio::time::sleep(Duration::from_millis(5)).await;

    let other = a.drop(json!({ "text": "a train ticket" })).await;
    means(&other, [0.0, 0.0, 1.0]);
    a.core.jobs.sort_in(&a.core, &other).unwrap();
    assert_eq!(a.thing(&other).await["f"]["fits"], json!(null));

    let waiting = || async { a.ask("fits", json!({ "collection": coll })).await["things"].clone() };
    for i in 0..5 {
        let id = a.drop(json!({ "text": format!("new recipe {i}") })).await;
        means(&id, [1.0, 0.15, 0.0]);
        a.core.jobs.sort_in(&a.core, &id).unwrap();
        let t = a.thing(&id).await;
        if i == 4 {
            assert_eq!(t["f"][&inside], json!(true), "three were taken");
            assert_eq!(waiting().await, json!([]));
            break;
        }
        assert_eq!(t["f"][&inside], json!(null), "{i}");
        assert_eq!(waiting().await[0]["id"], json!(id));
        // The second is refused, and it is not asked again.
        let said = if i == 1 {
            json!({ "fits": false })
        } else {
            json!({ (inside.clone()): true })
        };
        a.run(json!({ "t": "put", "thing": id, "fields": said }))
            .await
            .unwrap();
        a.core.jobs.sort_in(&a.core, &id).unwrap();
        assert_eq!(waiting().await, json!([]), "{i}");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_person_hears_of_one_copy_once_and_of_an_old_backup() {
    let a = app("Desk PC").await;
    let note = || a.core.state()["settings"]["note"].clone();
    let ahead = |days: u64| a.core.log.now() + days * DAY;
    a.core.backup_note(ahead(30)).unwrap();
    assert_eq!(note(), json!(null), "there is nothing to lose yet");
    a.drop(json!({ "text": "the only one" })).await;
    // From the first day: nobody should have to lose a chat to learn that there was one of it.
    a.core.backup_note(ahead(0)).unwrap();
    assert_eq!(note(), json!("one_copy"));
    a.run(json!({ "t": "setting", "name": "note", "value": null }))
        .await
        .unwrap();
    a.core.backup_note(ahead(100)).unwrap();
    assert_eq!(note(), json!(null), "once");

    let now = a.core.log.now();
    a.run(json!({ "t": "setting", "name": "backup_seen", "value": now }))
        .await
        .unwrap();
    // The note about one copy counts from now, as told a hundred days ahead would.
    a.run(json!({ "t": "setting", "name": "note_at", "value": now }))
        .await
        .unwrap();
    a.core.backup_note(ahead(13)).unwrap();
    assert_eq!(note(), json!(null));
    a.core.backup_note(ahead(15)).unwrap();
    assert_eq!(note(), json!("old_backup"));
    // A new backup takes it away, also one that another device made.
    a.run(json!({ "t": "setting", "name": "backup_seen", "value": ahead(15) }))
        .await
        .unwrap();
    a.core.backup_note(ahead(16)).unwrap();
    assert_eq!(note(), json!(null));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_phone_that_copies_itself_is_told_later_that_it_is_still_one_phone() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("Phone", "android").await;
    let note = || a.core.state()["settings"]["note"].clone();
    let ahead = |days: u64| a.core.log.now() + days * DAY;
    a.drop(json!({ "text": "the only one" })).await;
    a.core.backup_note(ahead(0)).unwrap();
    assert_eq!(note(), json!("one_copy"));
    a.run(json!({ "t": "copy.on", "folder": out.path().join("yfme"), "files": true, "sees": true }))
        .await
        .unwrap();
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    a.core.backup_note(ahead(1)).unwrap();
    assert_eq!(note(), json!(null), "there are two now");
    a.core.backup_note(ahead(8)).unwrap();
    assert_eq!(note(), json!("one_phone"));
    a.run(json!({ "t": "setting", "name": "note", "value": null }))
        .await
        .unwrap();
    a.core.backup_note(ahead(100)).unwrap();
    assert_eq!(note(), json!(null), "once");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_computer_keeps_everything_by_itself_as_long_as_there_is_room() {
    let a = app_on("Desk PC", "linux").await;
    let keep = yfme_core::keep::keep_of(&a.core.log, &a.core.log.me).unwrap();
    assert_eq!((keep.mode.as_str(), keep.by_itself), ("all", true));
    // Three files that another device has: one is too big for every disk.
    for (i, size) in [900u64 << 50, 60 << 20, 1 << 20].into_iter().enumerate() {
        let root = format!("{i}").repeat(64);
        let id = format!("{i}").repeat(32);
        let files = json!([{ "root": root, "size": size, "name": format!("{i}.bin"), "role": "main" }]);
        a.core
            .log
            .set_all(&[
                (id.clone(), "kind".into(), json!("file")),
                (id, "files".into(), files),
            ])
            .unwrap();
    }
    let wants = |k: &yfme_core::keep::Keep| -> Vec<u64> {
        let all = yfme_core::keep::wanted(&a.core.files, k, 10).unwrap();
        let mut s: Vec<u64> = all.iter().map(|w| w.size).collect();
        s.sort_unstable();
        s
    };
    assert_eq!(wants(&keep), [1 << 20, 60 << 20]);
    // What the person chose is done as they said.
    a.run(json!({ "t": "device.keep", "id": a.core.log.me, "keep": { "mode": "small", "up_to": 50 << 20 } }))
        .await
        .unwrap();
    let keep = yfme_core::keep::keep_of(&a.core.log, &a.core.log.me).unwrap();
    assert_eq!(wants(&keep), [1 << 20]);
    let b = app_on("Phone", "android").await;
    let keep = yfme_core::keep::keep_of(&b.core.log, &b.core.log.me).unwrap();
    assert_eq!((keep.mode.as_str(), keep.by_itself), ("small", false));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_thing_is_not_whole_before_its_file_is_in_it() {
    let a = app("Desk PC").await;
    let file = a.dir.path().join("a list.csv");
    std::fs::write(&file, b"a,b").unwrap();
    // Asked without a pause, because the moment between the two is short.
    for _ in 0..150 {
        let id = a
            .core
            .drop(yfme_core::thing::Drop {
                files: vec![yfme_core::thing::DropFile {
                    path: Some(file.to_string_lossy().into()),
                    ..Default::default()
                }],
                ..Default::default()
            })
            .await
            .unwrap();
        loop {
            let page = a.core.things(&Default::default(), None, 1).unwrap();
            for t in page.things.into_iter().chain(a.core.thing(&id).unwrap()) {
                assert!(
                    t.here < 1.0 || t.f.contains_key("files"),
                    "whole without its file"
                );
            }
            if a.core.thing(&id).unwrap().unwrap().here >= 1.0 {
                break;
            }
        }
    }
}
