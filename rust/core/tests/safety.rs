//! What somebody would do who wants to lose a file, or to read one that is not theirs.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;
use tempfile::TempDir;
use yfme_core::files::{Files, How};
use yfme_core::keep;
use yfme_core::log::{Log, DAY};

fn files() -> (Files, TempDir) {
    let d = tempfile::tempdir().unwrap();
    let l = Arc::new(Log::open(&d.path().join("log.db"), "me").unwrap());
    (Files::new(l, d.path().join("files")).unwrap(), d)
}

fn write(dir: &Path, name: &str, b: &[u8]) -> PathBuf {
    let p = dir.join(name);
    std::fs::create_dir_all(p.parent().unwrap()).unwrap();
    std::fs::write(&p, b).unwrap();
    p
}

fn belongs(f: &Files, id: &str, root: &str) {
    f.log
        .set_all(&[
            (id.into(), "kind".into(), json!("file")),
            (
                id.into(),
                "files".into(),
                json!([{ "role": "main", "name": "a", "root": root, "size": 1 }]),
            ),
        ])
        .unwrap();
}

const ONE: &str = "00000000000000000000000000000001";

// ---- files ----

#[test]
fn a_damaged_copy_here_is_no_reason_to_throw_a_good_one_away() {
    let (f, d) = files();
    let got = f
        .keep(&write(d.path(), "in/a.bin", &[7; 100_000]), "a.bin", How::Copy)
        .unwrap();
    // The same length, so that only its bytes tell.
    let ours = f.known(&got.root).unwrap().unwrap().path;
    let at = std::fs::metadata(&ours).unwrap().modified().unwrap();
    std::fs::write(&ours, vec![8; 100_000]).unwrap();
    // And at the same moment as far as the disk can tell, because it was only just written.
    let w = std::fs::File::options().write(true).open(&ours).unwrap();
    w.set_modified(at).unwrap();
    drop(w);
    let again = write(d.path(), "in/b.bin", &[7; 100_000]);
    f.keep(&again, "b.bin", How::Take).unwrap();
    assert!(f.verify(&got.root).unwrap(), "the good one was removed");
}

#[test]
fn what_lies_in_our_folder_does_not_turn_into_what_lies_elsewhere() {
    let (f, d) = files();
    let p = write(d.path(), "in/a.bin", &[7; 100_000]);
    let got = f.keep(&p, "a.bin", How::Copy).unwrap();
    f.keep(&p, "a.bin", How::Stay).unwrap();
    std::fs::remove_file(&p).unwrap();
    assert!(!f.known(&got.root).unwrap().unwrap().stays);
    assert_eq!(f.piece(&got.root, 0).unwrap().len(), 100_000);
}

#[test]
fn a_disk_that_is_not_there_is_not_a_disk_that_lost_everything() {
    let (f, d) = files();
    let got = f.keep_bytes(&[7; 1000], "a.bin").unwrap();
    belongs(&f, ONE, &got.root);
    let (here, away) = (d.path().join("files"), d.path().join("unplugged"));
    std::fs::rename(&here, &away).unwrap();
    assert!(f.piece(&got.root, 0).is_err());
    assert!(!f.verify(&got.root).unwrap_or(false));
    // yfme is started meanwhile. The empty place where the disk was is not taken for the disk.
    let f = Files::new(f.log.clone(), here.clone()).unwrap();
    f.mend().unwrap();
    assert!(!f.verify(&got.root).unwrap_or(false));
    let _ = std::fs::remove_dir_all(&here);
    std::fs::rename(&away, &here).unwrap();
    assert!(f.verify(&got.root).unwrap(), "it is there again");
}

#[test]
fn an_original_that_was_away_for_a_while_is_found_again() {
    let (f, d) = files();
    let p = write(d.path(), "stick/film.mp4", &[7; 5_000_000]);
    let got = f.keep(&p, "film.mp4", How::Stay).unwrap();
    belongs(&f, ONE, &got.root);
    std::fs::rename(d.path().join("stick"), d.path().join("pocket")).unwrap();
    assert!(f.piece(&got.root, 0).is_err());
    assert!(!f.whole(&got.root).unwrap());
    assert_eq!(f.find_again().unwrap(), Vec::<String>::new());
    std::fs::rename(d.path().join("pocket"), d.path().join("stick")).unwrap();
    assert_eq!(f.find_again().unwrap(), std::slice::from_ref(&got.root));
    assert_eq!(f.piece(&got.root, 1).unwrap().len(), 5_000_000 - 4 * 1024 * 1024);
    assert!(f.known(&got.root).unwrap().unwrap().stays);
}

