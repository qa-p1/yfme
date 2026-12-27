#![allow(clippy::unwrap_used, clippy::expect_used)]
//! yfme is deleted from a phone and installed again: it is the same phone.
#[path = "common/app.rs"]
mod app;
use app::{app_on, config, pair, App};
use serde_json::{json, Value};
use std::path::Path;
use yfme_core::engine::Engine;

async fn copied(a: &App, folder: &Path) {
    a.run(json!({ "t": "copy.on", "folder": folder, "sees": true, "inside": true }))
        .await
        .unwrap();
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
}

/// The app and all that is in it goes.
async fn deleted(a: App) {
    a.core.stop().await;
    drop(a);
}

async fn back(name: &str, kind: &str, folder: &Path) -> (App, Value) {
    let b = app_on(name, kind).await;
    let r = b
        .run(json!({ "t": "backup.restore", "folder": folder, "stays": true, "same": true }))
        .await
        .unwrap();
    (b, r)
}

fn names(a: &App) -> Vec<String> {
    let s = a.core.state();
    let all = s["devices"].as_array().unwrap();
    all.iter()
        .map(|d| d["name"].as_str().unwrap().to_string())
        .collect()
}

#[tokio::test(flavor = "multi_thread")]
async fn it_goes_on_as_the_same_phone_and_nobody_pairs_again() {
    let out = tempfile::tempdir().unwrap();
    let (pc, a) = (app_on("Desk PC", "linux").await, app_on("iPhone", "iphone").await);
    pair(&pc, &a).await;
    let old = a.core.log.me.clone();
    a.run(json!({ "t": "device.rename", "id": old, "name": "Sam’s phone" }))
        .await
        .unwrap();
    a.run(json!({ "t": "setting", "name": "look", "value": "dark" }))
        .await
        .unwrap();
    let first = a.drop(json!({ "text": "from the first install" })).await;
    pc.until("the first", &first, |t| t["f"]["text"].is_string())
        .await;
    copied(&a, out.path()).await;
    // Made after the last copy: only the computer has it.
    let late = a.drop(json!({ "text": "after the copy" })).await;
    pc.until("the late one", &late, |t| t["f"]["text"].is_string())
        .await;
    deleted(a).await;

    let (b, r) = back("iPhone", "iphone", out.path()).await;
    assert_eq!((&r["same"], &r["devices"]), (&json!(true), &json!(0)));
    let s = b.core.state();
    assert_eq!(
        (&s["me"]["name"], &s["settings"]["look"]),
        (&json!("Sam’s phone"), &json!("dark"))
    );
    assert_ne!(b.core.log.me, old);
    assert_eq!(names(&b), ["Desk PC"]);
    assert_eq!(s["settings"]["old_devices"], json!([]));
    assert_eq!(b.thing(&first).await["by"], b.core.log.me.as_str(), "made here");
    // It is saved in the same folder already, and the switch says so.
    assert_eq!(b.ask("backup", json!({})).await["copy"]["on"], true);

    // Nobody types a code, and what is new goes both ways.
    let second = b.drop(json!({ "text": "from the second install" })).await;
    let there = pc
        .until("the second", &second, |t| t["f"]["text"].is_string())
        .await;
    assert_eq!(there["by"], b.core.log.me.as_str());
    let third = pc.drop(json!({ "text": "from the computer" })).await;
    b.until("the third", &third, |t| t["f"]["text"].is_string()).await;
    b.until("the late one", &late, |t| t["f"]["text"].is_string())
        .await;
    pc.wait("one phone", || names(&pc) == ["Sam’s phone"]).await;
    assert_eq!(pc.thing(&first).await["by"], b.core.log.me.as_str());
}

