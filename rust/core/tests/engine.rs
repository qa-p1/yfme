//! The whole core as the app uses it: dropping, asking, hiding, playing before all is here.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::time::{Duration, Instant};
use yfme_core::engine::Engine;
use yfme_core::files::PIECE;

#[tokio::test(flavor = "multi_thread")]
async fn each_drop_becomes_the_right_thing() {
    let a = app("Desk PC").await;
    for (d, kind) in [
        (json!({ "text": "Buy bread" }), "text"),
        (json!({ "text": "https://www.instagram.com/reel/abc/" }), "reel"),
        (
            json!({ "text": "look at this https://example.org/a?b=1." }),
            "link",
        ),
        (json!({ "text": "git stash pop" }), "code"),
        (json!({ "kind": "list", "text": "Tomatoes\nBasil" }), "list"),
    ] {
        let id = a.drop(d.clone()).await;
        let t = a.thing(&id).await;
        assert_eq!(t["kind"], kind, "{d}");
        assert_eq!(t["devices"], 1);
    }
    let t = a.call(json!({ "q": "things" })).await.unwrap();
    assert_eq!(t["things"].as_array().unwrap().len(), 5);
    // Two that came in the same millisecond may stand either way.
    let all = t["things"].as_array().unwrap();
    let l = &all.iter().find(|t| t["kind"] == "link").unwrap()["f"];
    assert_eq!(
        (l["link"]["url"].as_str(), l["link"]["host"].as_str()),
        (Some("https://example.org/a?b=1"), Some("example.org"))
    );
    assert_eq!(l["text"], "look at this https://example.org/a?b=1.");
    let wanted: Vec<Value> = a
        .lines
        .lock()
        .unwrap()
        .iter()
        .filter(|l| l["event"]["t"] == "save_wanted")
        .cloned()
        .collect();
    assert_eq!(wanted.len(), 2);
    assert!(a
        .call(json!({ "q": "drop", "drop": { "text": "  " } }))
        .await
        .is_err());

    // Files, several at once with one note, and a folder.
    let src = tempfile::tempdir().unwrap();
    for (n, b) in [("a.jpg", 10), ("b.jpg", 20), ("c.pdf", 30)] {
        std::fs::write(src.path().join(n), vec![7; b]).unwrap();
    }
    let p = |n: &str| src.path().join(n).to_string_lossy().to_string();
    let id = a
        .drop(json!({ "note": "The two", "files": [{ "path": p("a.jpg") }, { "path": p("b.jpg") }] }))
        .await;
    let t = a
        .until("files", &id, |t| t["f"]["files"].is_array() && t["here"] == 1.0)
        .await;
    assert_eq!(
        (
            t["kind"].as_str(),
            t["f"]["files"].as_array().unwrap().len(),
            t["here"].as_f64()
        ),
        (Some("photo"), 2, Some(1.0))
    );
    let id = a
        .drop(json!({ "files": [{ "path": src.path().to_string_lossy(), "folder": true, "name": "Stuff" }] }))
        .await;
    a.until("folder", &id, |t| t["f"]["files"][0]["count"] == 3).await;
    let f = a.ask("folder", json!({ "thing": id })).await;
    assert_eq!(
        (
            f["files"].as_u64(),
            f["list"][2]["name"].as_str(),
            f["list"][2]["here"].as_f64()
        ),
        (Some(3), Some("c.pdf"), Some(1.0))
    );
    // A file that is not there says so and does not stay half.
    let id = a.drop(json!({ "files": [{ "path": p("gone.zip") }] })).await;
    let t = a
        .until("gone", &id, |t| t["f"]["save"]["state"] == "failed")
        .await;
    assert_eq!(t["f"]["save"]["code"], "not_found");
}