#[test]
fn moving_the_folder_overwrites_nothing_that_is_there() {
    let (f, d) = files();
    let got = f.keep_bytes(b"mine", "Rent.pdf").unwrap();
    let from = f.known(&got.root).unwrap().unwrap().path;
    let rel = from.strip_prefix(d.path().join("files")).unwrap().to_path_buf();
    let to = d.path().join("other");
    let theirs = write(&to, rel.to_str().unwrap(), b"somebody else's");
    f.move_to(&to, |_, _| {}).unwrap();
    assert_eq!(std::fs::read(&theirs).unwrap(), b"somebody else's");
    assert_eq!(f.piece(&got.root, 0).unwrap(), b"mine");
}

#[test]
fn a_clock_that_jumps_while_a_file_is_taken_in_costs_nothing() {
    let (f, _d) = files();
    let got = f.keep_bytes(b"recording", "voice.m4a").unwrap();
    f.log.skew.store(400 * DAY as i64, Ordering::Relaxed);
    keep::sweep(&f).unwrap();
    assert!(f.whole(&got.root).unwrap(), "swept before its thing spoke of it");
}

#[test]
fn a_file_that_comes_back_during_a_sweep_stays() {
    let (f, d) = files();
    let got = f.keep_bytes(b"one", "a.txt").unwrap();
    f.log.lock_for_tests().execute("DELETE FROM fresh", []).unwrap();
    // The sweep has made its list, and right then the same file is dropped again.
    assert_eq!(f.orphans().unwrap(), std::slice::from_ref(&got.root));
    let again = write(d.path(), "in/b.txt", b"one");
    f.keep(&again, "b.txt", How::Take).unwrap();
    assert_eq!(f.forget_orphan(&got.root).unwrap(), 0);
    assert_eq!(f.piece(&got.root, 0).unwrap(), b"one");
}

#[test]
fn what_is_written_down_is_on_the_disk() {
    let (f, _d) = files();
    let n: u32 = f
        .log
        .lock_for_tests()
        .query_row("PRAGMA synchronous", [], |r| r.get(0))
        .unwrap();
    // A change that another device has and that a power cut takes back here would give its number to a second one.
    assert_eq!(n, 2);
}

#[tokio::test(flavor = "multi_thread")]
async fn two_files_of_one_name_in_one_drop_are_both_kept() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let (x, y) = (
        write(d.path(), "x/IMG_1.txt", b"first"),
        write(d.path(), "y/IMG_1.txt", b"second"),
    );
    let id = a
        .drop(json!({ "files": [{ "path": x, "take": true }, { "path": y, "take": true }] }))
        .await;
    let t = a.until("both", &id, |t| t["f"]["files"].is_array()).await;
    let mut all: Vec<Vec<u8>> = t["f"]["files"]
        .as_array()
        .unwrap()
        .iter()
        .map(|f| a.core.files.piece(f["root"].as_str().unwrap(), 0).unwrap())
        .collect();
    all.sort();
    assert_eq!(all, [b"first".to_vec(), b"second".to_vec()]);
}