#[tokio::test(flavor = "multi_thread")]
async fn twice_while_the_computer_was_off() {
    let out = tempfile::tempdir().unwrap();
    let (pc, a) = (app_on("Desk PC", "linux").await, app_on("iPhone", "iphone").await);
    pair(&pc, &a).await;
    copied(&a, out.path()).await;
    pc.core.node.pause();
    deleted(a).await;
    let (b, _) = back("iPhone", "iphone", out.path()).await;
    b.drop(json!({ "text": "in between" })).await;
    b.run(json!({ "t": "copy.now" })).await.unwrap();
    b.wait("its copy", || !b.events("copied_out").is_empty()).await;
    deleted(b).await;
    let (c, r) = back("iPhone", "iphone", out.path()).await;
    assert_eq!(r["same"], true);
    assert_eq!(names(&c), ["Desk PC"]);
    pc.core.node.resume().await;
    let id = c.drop(json!({ "text": "from the third" })).await;
    pc.until("the third", &id, |t| t["f"]["text"].is_string()).await;
    pc.wait("one phone", || names(&pc) == ["iPhone"]).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_phone_that_was_removed_does_not_come_back() {
    let out = tempfile::tempdir().unwrap();
    let (pc, a) = (app_on("Desk PC", "linux").await, app_on("iPhone", "iphone").await);
    pair(&pc, &a).await;
    copied(&a, out.path()).await;
    let old = a.core.log.me.clone();
    deleted(a).await;
    pc.run(json!({ "t": "device.remove", "id": old })).await.unwrap();
    let (b, _) = back("iPhone", "iphone", out.path()).await;
    let id = b.drop(json!({ "text": "not for the computer" })).await;
    tokio::time::sleep(std::time::Duration::from_secs(3)).await;
    assert!(names(&pc).is_empty());
    let there = pc.call(json!({ "q": "thing", "id": id })).await;
    assert!(there.unwrap_or_default().is_null());
}

#[tokio::test(flavor = "multi_thread")]
async fn one_that_was_not_deleted_is_there_again_when_it_speaks() {
    let out = tempfile::tempdir().unwrap();
    let (pc, a) = (app_on("Desk PC", "linux").await, app_on("iPhone", "iphone").await);
    pair(&pc, &a).await;
    copied(&a, out.path()).await;
    let mine = a.drop(json!({ "text": "still mine" })).await;
    pc.until("it", &mine, |t| t["f"]["text"].is_string()).await;
    let was = a.core.log.me.clone();
    a.core.stop().await;
    let App { core, dir, .. } = a;
    drop(core);
    let (b, _) = back("iPhone", "iphone", out.path()).await;
    pc.wait("the new one", || {
        pc.core.log.next_of(&was).unwrap().as_deref() == Some(&b.core.log.me)
    })
    .await;
    assert_eq!(names(&pc).len(), 1);
    let mut c = config(dir.path(), "iPhone");
    c.kind = "iphone".into();
    let a = Engine::start(c).await.unwrap();
    pc.wait("both", || names(&pc).len() == 2).await;
    assert_eq!(pc.thing(&mine).await["by"], was.as_str());
    let id = "ab".repeat(16);
    a.log
        .set_all(&[
            (id.clone(), "kind".into(), json!("note")),
            (id.clone(), "text".into(), json!("alive")),
        ])
        .unwrap();
    a.node.nudge();
    b.until("alive", &id, |t| t["f"]["text"].is_string()).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn on_another_kind_of_device_it_is_a_new_one() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("iPhone", "iphone").await;
    a.drop(json!({ "text": "x" })).await;
    copied(&a, out.path()).await;
    deleted(a).await;
    let (b, r) = back("Desk PC", "linux", out.path()).await;
    assert_eq!((&r["same"], &r["devices"]), (&json!(false), &json!(1)));
    assert_eq!(names(&b), ["iPhone"]);
    // The person says that it is this one all the same.
    let id = b.core.state()["devices"][0]["id"].clone();
    b.run(json!({ "t": "device.same", "id": id })).await.unwrap();
    assert!(names(&b).is_empty());
    assert_eq!(b.core.state()["settings"]["old_devices"], json!([]));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_backup_with_a_password_in_the_same_folder_stays_as_it_is() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("iPhone", "iphone").await;
    a.drop(json!({ "text": "x" })).await;
    a.run(json!({ "t": "backup.run", "folder": out.path(), "password": "blue disk" }))
        .await
        .unwrap();
    a.wait("the backup", || !a.events("backed_up").is_empty()).await;
    copied(&a, out.path()).await;
    let c = a.ask("backup", json!({})).await["copy"].clone();
    assert_eq!(c["folder"], json!(out.path().join("yfme")));
    assert_eq!(c["problem"], Value::Null);
    // On each start the picked folder is told again. It is the same copy.
    let again = a
        .run(json!({ "t": "copy.on", "folder": out.path(), "sees": true, "inside": true }))
        .await
        .unwrap();
    assert_eq!(again["folder"], c["folder"]);
    // Picked again after yfme was deleted, the one without a password is found, and nobody is asked for one.
    let late = a.drop(json!({ "text": "later than the other backup" })).await;
    a.run(json!({ "t": "copy.now" })).await.unwrap();
    a.wait("the next copy", || a.events("copied_out").len() > 1).await;
    deleted(a).await;
    let (b, r) = back("iPhone", "iphone", out.path()).await;
    assert_eq!(b.thing(&late).await["f"]["text"], "later than the other backup");
    assert_eq!(r["same"], true);
    let c = b.ask("backup", json!({})).await["copy"].clone();
    assert_eq!(
        (&c["on"], &c["folder"]),
        (&json!(true), &json!(out.path().join("yfme")))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn from_a_backup_with_a_password_it_is_the_same_phone_too() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("iPhone", "iphone").await;
    a.drop(json!({ "text": "x" })).await;
    a.run(json!({ "t": "backup.run", "folder": out.path(), "password": "blue disk" }))
        .await
        .unwrap();
    a.wait("the backup", || !a.events("backed_up").is_empty()).await;
    deleted(a).await;
    let b = app_on("iPhone", "iphone").await;
    let r = b
        .run(json!({ "t": "backup.restore", "folder": out.path(), "password": "blue disk", "stays": true, "same": true }))
        .await
        .unwrap();
    assert_eq!(r["same"], true);
    assert!(names(&b).is_empty());
    // It is saved from then on, without anybody turning that on.
    let c = b.ask("backup", json!({})).await["copy"].clone();
    assert_eq!(
        (&c["on"], &c["folder"]),
        (&json!(true), &json!(out.path().join("yfme")))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_copy_of_an_earlier_yfme_says_only_how_the_phone_was_called() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("iPhone", "iphone").await;
    a.drop(json!({ "text": "x" })).await;
    copied(&a, out.path()).await;
    let b = yfme_core::backup::open_without(out.path()).unwrap().unwrap();
    let mut head = b.head().unwrap().unwrap();
    head.who = None;
    a.core.stop().await;
    b.run(&a.core.files, head, |_, _| true).unwrap();
    drop(a);
    let (b, r) = back("iPhone", "iphone", out.path()).await;
    assert_eq!(r["same"], true);
    assert!(names(&b).is_empty());
}

/// A phone hands the core a key from its safe, which is there again after a new install on an iPhone.
async fn with_safe(dir: &Path, safe: &str) -> Engine {
    let mut c = config(dir, "iPhone");
    c.kind = "iphone".into();
    c.key = Some(safe.repeat(32));
    Engine::start(c).await.unwrap()
}

async fn call(e: &Engine, v: Value) -> Value {
    e.call(serde_json::from_value(v).unwrap()).await.unwrap()
}

#[tokio::test(flavor = "multi_thread")]
async fn the_phone_knows_itself_and_a_new_phone_is_asked() {
    let (out, d) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let a = with_safe(d.path(), "0a").await;
    call(&a, json!({ "q": "drop", "drop": { "text": "x" } })).await;
    call(&a, json!({ "q": "run", "command": { "t": "copy.on", "folder": out.path(), "sees": true, "inside": true } })).await;
    let t = std::time::Instant::now();
    while a.copy_state()["at"].is_null() {
        assert!(t.elapsed().as_secs() < 20);
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    a.stop().await;
    drop(a);
    let look = json!({ "q": "ask", "name": "restore_look", "args": { "folder": out.path() } });
    let back = json!({ "q": "run", "command": { "t": "backup.restore", "folder": out.path() } });
    for (safe, says, same) in [("0b", "ask", false), ("0a", "yes", true)] {
        let d = tempfile::tempdir().unwrap();
        let b = with_safe(d.path(), safe).await;
        assert_eq!(call(&b, look.clone()).await["same"], says);
        assert_eq!(call(&b, back.clone()).await["same"], same);
        b.stop().await;
    }
}