#[tokio::test(flavor = "multi_thread")]
async fn hiding_leaves_no_trace() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let src = tempfile::tempdir().unwrap();
    let f = src.path().join("zebrafile.txt");
    std::fs::write(&f, "quokka quokka quokka").unwrap();
    let id = a
        .drop(json!({ "text": "marmoset plan", "note": "axolotl note", "files": [{ "path": f.to_string_lossy() }], "kind": "file" }))
        .await;
    a.until("file", &id, |t| t["here"] == 1.0 && t["f"]["files"].is_array())
        .await;
    b.until("file", &id, |t| t["here"] == 1.0 && t["f"]["files"].is_array())
        .await;
    let words = ["marmoset", "axolotl", "zebrafile", "quokka"];
    assert!(!find_in_files(b.dir.path(), &words).is_empty());
    a.run(json!({ "t": "hide", "ids": [id] })).await.unwrap();
    for x in [&a, &b] {
        let t = Instant::now();
        loop {
            // Not in search, not in the list, not in a single file.
            let found = x.call(json!({ "q": "find", "text": "marmoset" })).await.unwrap();
            let list = x.call(json!({ "q": "things" })).await.unwrap();
            x.core.files.log.settle().unwrap();
            let left = find_in_files(x.dir.path(), &words);
            if left.is_empty() && found["words"] == json!([]) && list["things"] == json!([]) {
                break;
            }
            assert!(t.elapsed() < Duration::from_secs(10), "{left:?} {found} {list}");
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
    }
    b.until("sealed file", &id, |t| t["here"] == 1.0).await;
    // With the PIN it opens on the other device, with its words and its file.
    a.run(json!({ "t": "lock.pin", "pin": "2580" })).await.unwrap();
    a.run(json!({ "t": "lock.close" })).await.unwrap();
    assert_eq!(
        a.call(json!({ "q": "things", "query": { "hidden": true } }))
            .await
            .unwrap_err(),
        "locked"
    );
    let t = Instant::now();
    while b.core.state()["lock"]["pin"] != true {
        assert!(t.elapsed() < Duration::from_secs(5));
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    b.run(json!({ "t": "lock.close" })).await.unwrap();
    assert_eq!(
        b.run(json!({ "t": "lock.open", "pin": "1111" }))
            .await
            .unwrap_err(),
        "wrong_password"
    );
    b.run(json!({ "t": "lock.open", "pin": "2580" })).await.unwrap();
    let list = b
        .call(json!({ "q": "things", "query": { "hidden": true } }))
        .await
        .unwrap();
    let t = &list["things"][0];
    assert_eq!(
        (t["f"]["text"].as_str(), t["f"]["files"][0]["name"].as_str()),
        (Some("marmoset plan"), Some("zebrafile.txt"))
    );
    let url = format!(
        "http://127.0.0.1:{}/{}/{}/zebrafile.txt",
        b.core.server.port,
        b.core.server.token,
        t["f"]["files"][0]["root"].as_str().unwrap()
    );
    assert_eq!(
        reqwest::get(&url).await.unwrap().text().await.unwrap(),
        "quokka quokka quokka"
    );
    // Changed while hidden, and shown again.
    b.run(json!({ "t": "set", "thing": id, "field": "note", "value": "ocelot" }))
        .await
        .unwrap();
    assert!(find_in_files(b.dir.path(), &["ocelot"]).is_empty());
    b.run(json!({ "t": "show", "ids": [id] })).await.unwrap();
    let t = a
        .until("shown", &id, |t| t["f"]["note"] == "ocelot" && t["here"] == 1.0)
        .await;
    assert_eq!(t["f"]["files"][0]["name"], "zebrafile.txt");
}

#[tokio::test(flavor = "multi_thread")]
async fn it_plays_before_it_is_all_here() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    b.run(json!({ "t": "device.keep", "id": b.core.log.me, "keep": { "mode": "small", "up_to": 1000 } }))
        .await
        .unwrap();
    pair(&a, &b).await;
    let src = tempfile::tempdir().unwrap();
    let f = src.path().join("film.mp4");
    let bytes: Vec<u8> = (0..PIECE * 40 + 500).map(|i| (i / 3 % 249) as u8).collect();
    std::fs::write(&f, &bytes).unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": f.to_string_lossy() }] }))
        .await;
    let t = b.until("the thing", &id, |t| t["f"]["files"].is_array()).await;
    let root = t["f"]["files"][0]["root"].as_str().unwrap().to_string();
    assert_eq!(t["here"], 0.0);
    let base = format!("http://127.0.0.1:{}", b.core.server.port);
    let url = format!("{base}/{}/{root}/film.mp4", b.core.server.token);
    let c = reqwest::Client::new();
    // The end is asked for first, as players do.
    let r = c.get(&url).header("range", "bytes=-700").send().await.unwrap();
    assert_eq!(
        (r.status().as_u16(), r.headers()["content-type"].to_str().unwrap()),
        (206, "video/mp4")
    );
    assert_eq!(
        r.headers()["content-range"].to_str().unwrap(),
        format!("bytes {}-{}/{}", bytes.len() - 700, bytes.len() - 1, bytes.len())
    );
    assert!(r.bytes().await.unwrap() == bytes[bytes.len() - 700..]);
    let (n, of) = b.core.files.progress(&root).unwrap();
    assert!(
        n < of && b.core.files.has_piece(&root, 40).unwrap(),
        "only what was needed: {n} of {of}"
    );
    // A reader that stops, stops the asking.
    let mut r = c.get(&url).send().await.unwrap();
    r.chunk().await.unwrap();
    drop(r);
    // What was on its way still comes, on a slow machine for a while.
    let mut n = 0;
    loop {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let now = b.core.files.progress(&root).unwrap().0;
        assert!(now < of, "it did not stop: {now} of {of}");
        if now == n {
            break;
        }
        n = now;
    }
    // All of it, and nothing without the token.
    assert!(c.get(&url).send().await.unwrap().bytes().await.unwrap() == bytes);
    assert_eq!(
        c.head(&url).send().await.unwrap().headers()["content-length"]
            .to_str()
            .unwrap(),
        bytes.len().to_string()
    );
    for (bad, code) in [
        (format!("{base}/{}/{root}/film.mp4", "0".repeat(32)), 403),
        (format!("{base}/"), 403),
        (
            format!("{base}/{}/{}/x", b.core.server.token, "0".repeat(64)),
            404,
        ),
        (
            format!("{base}/{}/..%2f..%2fetc/passwd", b.core.server.token),
            404,
        ),
    ] {
        let r = c.get(&bad).send().await.unwrap();
        assert_eq!(r.status().as_u16(), code, "{bad}");
        assert!(r.bytes().await.unwrap().is_empty());
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn one_core_for_one_folder_and_it_starts_again() {
    let a = app("Desk PC").await;
    let id = a.drop(json!({ "text": "still here" })).await;
    assert!(matches!(
        Engine::start(config(a.dir.path(), "again")).await,
        Err(yfme_core::CoreError::Locked)
    ));
    let App { core, dir, .. } = a;
    core.stop().await;
    let me = core.log.me.clone();
    drop(core);
    let t = Instant::now();
    let again = loop {
        match Engine::start(config(dir.path(), "x")).await {
            Ok(c) => break c,
            Err(_) => assert!(t.elapsed() < Duration::from_secs(10), "the folder is still held"),
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    };
    assert_eq!(again.log.me, me);
    assert_eq!(again.thing(&id).unwrap().unwrap().text("text"), "still here");
    assert_eq!(again.state()["me"]["name"], "Desk PC");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_removed_device_forgets_everything() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let src = tempfile::tempdir().unwrap();
    let f = src.path().join("pangolin.txt");
    std::fs::write(&f, "pangolin inside").unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": f.to_string_lossy() }] }))
        .await;
    b.until("the file", &id, |t| {
        t["here"] == 1.0 && t["f"]["files"].is_array()
    })
    .await;
    a.run(json!({ "t": "device.remove", "id": b.core.log.me }))
        .await
        .unwrap();
    let t = Instant::now();
    while !b.lines.lock().unwrap().iter().any(|l| l["e"] == "gone") {
        assert!(t.elapsed() < Duration::from_secs(10));
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert_eq!(find_in_files(b.dir.path(), &["pangolin"]), Vec::<String>::new());
    assert!(!b.dir.path().join("chat.key").exists());
    assert_eq!(a.core.state()["devices"], json!([]));
}