#[test]
fn nobody_may_count_on_what_no_thing_speaks_of() {
    let (f, _d) = files();
    let got = f.keep_bytes(b"left over", "a.txt").unwrap();
    assert!(
        !keep::vouch(&f, &got.root, "other").unwrap(),
        "the next sweep takes it"
    );
    belongs(&f, ONE, &got.root);
    assert!(keep::vouch(&f, &got.root, "other").unwrap());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_clock_that_starts_wrong_lets_nothing_go_for_good() {
    let d = tempfile::tempdir().unwrap();
    let core = yfme_core::engine::Engine::start(config(d.path(), "Home"))
        .await
        .unwrap();
    let a = |v: Value| core.call(serde_json::from_value(v).unwrap());
    let id = a(json!({ "q": "drop", "drop": { "text": "removed by mistake" } }))
        .await
        .unwrap();
    a(json!({ "q": "run", "command": { "t": "remove", "ids": [id] } }))
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(500)).await;
    core.stop().await;
    drop(core);
    // The last minute was written down years ago, as far as this clock knows now.
    {
        let l = Log::open(&d.path().join("log.db"), "x").unwrap();
        let old = l.now() - 400 * DAY;
        l.set_local("minute", &json!(old)).unwrap();
        let db = l.lock_for_tests();
        db.execute(
            "UPDATE fields SET value=?1 WHERE field='removed'",
            [old.to_string()],
        )
        .unwrap();
        db.execute("UPDATE things SET removed=?1", [old]).unwrap();
    }
    let core = yfme_core::engine::Engine::start(config(d.path(), "Home"))
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(1500)).await;
    let t = core.log.thing(id.as_str().unwrap()).unwrap().unwrap();
    assert_eq!(t.text("text"), "removed by mistake");
    core.stop().await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_folder_that_was_copied_for_yfme_is_moved_and_stays() {
    let a = app("Phone").await;
    let d = tempfile::tempdir_in(&a.core.dir).unwrap();
    write(d.path(), "Trip/one.txt", b"one");
    write(d.path(), "Trip/deep/two.txt", b"two");
    write(d.path(), "Trip/deep/again.txt", b"one");
    let from = d.path().join("Trip");
    let id = a
        .drop(json!({ "files": [{ "path": from, "folder": true, "take": true }] }))
        .await;
    a.until("folder", &id, |t| t["f"]["files"].is_array()).await;
    assert!(
        !from.exists(),
        "it would go with the inbox after a week, and only it had the files"
    );
    for (at, name, words) in [
        ("", "one.txt", "one"),
        ("deep", "two.txt", "two"),
        ("deep", "again.txt", "one"),
    ] {
        let l = a.ask("folder", json!({ "thing": id, "at": at })).await;
        let e = l["list"]
            .as_array()
            .unwrap()
            .iter()
            .find(|e| e["name"] == name)
            .unwrap();
        let k = a.core.files.known(e["root"].as_str().unwrap()).unwrap().unwrap();
        assert!(!k.stays && k.path.starts_with(a.core.files.dir()), "{name}");
        assert_eq!(std::fs::read_to_string(k.path).unwrap(), words);
    }
    // Stopped right after the move: asked again, it is found where it went.
    let again = d.path().join("Later");
    write(&again, "three.txt", b"three");
    let to = a.core.files.move_in(&again, "Later").unwrap();
    assert_eq!(a.core.files.move_in(&again, "Later").unwrap(), to);
}

// ---- hidden ----

