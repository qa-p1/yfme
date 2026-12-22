#![allow(clippy::unwrap_used, clippy::expect_used)]
//! What is easy to miss, from the list in `docs/plan.md`, where no other test has it.
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::time::{Duration, Instant};
use yfme_core::folder;

async fn file(a: &App, dir: &std::path::Path, name: &str, len: usize) -> String {
    let p = dir.join(name);
    std::fs::write(&p, name.bytes().cycle().take(len).collect::<Vec<u8>>()).unwrap();
    let id = a.drop(json!({ "files": [{ "path": p }] })).await;
    a.until("taken in", &id, |t| t["f"]["files"].is_array()).await;
    id
}

/// The line of a thing on the Transfers page.
fn line(a: &App, id: &str) -> Value {
    a.core.state()["transfers"]
        .as_array()
        .unwrap()
        .iter()
        .find(|t| t["id"] == id)
        .cloned()
        .unwrap_or(Value::Null)
}

#[tokio::test(flavor = "multi_thread")]
async fn big_things_wait_for_wifi_and_all_for_a_charger() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let src = tempfile::tempdir().unwrap();
    let around = |wifi: bool, battery: u8, charging: bool| json!({ "t": "around", "wifi": wifi, "battery": battery, "charging": charging });
    b.run(json!({ "t": "setting", "name": "big_from", "value": 1_000_000 }))
        .await
        .unwrap();

    // On paid data: the small one comes, the big one says why it does not.
    b.run(around(false, 90, false)).await.unwrap();
    let small = file(&a, src.path(), "small.bin", 50_000).await;
    let big = file(&a, src.path(), "big.bin", 3_000_000).await;
    b.until("the small one", &small, |t| t["here"] == 1.0).await;
    b.wait("it says that it waits for Wi-Fi", || {
        line(&b, &big)["problem"] == "wifi"
    })
    .await;
    assert_eq!(line(&b, &big)["state"], "waiting");
    assert_eq!(b.thing(&big).await["here"], 0.0);
    // The person says so: it comes anyway. The next one comes when there is Wi-Fi.
    let other = file(&a, src.path(), "other.bin", 2_000_000).await;
    b.wait("the other one waits too", || {
        line(&b, &other)["problem"] == "wifi"
    })
    .await;
    b.run(json!({ "t": "move.anyway", "id": big })).await.unwrap();
    b.until("the big one", &big, |t| t["here"] == 1.0).await;
    assert_eq!(b.thing(&other).await["here"], 0.0);
    b.run(around(true, 90, false)).await.unwrap();
    b.until("with Wi-Fi", &other, |t| t["here"] == 1.0).await;

    // Hardly any battery: nothing by itself, but what a person asks for.
    b.run(around(true, 12, false)).await.unwrap();
    let (x, y) = (
        file(&a, src.path(), "x.bin", 40_000).await,
        file(&a, src.path(), "y.bin", 40_000).await,
    );
    b.wait("both wait for the battery", || {
        line(&b, &x)["problem"] == "battery" && line(&b, &y)["problem"] == "battery"
    })
    .await;
    b.run(json!({ "t": "get", "thing": x })).await.unwrap();
    b.until("the one asked for", &x, |t| t["here"] == 1.0).await;
    assert_eq!(b.thing(&y).await["here"], 0.0);
    b.run(around(true, 12, true)).await.unwrap();
    b.until("on the charger", &y, |t| t["here"] == 1.0).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_folder_with_very_many_files_and_links_in_circles() {
    // Making a hundred thousand files takes other systems minutes, before yfme does anything.
    let many = if cfg!(target_os = "linux") {
        100_000
    } else {
        10_000
    };
    let a = app("Desk PC").await;
    let src = tempfile::tempdir().unwrap();
    let top = src.path().join("Project");
    for d in 0..100 {
        let d = top.join(format!("part {d}"));
        std::fs::create_dir_all(&d).unwrap();
        for f in 0..many / 100 {
            // Every tenth is the same, as in folders of programs.
            let words = if f % 10 == 0 {
                "same".into()
            } else {
                format!("{} {f}", d.display())
            };
            std::fs::write(d.join(format!("{f}.txt")), words).unwrap();
        }
    }
    #[cfg(unix)]
    let links = {
        use std::os::unix::fs::symlink;
        symlink(&top, top.join("round")).unwrap();
        symlink("..", top.join("part 1").join("up")).unwrap();
        symlink("/etc/hosts", top.join("out")).unwrap();
        symlink("nowhere", top.join("broken")).unwrap();
        // This one stays inside and is a file, so it is taken as one.
        symlink("part 1/1.txt", top.join("inside.txt")).unwrap();
        4
    };
    #[cfg(not(unix))]
    let links = 0;
    let t = Instant::now();
    let id = a
        .drop(json!({ "files": [{ "path": top, "folder": true }] }))
        .await;
    assert!(
        t.elapsed() < Duration::from_secs(1),
        "the drop itself waits for nothing"
    );
    let v = loop {
        let v = a.thing(&id).await;
        if v["f"]["files"].is_array() {
            break v;
        }
        assert!(
            t.elapsed() < Duration::from_secs(300),
            "{:?}",
            a.core.state()["taking"]
        );
        // The app stays quick while it works.
        let q = Instant::now();
        a.call(json!({ "q": "things", "limit": 60 })).await.unwrap();
        assert!(
            q.elapsed() < Duration::from_secs(2),
            "a page took {:?}",
            q.elapsed()
        );
        tokio::time::sleep(Duration::from_millis(100)).await;
    };
    eprintln!("{many} files in {:?}", t.elapsed());
    let f = &v["f"]["files"][0];
    let inside = u64::from(links > 0);
    assert_eq!(f["count"], many + inside);
    let tree = folder::read(&a.core.files, f["root"].as_str().unwrap()).unwrap();
    assert_eq!(tree.skipped, links);
    let t = Instant::now();
    let list = a.ask("folder", json!({ "thing": id, "at": "part 7" })).await;
    assert_eq!(
        list["list"].as_array().unwrap().len(),
        500,
        "at most as many as were asked for"
    );
    assert!(
        t.elapsed() < Duration::from_secs(3),
        "one page of it took {:?}",
        t.elapsed()
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn what_is_pinned_stays_when_its_time_has_come() {
    let a = app("Desk PC").await;
    a.run(json!({ "t": "rule.put", "rule": { "id": "", "when": { "kind": "text" }, "then": [{ "do": "remove", "ms": 60_000 }], "on": true } }))
        .await
        .unwrap();
    let (kept, goes) = (
        a.drop(json!({ "text": "the code of the gate" })).await,
        a.drop(json!({ "text": "a parking ticket" })).await,
    );
    for id in [&kept, &goes] {
        a.until("the rule ran", id, |t| t["f"]["until"].is_u64()).await;
    }
    a.run(json!({ "t": "set", "thing": kept, "field": "pinned", "value": true }))
        .await
        .unwrap();
    let gone = a.core.log.blank(a.core.log.now() + 120_000).unwrap();
    assert_eq!(gone, [goes.clone()]);
    assert_eq!(a.thing(&kept).await["f"]["text"], "the code of the gate");
    assert!(a.thing(&goes).await["f"].get("text").is_none_or(Value::is_null));
}

#[tokio::test(flavor = "multi_thread")]
async fn thousands_of_files_into_a_watched_folder_come_once_each() {
    let a = app("Desk PC").await;
    let dir = tempfile::tempdir().unwrap();
    let watched = dir.path().join("Camera");
    std::fs::create_dir(&watched).unwrap();
    a.run(json!({ "t": "setting", "name": "watched", "value": [{ "path": watched, "on": true }] }))
        .await
        .unwrap();
    // It looks at what is there first; that stays where it is.
    tokio::time::sleep(Duration::from_millis(1500)).await;
    const MANY: usize = 5_000;
    for i in 0..MANY {
        std::fs::write(watched.join(format!("IMG_{i}.jpg")), format!("picture {i}")).unwrap();
    }
    let t = Instant::now();
    let count = || a.core.state()["counts"]["things"].as_u64().unwrap() as usize;
    while count() < MANY {
        assert!(t.elapsed() < Duration::from_secs(240), "only {} came", count());
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
    eprintln!("{MANY} files in {:?}", t.elapsed());
    tokio::time::sleep(Duration::from_secs(3)).await;
    assert_eq!(count(), MANY);
}
