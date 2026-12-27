#![allow(clippy::unwrap_used, clippy::expect_used)]
//! The copy that stays when yfme is deleted.
#[path = "common/app.rs"]
mod app;
use app::{app_on, config, App};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use yfme_core::backup;
use yfme_core::engine::Engine;

fn write(dir: &Path, name: &str, bytes: &[u8]) -> PathBuf {
    let p = dir.join(name);
    std::fs::create_dir_all(p.parent().unwrap()).unwrap();
    std::fs::write(&p, bytes).unwrap();
    p
}

async fn drop_file(a: &App, name: &str, bytes: &[u8]) -> (String, String) {
    let d = tempfile::tempdir().unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": write(d.path(), name, bytes) }] }))
        .await;
    let t = a.until("file", &id, |t| t["f"]["files"].is_array()).await;
    (id, t["f"]["files"][0]["root"].as_str().unwrap().to_string())
}

async fn on(a: &App, folder: &Path) -> Value {
    a.run(json!({ "t": "copy.on", "folder": folder, "files": true, "sees": true }))
        .await
        .unwrap()
}

/// Everything of the log in the copy, as text.
fn words(folder: &Path) -> String {
    let b = backup::open_without(folder).unwrap().unwrap();
    let h = b.head().unwrap().unwrap();
    let all: Vec<_> = h.logs.iter().map(|l| b.log_part(l).unwrap()).collect();
    serde_json::to_string(&all).unwrap()
}