#[tokio::test(flavor = "multi_thread")]
async fn hiding_never_drops_an_older_version_that_is_not_here() {
    let a = app("Phone").await;
    let d = tempfile::tempdir().unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": write(d.path(), "a.txt", b"old") }] }))
        .await;
    let t = a.until("file", &id, |t| t["f"]["files"].is_array()).await;
    let old = t["f"]["files"][0]["root"].as_str().unwrap().to_string();
    let new = a.core.files.keep_bytes(b"new", "a.txt").unwrap();
    a.run(json!({ "t": "set", "thing": id, "field": "files", "value": [{ "role": "main", "name": "a.txt", "root": new.root, "size": 3 }] })).await.unwrap();
    // The older one lies on another device only.
    a.core.log.add_device("desk", "Desk PC").unwrap();
    a.core.files.forget(&old).unwrap();
    assert_eq!(
        a.run(json!({ "t": "hide", "ids": [id] })).await,
        Err("not_found".into())
    );
    let t = a.thing(&id).await;
    let v = t["f"]
        .as_object()
        .unwrap()
        .iter()
        .find(|(k, _)| k.starts_with("ver/"))
        .unwrap();
    assert_eq!(v.1["files"][0]["root"], json!(old));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_stop_while_two_chats_become_one_leaves_hidden_things_readable() {
    use yfme_core::seal::Seal;
    let a = app("Phone").await;
    let id = a.drop(json!({ "text": "the safe is behind the picture" })).await;
    a.run(json!({ "t": "hide", "ids": [id] })).await.unwrap();
    let new = [9u8; 32];
    // The new key was laid ready, and yfme stopped before anything was sealed with it.
    a.core.seal.ready(&new).unwrap();
    let s = Seal::start(&a.core.dir, &a.core.log).unwrap();
    assert_eq!(s.key().unwrap(), a.core.seal.key().unwrap());
    // It stopped after that, and before the key got its name.
    a.core.seal.ready(&new).unwrap();
    let old = a.core.seal.key().unwrap();
    let mut set = vec![(
        "set:key_id".to_string(),
        "v".to_string(),
        json!(yfme_core::node::key_id(&new)),
    )];
    for (i, v) in a.core.log.sealed().unwrap() {
        set.extend(yfme_core::hidden::again(&a.core.files, &i, &v, &old, &new).unwrap());
    }
    a.core.log.set_all(&set).unwrap();
    let s = Seal::start(&a.core.dir, &a.core.log).unwrap();
    let t = yfme_core::hidden::look(&a.core.files, &s, &id).unwrap().unwrap();
    assert_eq!(t.text("text"), "the safe is behind the picture");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_clock_that_was_ahead_locks_nobody_out_for_years() {
    let a = app("Phone").await;
    a.run(json!({ "t": "lock.pin", "pin": "1234" })).await.unwrap();
    a.run(json!({ "t": "lock.close" })).await.unwrap();
    a.core.log.skew.store(900 * DAY as i64, Ordering::Relaxed);
    for _ in 0..5 {
        a.run(json!({ "t": "lock.open", "pin": "0000" }))
            .await
            .unwrap_err();
    }
    a.core.log.skew.store(0, Ordering::Relaxed);
    let wait = a.core.state()["lock"]["wait"].as_u64().unwrap();
    assert!((1..=30_000).contains(&wait), "{wait}");
}

#[tokio::test(flavor = "multi_thread")]
async fn what_was_opened_of_a_hidden_thing_goes_when_the_lock_closes() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let words = "the treasure lies under the third oak";
    write(d.path(), "Map/oak.txt", words.as_bytes());
    let folder = a
        .drop(json!({ "files": [{ "path": d.path().join("Map"), "folder": true }] }))
        .await;
    a.until("folder", &folder, |t| t["f"]["files"].is_array()).await;
    // It lies under its own name for a program that opens it.
    a.ask("file", json!({ "thing": folder, "path": "oak.txt" })).await;
    a.run(json!({ "t": "lock.pin", "pin": "1234" })).await.unwrap();
    a.run(json!({ "t": "hide", "ids": [folder] })).await.unwrap();
    assert_eq!(
        find_in_files(&a.core.dir, &[words, "oak.txt"]),
        Vec::<String>::new()
    );
    let p = a.ask("file", json!({ "thing": folder, "path": "oak.txt" })).await;
    assert_eq!(
        std::fs::read(p["path"].as_str().unwrap()).unwrap(),
        words.as_bytes()
    );
    a.run(json!({ "t": "lock.close" })).await.unwrap();
    assert_eq!(find_in_files(&a.core.dir, &[words]), Vec::<String>::new());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_change_from_a_device_that_did_not_know_is_hidden_too() {
    use yfme_core::log::Op;
    let a = app("Desk PC").await;
    let id = a.drop(json!({ "text": "plain words" })).await;
    a.run(json!({ "t": "hide", "ids": [id] })).await.unwrap();
    // Written elsewhere a little later, by a phone that was offline.
    let file = a.core.files.keep_bytes(b"a new picture", "holiday.jpg").unwrap();
    let op = |seq: u64, field: &str, value: Value| Op {
        dev: "phone".into(),
        seq,
        hlc: (a.core.log.now() + 1000) << 16 | seq,
        item: id.clone(),
        field: field.into(),
        value,
    };
    a.core
        .log
        .apply(&[
            op(1, "note", json!("written on the beach")),
            op(
                2,
                "files",
                json!([{ "role": "main", "name": "holiday.jpg", "root": file.root, "size": file.size }]),
            ),
        ])
        .unwrap();
    assert_eq!(
        yfme_core::hidden::tuck_all(&a.core.files, &a.core.seal).unwrap(),
        std::slice::from_ref(&id)
    );
    keep::sweep(&a.core.files).unwrap();
    assert_eq!(
        find_in_files(&a.core.dir, &["written on the beach", "a new picture", "holiday"]),
        Vec::<String>::new()
    );
    let t = yfme_core::hidden::look(&a.core.files, &a.core.seal, &id)
        .unwrap()
        .unwrap();
    assert_eq!(
        (t.text("text"), t.text("note")),
        ("plain words", "written on the beach")
    );
    let b = a.core.read(&t.files()[0]).unwrap();
    assert_eq!(b, b"a new picture");
}

// ---- backup ----

async fn backed_up(a: &App, disk: &Path, password: Option<&str>) {
    let n = a.events("backed_up").len();
    a.run(json!({ "t": "backup.run", "folder": disk, "password": password }))
        .await
        .unwrap();
    a.wait("the backup", || a.events("backed_up").len() > n).await;
    assert_eq!(a.events("backed_up").last().unwrap()["problem"], Value::Null);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_backup_keeps_what_this_device_has_no_more() {
    let (a, disk) = (app("Desk PC").await, tempfile::tempdir().unwrap());
    let d = tempfile::tempdir().unwrap();
    let id = a
        .drop(json!({ "files": [{ "path": write(d.path(), "a.txt", b"the only copy") }] }))
        .await;
    let t = a.until("file", &id, |t| t["f"]["files"].is_array()).await;
    let root = t["f"]["files"][0]["root"].as_str().unwrap().to_string();
    backed_up(&a, disk.path(), Some("correct horse")).await;
    // Freed, or damaged by the disk. Either way the backup is what is left of it.
    a.core.files.forget(&root).unwrap();
    backed_up(&a, disk.path(), None).await;
    // And a new device with its own small chat takes the same disk.
    let c = app("New PC").await;
    let other = c.drop(json!({ "text": "something new" })).await;
    backed_up(&c, disk.path(), Some("correct horse")).await;

    let b = app("Newer PC").await;
    b.run(json!({ "t": "backup.restore", "folder": disk.path(), "password": "correct horse" }))
        .await
        .unwrap();
    assert_eq!(b.core.files.piece(&root, 0).unwrap(), b"the only copy");
    assert_eq!(b.thing(&other).await["f"]["text"], "something new");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_restore_that_was_stopped_goes_on() {
    let (a, disk) = (app("Desk PC").await, tempfile::tempdir().unwrap());
    let id = a.drop(json!({ "text": "hidden words" })).await;
    a.run(json!({ "t": "hide", "ids": [id] })).await.unwrap();
    backed_up(&a, disk.path(), Some("correct horse")).await;
    let b = app("New PC").await;
    let again = json!({ "t": "backup.restore", "folder": disk.path(), "password": "correct horse" });
    b.run(again.clone()).await.unwrap();
    // Stopped anywhere, or simply done twice: what came the first time is no other chat.
    b.run(again).await.unwrap();
    let t = yfme_core::hidden::look(&b.core.files, &b.core.seal, &id)
        .unwrap()
        .unwrap();
    assert_eq!(t.text("text"), "hidden words");
}

// ---- coming in ----

#[tokio::test(flavor = "multi_thread")]
async fn a_folder_from_a_friend_is_not_swept_and_the_link_is_for_one() {
    let (a, c, e) = (app("Desk PC").await, app("Friend").await, app("Somebody").await);
    let d = tempfile::tempdir().unwrap();
    write(d.path(), "Trip/one.txt", b"one");
    write(d.path(), "Trip/deep/two.txt", b"two");
    let id = a
        .drop(json!({ "files": [{ "path": d.path().join("Trip"), "folder": true }] }))
        .await;
    a.until("folder", &id, |t| t["f"]["files"].is_array()).await;
    // Only the setting is needed here: with YFME_OFFLINE nothing leaves this machine.
    a.core.settings.set(&a.core.log, "away", json!(true)).unwrap();
    let g = a
        .run(json!({ "t": "gift.start", "thing": id, "far": true }))
        .await
        .unwrap();
    let link = g["url"].as_str().unwrap();
    // Whoever opens it first is the friend. A second one with the same link gets nothing, also while it is on its way.
    let data = link.split("#g=").nth(1).unwrap();
    let v: Value = serde_json::from_slice(&yfme_core::node::unb64(data).unwrap()).unwrap();
    let secret = v["k"].as_str().unwrap();
    let to = a.core.node.at();
    let one = e.core.node.dial_gift(to).await.unwrap();
    let mine = c.run(json!({ "t": "gift.take", "link": link })).await.unwrap();
    let theirs = e
        .core
        .node
        .ask(
            &one,
            &yfme_core::node::Msg::Gift {
                secret: secret.into(),
            },
        )
        .await;
    assert!(theirs.is_err(), "it works once");
    let id = mine.as_str().unwrap();
    c.core
        .log
        .lock_for_tests()
        .execute("DELETE FROM fresh", [])
        .unwrap();
    keep::sweep(&c.core.files).unwrap();
    let t = c.thing(id).await;
    assert_eq!(t["here"], 1.0);
    let inside = c.ask("folder", json!({ "thing": id, "at": "deep" })).await;
    let root = inside["list"][0]["root"].as_str().unwrap().to_string();
    assert_eq!(c.core.files.piece(&root, 0).unwrap(), b"two");
}

#[tokio::test(flavor = "multi_thread")]
async fn an_export_cannot_say_more_than_an_export() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let long = "word ".repeat(80_000);
    write(
        d.path(),
        "things.json",
        json!({ "yfme": 1, "things": [
            { "id": ONE, "kind": "text", "at": 5, "f": {
                "text": "hello", "sealed": "x", "hidden": 1, "removed": 5, "until": 7, "job/words": { "dev": "x" },
                "files": [{ "role": "main", "name": "x", "root": "0".repeat(64), "size": 9 }], "on/x": { "all": true }, "tag/ok": true } },
            { "id": "00000000000000000000000000000002", "kind": "text", "at": 6, "f": { "text": long } },
        ] })
        .to_string()
        .as_bytes(),
    );
    let r = a.run(json!({ "t": "bring", "path": d.path() })).await.unwrap();
    assert_eq!((r["came"].as_u64(), r["left_out"].as_u64()), (Some(2), Some(0)));
    let t = a.thing(ONE).await;
    assert_eq!(
        (&t["f"]["text"], &t["f"]["tag/ok"]),
        (&json!("hello"), &json!(true))
    );
    for k in [
        "sealed",
        "hidden",
        "removed",
        "until",
        "files",
        "on/x",
        "job/words",
    ] {
        assert!(t["f"][k].is_null(), "{k}");
    }
    // Words too long for a field are a file, as when they are dropped.
    let t = a.thing("00000000000000000000000000000002").await;
    assert_eq!(t["f"]["files"][0]["size"], json!(long.trim_end().len()));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_zip_with_two_names_that_become_one_loses_neither() {
    use std::io::Write as _;
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let p = d.path().join("photos.zip");
    let mut z = zip::ZipWriter::new(std::fs::File::create(&p).unwrap());
    for (n, b) in [("a:b.txt", "one"), ("a?b.txt", "two"), ("../../out.txt", "three")] {
        z.start_file(n, zip::write::SimpleFileOptions::default()).unwrap();
        z.write_all(b.as_bytes()).unwrap();
    }
    z.finish().unwrap();
    let r = a.run(json!({ "t": "bring", "path": p })).await.unwrap();
    assert_eq!(r["came"], 2);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_plugin_that_comes_again_asks_again() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let make = |code: &str| {
        write(d.path(), "plugin.json", json!({ "id": "shout", "name": "Shout", "version": "1", "permissions": ["net:example.org", "secret:key"], "main": "main.lua" }).to_string().as_bytes());
        write(d.path(), "main.lua", code.as_bytes());
    };
    make("return { buttons = {} }");
    a.run(json!({ "t": "plugin.add", "path": d.path() }))
        .await
        .unwrap();
    a.run(json!({ "t": "plugin.allow", "id": "shout", "permissions": ["net:example.org", "secret:key"] }))
        .await
        .unwrap();
    let asks = |l: Value| l["plugins"][0]["asks"].as_array().unwrap().len();
    assert_eq!(asks(a.ask("plugins", json!({})).await), 0);
    // The same again changes nothing. Other code under the same name was never allowed anything.
    a.run(json!({ "t": "plugin.add", "path": d.path() }))
        .await
        .unwrap();
    assert_eq!(asks(a.ask("plugins", json!({})).await), 0);
    make("return { buttons = { { id = \"x\", label = \"X\", run = function(t) end } } }");
    a.run(json!({ "t": "plugin.add", "path": d.path() }))
        .await
        .unwrap();
    assert_eq!(asks(a.ask("plugins", json!({})).await), 2);
}

// ---- the web ----

/// A small website: gives `body` for `/`, a redirect to `to` for `/away`, and counts who asked.
async fn site(body: String, to: String) -> (String, Arc<std::sync::atomic::AtomicUsize>) {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = format!("http://{}", l.local_addr().unwrap());
    let n: Arc<std::sync::atomic::AtomicUsize> = Arc::default();
    let asked = n.clone();
    tokio::spawn(async move {
        while let Ok((mut s, _)) = l.accept().await {
            asked.fetch_add(1, Ordering::SeqCst);
            let mut b = [0; 4096];
            let k = s.read(&mut b).await.unwrap_or(0);
            let out = if String::from_utf8_lossy(&b[..k]).starts_with("GET /away") {
                format!(
                    "HTTP/1.1 302 Found\r\nlocation: {to}\r\ncontent-length: 0\r\nconnection: close\r\n\r\n"
                )
            } else {
                format!("HTTP/1.1 200 OK\r\ncontent-type: text/html\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{body}", body.len())
            };
            let _ = s.write_all(out.as_bytes()).await;
        }
    });
    (at, n)
}

#[tokio::test(flavor = "multi_thread")]
async fn a_page_cannot_make_yfme_read_the_router() {
    std::env::set_var("NO_PROXY", "*");
    let a = app("Desk PC").await;
    let (router, asked) = site("<html>admin</html>".into(), String::new()).await;
    let words = "<p>Many good words about bread, water, salt and time, and how to bake it well. ".repeat(12);
    let (page, _) = site(
        format!("<html><head><title>Bread</title><meta property=\"og:image\" content=\"{router}/reboot.png\"></head><body><article>{words}<img src=\"{router}/reboot.png\" width=600 height=400></article></body></html>"),
        format!("{router}/reboot"),
    )
    .await;
    let id = a.drop(json!({ "text": page })).await;
    a.run(json!({ "t": "page.save", "thing": id, "url": page }))
        .await
        .unwrap();
    let id = a.drop(json!({ "text": format!("{page}/away") })).await;
    a.run(json!({ "t": "page.save", "thing": id, "url": format!("{page}/away") }))
        .await
        .unwrap_err();
    assert_eq!(asked.load(Ordering::SeqCst), 0);
}

#[test]
fn addresses_that_are_nobodys_business() {
    use yfme_core::web::at_home;
    for a in [
        "127.0.0.1",
        "10.0.0.1",
        "192.168.1.1",
        "172.20.0.1",
        "169.254.169.254",
        "0.0.0.0",
        "100.64.1.1",
        "::1",
        "::",
        "fe80::1",
        "fd00::1",
        "::ffff:192.168.1.1",
        "224.0.0.1",
        "64:ff9b::c0a8:101",
    ] {
        assert!(at_home(a.parse().unwrap()), "{a}");
    }
    for a in [
        "1.1.1.1",
        "93.184.216.34",
        "2606:4700::1111",
        "172.32.0.1",
        "100.128.0.1",
    ] {
        assert!(!at_home(a.parse().unwrap()), "{a}");
    }
}

// ---- who may ask ----

#[tokio::test(flavor = "multi_thread")]
async fn a_phone_that_begins_anew_is_a_new_device() {
    use yfme_core::engine::{Config, Engine};
    // The phone's safe keeps its key when yfme is deleted, or when the device was removed from the chat.
    let key = "7".repeat(64);
    let (x, y) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let start = |d: &TempDir| {
        Engine::start(Config {
            key: Some(key.clone()),
            kind: "iphone".into(),
            ..config(d.path(), "Phone")
        })
    };
    let a = start(&x).await.unwrap();
    let b = start(&y).await.unwrap();
    assert_ne!(a.log.me, b.log.me);
    let was = a.log.me.clone();
    a.stop().await;
    drop(a);
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(
        start(&x).await.unwrap().log.me,
        was,
        "and the same one the next time"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn guessing_the_digits_becomes_slow() {
    let (a, b) = (app("Desk PC").await, app("Stranger").await);
    let t = std::time::Instant::now();
    for _ in 0..2 {
        a.run(json!({ "t": "pair.show" })).await.unwrap();
        b.hears(&a);
        let id = a.core.log.me.clone();
        let code = a.core.state()["offer"]["code"].as_str().unwrap().to_string();
        let wrong = if code == "000000" { "111111" } else { "000000" };
        for _ in 0..3 {
            assert_eq!(
                b.run(json!({ "t": "pair.code", "device": id, "code": wrong }))
                    .await,
                Err("wrong_code".into())
            );
        }
    }
    // Six tries took no time before: a new code for every three would have been guessed in an evening.
    assert!(t.elapsed() > Duration::from_secs(3), "{:?}", t.elapsed());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_removed_device_hears_and_says_nothing_more() {
    let (a, b) = (app("Desk PC").await, app("Lost phone").await);
    pair(&a, &b).await;
    let (ia, ib) = (a.core.log.me.clone(), b.core.log.me.clone());
    a.wait("linked", || {
        a.core.node.conn(&ib).is_some() && b.core.node.conn(&ia).is_some()
    })
    .await;
    // A thief's yfme does not forget the chat when it is told to, and keeps its line open.
    let line = b.core.node.conn(&ia).unwrap();
    a.core
        .log
        .set(&format!("device:{ib}"), "gone", json!(true))
        .unwrap();
    assert!(a.core.node.conn(&ib).is_none());
    assert!(a.core.node.linked().iter().all(|x| x.0 != ib));
    assert!(b
        .core
        .node
        .ask(&line, &yfme_core::node::Msg::Who { roots: vec![] })
        .await
        .is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_file_that_changed_here_and_that_nobody_else_has_is_taken_as_it_is() {
    let a = app("Phone").await;
    let file = write(a.dir.path(), "in/Voice 1.wav", &[1; 5000]);
    let id = a
        .drop(json!({ "kind": "voice", "files": [{ "path": file, "take": true }] }))
        .await;
    a.until("its file is in it", &id, |t| {
        t["f"]["files"][0]["root"].is_string()
    })
    .await;
    let root = |id: &str| a.core.log.thing(id).unwrap().unwrap().files()[0].root.clone();
    let was = root(&id);
    let at = a.core.files.known(&was).unwrap().unwrap().path;
    // The recorder writes the end of it only now.
    std::fs::write(&at, [2; 5200]).unwrap();
    assert!(a.core.files.piece(&was, 0).is_err());
    let got = a.ask("copy", json!({ "thing": id })).await;
    assert_eq!(
        std::fs::read(got["files"][0].as_str().unwrap()).unwrap(),
        [2; 5200]
    );
    assert_ne!(root(&id), was);
    assert_eq!(a.core.files.piece(&root(&id), 0).unwrap(), [2; 5200]);
    assert!(
        a.core.files.known(&was).unwrap().is_none(),
        "nothing is left of what it was"
    );

    // An earlier yfme did not write down where it was. It is found by its name when yfme starts.
    let was = root(&id);
    std::fs::write(&at, [3; 5300]).unwrap();
    assert!(a.core.files.piece(&was, 0).is_err());
    a.core
        .log
        .set_local(&format!("changed/{was}"), &Value::Null)
        .unwrap();
    assert_eq!(a.core.mend_files(None).unwrap(), 1);
    assert_eq!(a.core.files.piece(&root(&id), 0).unwrap(), [3; 5300]);

    // Another device has it right: then it comes from there.
    let was = root(&id);
    a.core
        .log
        .set(&id, "on/other", json!({ "all": true, "bytes": 5300 }))
        .unwrap();
    std::fs::write(&at, [4; 5300]).unwrap();
    assert!(a.core.files.piece(&was, 0).is_err());
    assert_eq!(a.core.mend_files(None).unwrap(), 0);
    assert_eq!(root(&id), was);
}