fn words_or(folder: &Path) -> String {
    match backup::open_without(folder).map(|b| b.map(|b| b.head())) {
        Ok(Some(Ok(Some(_)))) => words(folder),
        _ => String::new(),
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn the_chat_stays_when_the_app_is_deleted() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("Documents/yfme");
    let a = app_on("Phone", "android").await;
    let note = a.drop(json!({ "text": "the wifi code is 4711" })).await;
    let (file, root) = drop_file(&a, "Rent.pdf", b"the only copy").await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    let s = a.ask("backup", json!({})).await["copy"].clone();
    assert_eq!(s["on"], true, "{s}");
    assert_eq!(s["problem"], Value::Null);
    assert_eq!(s["things"], 2);
    // The files live there once, under their own names.
    let kept = a.core.files.known(&root).unwrap().unwrap().path;
    assert!(kept.starts_with(&folder) && kept.ends_with("Rent.pdf"));
    assert!(folder.join(".nomedia").exists());
    let b = backup::open_without(&folder).unwrap().unwrap();
    let h = b.head().unwrap().unwrap();
    assert!(h.files.is_empty(), "nothing is there twice");
    assert_eq!(h.beside.len(), 1);
    // By itself after a change.
    let later = a.drop(json!({ "text": "came later" })).await;
    a.run(json!({ "t": "copy.now" })).await.unwrap();
    a.wait("the next copy", || words(&folder).contains("came later"))
        .await;

    // Deleted, with all that was inside.
    a.core.stop().await;
    drop(a);
    let b = app_on("Phone", "android").await;
    let new = b
        .drop(json!({ "text": "written after it was installed again" }))
        .await;
    let look = b.ask("copy_look", json!({ "folder": folder })).await;
    assert_eq!(look["things"], 3);
    assert_eq!(look["mine"], false);
    // Nothing is written over it.
    assert_eq!(on(&b, &folder).await["other"], true);
    let r = b
        .run(json!({ "t": "backup.restore", "folder": folder, "here": true }))
        .await
        .unwrap();
    assert_eq!(r["damaged"], 0);
    assert_eq!(b.thing(&note).await["f"]["text"], "the wifi code is 4711");
    assert_eq!(b.thing(&later).await["f"]["text"], "came later");
    assert_eq!(b.thing(&file).await["f"]["files"][0]["name"], "Rent.pdf");
    assert_eq!(b.core.files.piece(&root, 0).unwrap(), b"the only copy");
    assert_eq!(
        b.core.files.known(&root).unwrap().unwrap().path,
        kept,
        "it did not move"
    );
    // And the copy goes on, with what is new.
    b.run(json!({ "t": "copy.now" })).await.unwrap();
    b.wait("the copy goes on", || {
        words(&folder).contains("written after it was installed again")
    })
    .await;
    assert_eq!(
        b.thing(&new).await["f"]["text"],
        "written after it was installed again"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn another_chat_is_never_written_over() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    a.drop(json!({ "text": "the old chat" })).await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    a.core.stop().await;
    let b = app_on("Phone", "android").await;
    b.drop(json!({ "text": "the new chat" })).await;
    let r = b
        .run(json!({ "t": "copy.on", "folder": folder, "files": true, "sees": true, "beside": true }))
        .await
        .unwrap();
    assert!(r["folder"].as_str().unwrap().ends_with("yfme 2"));
    b.wait("the copy", || !b.events("copied_out").is_empty()).await;
    assert!(words(&folder).contains("the old chat"));
    assert!(words(&out.path().join("yfme 2")).contains("the new chat"));
    // Brought back later, the two are one, in the first folder. The second goes when all of it is in there.
    b.run(json!({ "t": "backup.restore", "folder": folder, "here": true }))
        .await
        .unwrap();
    b.run(json!({ "t": "copy.now" })).await.unwrap();
    b.wait("one copy", || !out.path().join("yfme 2").exists()).await;
    let w = words(&folder);
    assert!(w.contains("the old chat") && w.contains("the new chat"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_copy_that_cannot_be_seen_is_left_alone() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    std::fs::create_dir_all(folder.join("yfme-backup")).unwrap();
    let a = app_on("Phone", "android").await;
    a.drop(json!({ "text": "new" })).await;
    let look = a.ask("copy_look", json!({ "folder": folder })).await;
    assert_eq!(look["hidden"], true);
    let r = a
        .run(json!({ "t": "copy.on", "folder": folder, "files": true }))
        .await;
    assert_eq!(r, Err("no_permission".into()));
    assert_eq!(std::fs::read_dir(folder.join("yfme-backup")).unwrap().count(), 0);
    // The new chat is safe too, next to it.
    let r = a
        .run(json!({ "t": "copy.on", "folder": folder, "files": true, "beside": true }))
        .await
        .unwrap();
    assert_eq!(r["other"], true);
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    assert!(words(&out.path().join("yfme 2")).contains("new"));
    assert_eq!(std::fs::read_dir(folder.join("yfme-backup")).unwrap().count(), 0);
}

#[tokio::test(flavor = "multi_thread")]
async fn hidden_words_and_loose_copies_leave_the_copy() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    let secret = a.drop(json!({ "text": "a secret plan" })).await;
    a.run(json!({ "t": "clip.take", "copied": { "text": "copied by the way" } }))
        .await
        .unwrap();
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    assert!(words(&folder).contains("a secret plan"));
    assert!(!words(&folder).contains("copied by the way"));
    a.run(json!({ "t": "hide", "ids": [secret] })).await.unwrap();
    a.run(json!({ "t": "copy.now" })).await.unwrap();
    a.wait("the words go", || !words(&folder).contains("a secret plan"))
        .await;
    // It comes back as it was: hidden, and not as an empty line of the clipboard.
    let b = app_on("Phone", "android").await;
    b.run(json!({ "t": "backup.restore", "folder": folder, "here": true }))
        .await
        .unwrap();
    let t = yfme_core::hidden::look(&b.core.files, &b.core.seal, &secret)
        .unwrap()
        .unwrap();
    assert_eq!(t.text("text"), "a secret plan");
    let clips = b
        .call(json!({ "q": "things", "query": { "kinds": ["clip"] }, "limit": 10 }))
        .await
        .unwrap();
    assert_eq!(
        clips["things"].as_array().or(clips.as_array()).map(Vec::len),
        Some(0),
        "{clips}"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn turned_off_everything_is_inside_again() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    let (_, root) = drop_file(&a, "Rent.pdf", b"the only copy").await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    a.run(json!({ "t": "copy.off" })).await.unwrap();
    assert!(!folder.exists());
    let k = a.core.files.known(&root).unwrap().unwrap();
    assert!(k.path.starts_with(a.dir.path()));
    assert_eq!(a.core.files.piece(&root, 0).unwrap(), b"the only copy");
    let s = a.ask("backup", json!({})).await["copy"].clone();
    assert_eq!((&s["on"], &s["off"]), (&json!(false), &json!(true)));
}

#[tokio::test(flavor = "multi_thread")]
async fn it_can_be_turned_off_when_its_folder_is_gone() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    let (id, root) = drop_file(&a, "Rent.pdf", b"deleted by hand").await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    std::fs::remove_dir_all(&folder).unwrap();
    a.run(json!({ "t": "copy.off" })).await.unwrap();
    assert!(!a.core.files.away());
    // It does not say that the file is here when it is not.
    assert!(!a.core.files.whole(&root).unwrap());
    assert_eq!(a.thing(&id).await["f"]["files"][0]["name"], "Rent.pdf");
    let (_, root) = drop_file(&a, "Next.pdf", b"kept inside").await;
    assert_eq!(a.core.files.piece(&root, 0).unwrap(), b"kept inside");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_folder_that_was_taken_away_is_said_and_nothing_is_lost() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    a.drop(json!({ "text": "still here" })).await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    std::fs::rename(&folder, out.path().join("elsewhere")).unwrap();
    a.drop(json!({ "text": "and this" })).await;
    assert!(a.core.copy_step(None).is_none());
    assert_eq!(a.core.copy_state()["problem"], "no_permission");
    assert!(!folder.exists(), "it is not made anew behind the person's back");
    std::fs::rename(out.path().join("elsewhere"), &folder).unwrap();
    assert!(a.core.copy_step(None).is_some());
    assert!(words(&folder).contains("and this"));
    // Turned on again after all of it was deleted: it begins anew, and says so to nobody who did not ask.
    std::fs::remove_dir_all(&folder).unwrap();
    assert!(a.core.copy_step(None).is_none());
    a.core.backup_note(a.core.log.now()).unwrap();
    assert_eq!(a.core.state()["settings"]["note"], "copy_stands");
    on(&a, &folder).await;
    a.wait("again", || words_or(&folder).contains("and this")).await;
    a.core.backup_note(a.core.log.now()).unwrap();
    assert_eq!(a.core.state()["settings"]["note"], Value::Null);
    // Only the chat was deleted there: it is written again.
    std::fs::remove_dir_all(folder.join("yfme-backup")).unwrap();
    assert!(a.core.copy_step(None).is_some());
    assert!(words(&folder).contains("still here"));
}

#[tokio::test(flavor = "multi_thread")]
async fn many_small_changes_stay_small() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    on(&a, &folder).await;
    for i in 0..60 {
        a.drop(json!({ "text": format!("line {i}") })).await;
        a.core.copy_step(None).unwrap();
    }
    let b = backup::open_without(&folder).unwrap().unwrap();
    let h = b.head().unwrap().unwrap();
    assert!(h.logs.len() <= 41, "{}", h.logs.len());
    assert_eq!(
        std::fs::read_dir(folder.join("yfme-backup/log")).unwrap().count(),
        h.logs.len()
    );
    assert!(b.check().unwrap().is_empty());
    let n = app_on("Phone", "android").await;
    n.run(json!({ "t": "backup.restore", "folder": folder, "here": true }))
        .await
        .unwrap();
    assert_eq!(n.core.log.counts().unwrap().things, 60);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_damaged_file_is_named_and_the_rest_comes_back() {
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().join("yfme");
    let a = app_on("Phone", "android").await;
    let (_, good) = drop_file(&a, "good.txt", b"good").await;
    let (_, bad) = drop_file(&a, "bad.txt", b"what it was").await;
    on(&a, &folder).await;
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    let at = a.core.files.known(&bad).unwrap().unwrap().path;
    a.core.stop().await;
    std::fs::write(&at, b"what it is!").unwrap();
    let b = app_on("Phone", "android").await;
    let r = b
        .run(json!({ "t": "backup.restore", "folder": folder, "here": true }))
        .await
        .unwrap();
    assert_eq!(r["damaged"], 1);
    assert_eq!(std::fs::read(&at).unwrap(), b"what it is!", "nobody touched it");
    assert_eq!(b.core.files.piece(&good, 0).unwrap(), b"good");
    // On a computer the same folder is read like a stick: its files are copied, and it stays as it is.
    let pc = app_on("Desk PC", "linux").await;
    pc.run(json!({ "t": "backup.restore", "folder": folder }))
        .await
        .unwrap();
    assert!(pc
        .core
        .files
        .known(&good)
        .unwrap()
        .unwrap()
        .path
        .starts_with(pc.dir.path()));
    assert_eq!(pc.ask("backup", json!({})).await["copy"]["on"], false);
}

#[tokio::test(flavor = "multi_thread")]
async fn an_iphone_copies_the_files_into_the_folder_that_was_picked() {
    let out = tempfile::tempdir().unwrap();
    let a = app_on("iPhone", "iphone").await;
    let (_, root) = drop_file(&a, "Rent.pdf", b"the only copy").await;
    a.run(json!({ "t": "copy.on", "folder": out.path(), "sees": true }))
        .await
        .unwrap();
    a.wait("the copy", || !a.events("copied_out").is_empty()).await;
    assert!(a
        .core
        .files
        .known(&root)
        .unwrap()
        .unwrap()
        .path
        .starts_with(a.dir.path()));
    // The same folder has another path after the phone was started again.
    let moved = out.path().join("again");
    std::fs::create_dir(&moved).unwrap();
    std::fs::rename(out.path().join("yfme-backup"), moved.join("yfme-backup")).unwrap();
    a.run(json!({ "t": "copy.on", "folder": moved, "sees": true }))
        .await
        .unwrap();
    assert!(a.core.copy_step(None).is_some());
    let b = app_on("iPhone", "iphone").await;
    b.run(json!({ "t": "backup.restore", "folder": moved }))
        .await
        .unwrap();
    assert_eq!(b.core.files.piece(&root, 0).unwrap(), b"the only copy");
    b.run(json!({ "t": "copy.on", "folder": moved, "sees": true }))
        .await
        .unwrap();
    assert!(b.core.copy_step(None).is_some());
}

#[tokio::test(flavor = "multi_thread")]
async fn data_that_android_kept_opens_though_the_key_of_the_phone_is_new() {
    let dir = tempfile::tempdir().unwrap();
    let start = |key: &str| {
        let mut c = config(dir.path(), "Phone");
        c.kind = "android".into();
        c.key = Some(key.repeat(32));
        Engine::start(c)
    };
    let a = start("0a").await.unwrap();
    let old = a.log.me.clone();
    let id = a
        .call(serde_json::from_value(json!({ "q": "drop", "drop": { "text": "kept by Android" } })).unwrap())
        .await
        .unwrap();
    a.stop().await;
    drop(a);
    let b = start("0b").await.unwrap();
    assert_ne!(b.log.me, old);
    assert_eq!(
        b.log.thing(id.as_str().unwrap()).unwrap().unwrap().text("text"),
        "kept by Android"
    );
    // It is the same phone: there is nothing to ask, and no second one on the list.
    assert_eq!(b.state()["settings"]["old_devices"], json!([]));
    assert_eq!(b.state()["devices"], json!([]));
}
