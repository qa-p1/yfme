#![allow(clippy::unwrap_used, clippy::expect_used)]
//! L1: the log and the files, whole.
use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::io::Write;
use std::sync::atomic::Ordering::Relaxed;
use std::sync::Arc;
use tempfile::TempDir;
use yfme_core::files::{pieces, Files, How, PIECE};
use yfme_core::log::{new_id, Log, Op, DAY};
use yfme_core::query::{understand, Context};
use yfme_core::thing::Query;
use yfme_core::CoreError;

fn log(me: &str) -> (Arc<Log>, TempDir) {
    let d = tempfile::tempdir().unwrap();
    (Arc::new(Log::open(&d.path().join("yfme.db"), me).unwrap()), d)
}

fn drop_text(l: &Log, text: &str, at: u64) -> String {
    let id = new_id();
    l.set_all(&[
        (id.clone(), "kind".into(), json!("text")),
        (id.clone(), "at".into(), json!(at)),
        (id.clone(), "text".into(), json!(text)),
    ])
    .unwrap();
    id
}

fn all_ops(l: &Log) -> Vec<Op> {
    l.missing(&Default::default(), usize::MAX >> 1).unwrap()
}

#[test]
fn a_change_made_after_seeing_a_wrong_clock_still_wins() {
    let ((a, _x), (b, _y)) = (log("a"), log("b"));
    b.skew.store(3 * 365 * DAY as i64, Relaxed); // three years ahead
    let id = drop_text(&b, "from the future", b.now());
    a.apply(&all_ops(&b)).unwrap();
    a.set(&id, "text", json!("corrected")).unwrap();
    b.apply(&all_ops(&a)).unwrap();
    assert_eq!(b.get(&id, "text").unwrap().unwrap(), "corrected");
    assert_eq!(a.picture().unwrap(), b.picture().unwrap());
    // It is placed where it arrived, so what is dropped later comes after it.
    let later = drop_text(&a, "now", a.now() + 1);
    let page = a.things(&Query::default(), None, 10).unwrap();
    assert_eq!(page.things[0].id, later);
    assert!(page.things[1].at <= a.now());
}

#[test]
fn pages_give_every_thing_once_while_new_ones_arrive() {
    let (l, _d) = log("a");
    let mut want = BTreeSet::new();
    for i in 0..500 {
        want.insert(drop_text(&l, &format!("thing {i}"), 1_000_000 + (i / 3) * 10));
        // many at the same moment
    }
    for sort in ["", "old", "size", "name"] {
        let q = Query {
            sort: sort.into(),
            ..Default::default()
        };
        let (mut got, mut before) = (vec![], None);
        loop {
            let p = l.things(&q, before.as_deref(), 37).unwrap();
            got.extend(p.things.into_iter().map(|t| t.id));
            if sort.is_empty() {
                drop_text(&l, "new", l.now());
            }
            match p.before {
                Some(b) => before = Some(b),
                None => break,
            }
        }
        let set: BTreeSet<_> = got.iter().cloned().collect();
        assert_eq!(set.len(), got.len(), "none twice, sorted by {sort:?}");
        assert!(want.is_subset(&set), "none left out, sorted by {sort:?}");
    }
}

#[test]
fn rebuilding_gives_the_same_things() {
    let (l, _d) = log("a");
    let a = drop_text(&l, "Tomatoes, basil", 5000);
    let b = drop_text(&l, "gone", 6000);
    l.set(&a, "pinned", json!(true)).unwrap();
    l.set(&a, "in/abc", json!(true)).unwrap();
    l.set(&a, "tag/dinner", json!(true)).unwrap();
    l.remove(&[b]).unwrap();
    let look = |l: &Log| {
        let q = |q: Query| serde_json::to_string(&l.things(&q, None, 50).unwrap()).unwrap();
        (
            q(Query::default()),
            q(Query {
                removed: true,
                ..Default::default()
            }),
            q(Query {
                collection: Some("abc".into()),
                ..Default::default()
            }),
            serde_json::to_string(&l.find_words("tomato", &Query::default(), 9).unwrap()).unwrap(),
            serde_json::to_string(&l.counts().unwrap()).unwrap(),
            l.tags().unwrap(),
        )
    };
    let before = look(&l);
    assert!(before.3.contains("Tomato"));
    l.rebuild().unwrap();
    assert_eq!(look(&l), before);
}

#[test]
fn a_hundred_thousand_things_stay_fast() {
    let (l, _d) = log("a");
    let words = [
        "tomato", "rent", "cabin", "dentist", "holiday", "pasta", "receipt", "garden", "train", "music",
    ];
    let mut batch = vec![];
    for i in 0..100_000u64 {
        let id = new_id();
        let text = format!(
            "{} {} number {i}",
            words[i as usize % 10],
            words[(i as usize / 10) % 10]
        );
        batch.push((
            id.clone(),
            "kind".to_string(),
            json!(if i % 7 == 0 { "photo" } else { "text" }),
        ));
        batch.push((
            id.clone(),
            "at".to_string(),
            json!(1_700_000_000_000 + i * 60_000),
        ));
        batch.push((id, "text".to_string(), json!(text)));
        if batch.len() >= 15_000 {
            l.set_all(&batch).unwrap();
            batch.clear();
        }
    }
    l.set_all(&batch).unwrap();
    // The best of a few tries: other tests run at the same time on the same machine.
    let time = |f: &dyn Fn()| {
        (0..5)
            .map(|_| {
                let t = std::time::Instant::now();
                f();
                t.elapsed().as_millis()
            })
            .min()
            .unwrap()
    };
    let slow = if cfg!(debug_assertions) { 3 } else { 1 };
    let middle = l.things(&Query::default(), None, 60).unwrap().before;
    let first = time(&|| assert_eq!(l.things(&Query::default(), None, 60).unwrap().things.len(), 60));
    let next = time(&|| {
        assert_eq!(
            l.things(&Query::default(), middle.as_deref(), 60)
                .unwrap()
                .things
                .len(),
            60
        )
    });
    let photos = Query {
        kinds: ["photo".to_string()].into(),
        ..Default::default()
    };
    let kind = time(&|| assert_eq!(l.things(&photos, None, 60).unwrap().things.len(), 60));
    let find = time(&|| assert!(!l.find_words("tomato", &Query::default(), 60).unwrap().is_empty()));
    let two = time(&|| assert!(!l.find_words("ren cab", &Query::default(), 60).unwrap().is_empty()));
    // They run after every change, and nothing else gets at the chat meanwhile.
    let count = time(&|| assert_eq!(l.counts().unwrap().things, 100_000));
    println!("counts {count} ms");
    assert!(count < 40 * slow, "{count}");
    println!("page {first} ms, next {next} ms, kind {kind} ms, find {find} ms, two words {two} ms");
    assert!(
        first < 10 * slow && next < 10 * slow && kind < 10 * slow,
        "{first} {next} {kind}"
    );
    assert!(find < 100 * slow && two < 100 * slow, "{find} {two}");
}

#[test]
fn words_in_different_places_are_found_beside_very_many_with_one_of_them() {
    let (l, _d) = log("a");
    let mut batch = vec![];
    let mut thing = |i: u64, title: &str, text: &str| {
        let id = new_id();
        for (f, v) in [
            ("kind", json!("note")),
            ("at", json!(1_700_000_000_000 + i * 60_000)),
            ("title", json!(title)),
            ("text", json!(text)),
        ] {
            batch.push((id.clone(), f.to_string(), v));
        }
        id
    };
    // The oldest, and its words are in a long text, so for each word alone thousands stand before it.
    let long = format!("{} lodge {}", "so and so ".repeat(80), "and on ".repeat(80));
    let old = thing(0, "Zermatt", &long);
    for i in 1..25_000 {
        thing(i, "", &format!("lodge {i}"));
    }
    l.set_all(&batch).unwrap();
    for words in ["zermatt lodge", "lodge zermatt", "lod zer"] {
        let hits = l.find_words(words, &Query::default(), 60).unwrap();
        assert_eq!(hits.len(), 1, "{words}");
        assert_eq!(
            (hits[0].thing.id.as_str(), hits[0].matched.as_str()),
            (old.as_str(), "Zermatt")
        );
    }
    assert!(l
        .find_words("zermatt lodge cellar", &Query::default(), 60)
        .unwrap()
        .is_empty());
}

#[test]
fn what_was_sent_to_one_other_device_is_not_counted_here() {
    let (l, _d) = log("a");
    for to in [None, Some("a"), Some("b")] {
        let id = new_id();
        l.set(&id, "kind", json!("text")).unwrap();
        if let Some(to) = to {
            l.set(&id, "to", json!(to)).unwrap();
        }
    }
    assert_eq!(l.counts().unwrap().things, 3); // this device sent them
    let (b, c) = (log("b"), log("c"));
    for x in [&b.0, &c.0] {
        x.apply(&all_ops(&l)).unwrap();
    }
    assert_eq!(b.0.counts().unwrap().things, 2);
    assert_eq!(c.0.counts().unwrap().things, 1);
}

fn files() -> (Files, TempDir) {
    let (l, d) = log("a");
    (Files::new(l, d.path().join("files")).unwrap(), d)
}

#[test]
fn files_of_every_awkward_size() {
    let (f, d) = files();
    for n in [0usize, 1, PIECE - 1, PIECE, PIECE + 1] {
        let p = d.path().join(format!("{n}.bin"));
        std::fs::write(&p, vec![7u8; n]).unwrap();
        let got = f.keep(&p, "a.bin", How::Copy).unwrap();
        assert_eq!(got.size, n as u64);
        assert!(f.whole(&got.root).unwrap() && f.verify(&got.root).unwrap());
        // Another device gets it, piece by piece, in any order.
        let (g, _e) = files();
        let k = f.known(&got.root).unwrap().unwrap();
        g.expect(&got.root, got.size, &k.list, "a.bin").unwrap();
        for i in g.wanted(&got.root).unwrap().into_iter().rev() {
            assert!(!g.finish(&got.root).unwrap());
            g.put_piece(&got.root, i, &f.piece(&got.root, i).unwrap())
                .unwrap();
        }
        assert!(g.finish(&got.root).unwrap());
        let there = g.known(&got.root).unwrap().unwrap();
        assert_eq!(std::fs::read(&there.path).unwrap(), vec![7u8; n]);
        assert!(there.path.file_name().unwrap().to_str().unwrap().starts_with('a'));
    }
}

#[test]
fn a_file_that_grows_while_it_is_read_is_not_half_taken() {
    let (f, d) = files();
    let p = d.path().join("log.txt");
    std::fs::write(&p, vec![1u8; 1000]).unwrap();
    // Copied: what was copied is what counts.
    let got = f.keep(&p, "log.txt", How::Copy).unwrap();
    std::fs::OpenOptions::new()
        .append(true)
        .open(&p)
        .unwrap()
        .write_all(b"more")
        .unwrap();
    assert!(f.verify(&got.root).unwrap());
    // Left in place: a change is noticed when the piece is read, and it no longer counts as here.
    let stay = f.keep(&p, "log.txt", How::Stay).unwrap();
    assert_eq!(stay.size, 1004);
    std::fs::write(&p, vec![2u8; 1004]).unwrap();
    assert!(matches!(f.piece(&stay.root, 0), Err(CoreError::Changed)));
    assert!(!f.whole(&stay.root).unwrap());
    assert_eq!(f.problem(&stay.root).unwrap().as_deref(), Some("changed"));
    assert!(p.exists(), "yfme does not remove what lies in its own place");
}

#[test]
fn the_same_file_is_kept_once_and_names_do_not_clash() {
    let (f, d) = files();
    let p = d.path().join("x");
    std::fs::write(&p, b"one").unwrap();
    let a = f.keep(&p, "Rent contract.pdf", How::Copy).unwrap();
    let b = f.keep(&p, "Copy of rent.pdf", How::Copy).unwrap();
    assert_eq!(a, b);
    std::fs::write(&p, b"two").unwrap();
    let c = f.keep(&p, "Rent contract.pdf", How::Take).unwrap();
    assert!(!p.exists());
    let name = |r: &str| {
        f.known(r)
            .unwrap()
            .unwrap()
            .path
            .file_name()
            .unwrap()
            .to_string_lossy()
            .to_string()
    };
    assert_eq!(name(&a.root), "Rent contract.pdf");
    assert_eq!(name(&c.root), "Rent contract (2).pdf");
    assert_eq!(f.used().unwrap(), 6);
    assert_eq!(f.forget(&a.root).unwrap(), 3);
    assert!(!f.whole(&a.root).unwrap());
    f.move_to(&d.path().join("elsewhere"), |_, _| {}).unwrap();
    assert!(
        f.verify(&c.root).unwrap()
            && f.known(&c.root)
                .unwrap()
                .unwrap()
                .path
                .starts_with(d.path().join("elsewhere"))
    );
}

/// Easy to miss 1. The helper is this test program itself, started again and killed while it writes.
#[test]
fn killed_two_hundred_times_while_writing_nothing_half_counts() {
    if let Ok(dir) = std::env::var("YFME_CRASH_DIR") {
        let dir = std::path::PathBuf::from(dir);
        let l = Arc::new(Log::open(&dir.join("yfme.db"), "a").unwrap());
        let f = Files::new(l.clone(), dir.join("files")).unwrap();
        f.mend().unwrap();
        std::fs::write(dir.join("ready"), b"").unwrap();
        let from = Files::new(
            Arc::new(Log::open(&dir.join("from.db"), "b").unwrap()),
            dir.join("from"),
        )
        .unwrap();
        for n in 0u64.. {
            let bytes: Vec<u8> = (0..if n % 4 == 2 { PIECE + 1000 } else { 30_000 })
                .map(|i| ((i as u64 * (n + 3 + std::process::id() as u64)) >> 3) as u8)
                .collect();
            let got = from.keep_bytes(&bytes, "big.bin").unwrap();
            let k = from.known(&got.root).unwrap().unwrap();
            f.expect(&got.root, got.size, &k.list, "big.bin").unwrap();
            for i in f.wanted(&got.root).unwrap() {
                f.put_piece(&got.root, i, &from.piece(&got.root, i).unwrap())
                    .unwrap();
            }
            assert!(f.finish(&got.root).unwrap());
            f.keep_bytes(&bytes[..9999], "small.bin").unwrap();
            drop_text(&l, "after", 1);
            from.forget(&got.root).unwrap();
        }
    }
    let d = tempfile::tempdir().unwrap();
    let me = std::env::current_exe().unwrap();
    let (mut whole, mut half) = (0, 0);
    for round in 0..200u64 {
        let mut child = std::process::Command::new(&me)
            .args([
                "--exact",
                "killed_two_hundred_times_while_writing_nothing_half_counts",
                "--nocapture",
            ])
            .env("YFME_CRASH_DIR", d.path())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn()
            .unwrap();
        // Killed at another moment of its work each time.
        let ready = d.path().join("ready");
        while !ready.exists() {
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
        std::thread::sleep(std::time::Duration::from_micros((round * 7919) % 200_000));
        child.kill().unwrap();
        child.wait().unwrap();
        std::fs::remove_file(&ready).unwrap();
        if round % 20 == 19 {
            let l = Arc::new(Log::open(&d.path().join("yfme.db"), "a").unwrap());
            let f = Files::new(l.clone(), d.path().join("files")).unwrap();
            f.mend().unwrap();
            (whole, half) = (0, 0);
            for r in f.orphans().unwrap() {
                let k = f.known(&r).unwrap().unwrap();
                if k.whole {
                    whole += 1;
                    assert_eq!(std::fs::metadata(&k.path).unwrap().len(), k.size);
                    assert!(
                        f.verify(&r).unwrap(),
                        "a file that counts as here is whole and right"
                    );
                } else {
                    half += 1;
                    for i in (0..pieces(k.size)).filter(|i| f.has_piece(&r, *i).unwrap()) {
                        f.piece(&r, i).expect("a piece that counts is there and right");
                    }
                }
            }
            l.rebuild().unwrap();
        }
    }
    println!("{whole} whole, {half} to go on with");
    assert!(whole > 0, "the helper got something done");
}

#[test]
fn plain_sentences_become_filters() {
    let (l, _d) = log("a");
    // Thursday, 12 March 2026, 10:00 UTC.
    let now = 1_773_309_600_000;
    let ctx = Context {
        now,
        devices: vec![("desk pc".into(), "D1".into())],
        collections: vec![("recipes".into(), "C1".into())],
        ..Default::default()
    };
    let ask = |s: &str| understand(s, &Query::default(), &ctx);
    let (q, rest) = ask("pdf from last week");
    assert_eq!((q.ext.as_deref(), rest.as_str()), (Some("pdf"), ""));
    let day = |ms: Option<u64>| yfme_core::time::day_name((ms.unwrap() / DAY) as i64);
    assert_eq!(
        (day(q.since), day(q.until)),
        ("2026-03-02".into(), "2026-03-09".into())
    );
    let (q, rest) = ask("from Desk PC");
    assert_eq!((q.from.as_deref(), rest.as_str()), (Some("D1"), ""));
    let (q, rest) = ask("things I never opened");
    assert_eq!((q.opened, rest.as_str()), (Some(false), ""));
    let (q, rest) = ask("reels about cooking");
    assert_eq!((q.kinds.len(), rest.as_str()), (1, "cooking"));
    let (q, _) = ask("this month");
    assert_eq!(
        (day(q.since), day(q.until)),
        ("2026-03-01".into(), "2026-04-01".into())
    );
    let (q, rest) = ask("photos in recipes from february");
    assert_eq!(
        (q.collection.as_deref(), rest.as_str(), day(q.since)),
        (Some("C1"), "", "2026-02-01".into())
    );
    for plain in ["tomato", "code red", "that pasta video", "march of the penguins"] {
        let (q, rest) = ask(plain);
        assert_eq!((q, rest.as_str()), (Query::default(), plain));
    }
    // Nothing a person types is a search language.
    drop_text(&l, "a \"quoted\" (thing) * and - more", 1);
    for odd in [
        "\"",
        "*",
        "(((",
        "a AND",
        "NOT",
        "col:x",
        "-",
        "NEAR(a b)",
        "\"quoted",
        "^",
        "{x}",
        "'",
    ] {
        l.find(odd, &Query::default(), &ctx, 10).unwrap();
    }
    assert_eq!(
        l.find("quoted* thing)", &Query::default(), &ctx, 10)
            .unwrap()
            .words
            .len(),
        1
    );
}

#[test]
fn removed_long_ago_does_not_come_back_with_an_old_device() {
    let ((a, _x), (old, _y)) = (log("a"), log("old"));
    let gone = drop_text(&a, "secret plan", 1000);
    let stays = drop_text(&a, "stays", 2000);
    old.apply(&all_ops(&a)).unwrap();
    let edit = old.set(&gone, "note", json!("a note made offline")).unwrap();
    // A year passes for one of them.
    a.remove(std::slice::from_ref(&gone)).unwrap();
    a.skew.store(365 * DAY as i64, Relaxed);
    assert_eq!(a.blank(a.now()).unwrap(), std::slice::from_ref(&gone));
    assert!(!a.picture().unwrap().contains("secret"));
    old.apply(&a.missing(&old.have().unwrap(), 1000).unwrap())
        .unwrap();
    a.apply(&old.missing(&a.have().unwrap(), 1000).unwrap()).unwrap();
    old.skew.store(365 * DAY as i64, Relaxed);
    old.blank(old.now()).unwrap();
    a.blank(a.now()).unwrap();
    for l in [&a, &old] {
        let page = l.things(&Query::default(), None, 10).unwrap();
        assert_eq!(page.things.iter().map(|t| &t.id).collect::<Vec<_>>(), [&stays]);
        assert!(!l.picture().unwrap().contains("secret") && !l.picture().unwrap().contains("offline"));
    }
    assert_eq!(
        a.have().unwrap(),
        old.have().unwrap(),
        "the numbers stay, so syncing goes on"
    );
    assert_eq!(edit.dev, "old");
    // A device that joins now gets the same.
    let (fresh, _z) = log("fresh");
    fresh.apply(&all_ops(&a)).unwrap();
    assert_eq!(fresh.things(&Query::default(), None, 10).unwrap().things.len(), 1);
}

#[test]
fn the_later_of_bring_back_and_empty_wins() {
    let ((a, _x), (b, _y)) = (log("a"), log("b"));
    let id = drop_text(&a, "wanted", 1000);
    a.remove(std::slice::from_ref(&id)).unwrap();
    b.apply(&all_ops(&a)).unwrap();
    b.empty_removed().unwrap();
    a.skew.store(1000, Relaxed);
    a.bring_back(std::slice::from_ref(&id)).unwrap();
    b.apply(&a.missing(&b.have().unwrap(), 1000).unwrap()).unwrap();
    a.apply(&b.missing(&a.have().unwrap(), 1000).unwrap()).unwrap();
    for l in [&a, &b] {
        l.blank(l.now()).unwrap();
        assert_eq!(l.thing(&id).unwrap().unwrap().text("text"), "wanted", "{}", l.me);
        assert_eq!(l.things(&Query::default(), None, 9).unwrap().things.len(), 1);
    }
}

#[test]
fn blanking_makes_the_file_smaller_and_leaves_no_words() {
    let (l, d) = log("a");
    let ids: Vec<String> = (0..300)
        .map(|i| drop_text(&l, &format!("blueberry {i} {}", "x".repeat(5000)), i))
        .collect();
    l.settle().unwrap();
    let size = || std::fs::metadata(d.path().join("yfme.db")).unwrap().len();
    let before = size();
    l.remove(&ids).unwrap();
    l.empty_removed().unwrap();
    assert!(size() * 3 < before, "{} of {before}", size());
    for f in std::fs::read_dir(d.path()).unwrap() {
        let path = f.unwrap().path();
        let b = std::fs::read(&path).unwrap();
        let at = b.windows(9).position(|w| w == b"blueberry");
        assert!(
            at.is_none(),
            "{path:?} {:?}",
            String::from_utf8_lossy(&b[at.unwrap().saturating_sub(60)..][..150])
        );
    }
}

#[test]
fn versions_of_a_note_and_going_back() {
    let (l, _d) = log("a");
    let id = drop_text(&l, "", 1);
    let para = |t: &str, s: &str, o: &str| json!({ "t": t, "s": s, "o": o });
    l.set(&id, "p/1", para("p", "Bring the big pot.", "a")).unwrap();
    l.skew.store(3_600_000, Relaxed);
    l.set(&id, "p/2", para("p", "Sam has the keys.", "b")).unwrap();
    l.set(&id, "p/1", Value::Null).unwrap();
    let v = l.versions(&id).unwrap();
    assert_eq!(
        v.iter().map(|v| v.text.as_str()).collect::<Vec<_>>(),
        ["Bring the big pot."]
    );
    l.skew.store(7_200_000, Relaxed);
    l.restore(&id, &v[0].id).unwrap();
    let f = l.fields(&id).unwrap();
    assert_eq!(yfme_core::versions::note_text(&f), "Bring the big pot.");
    assert_eq!(l.versions(&id).unwrap()[0].text, "Sam has the keys.");
    let diff = yfme_core::versions::compare("a\nb\nc", "a\nc\nd");
    assert_eq!(diff.iter().map(|d| d.0).collect::<String>(), "=-=+");
}

#[test]
fn a_file_that_is_being_taken_in_is_never_swept() {
    let d = tempfile::tempdir().unwrap();
    let l = Arc::new(Log::open(&d.path().join("yfme.db"), "a").unwrap());
    let f = Files::new(l.clone(), d.path().join("files")).unwrap();
    // A folder is packed, and its thing is told of it only afterwards. Somebody sweeps in between.
    let top = d.path().join("Studio");
    std::fs::create_dir(&top).unwrap();
    std::fs::write(top.join("a.txt"), "one").unwrap();
    std::fs::write(top.join("b.txt"), "two").unwrap();
    let (tree, got) = yfme_core::folder::pack(&f, &top, "Studio", None, |_, _| {}).unwrap();
    yfme_core::keep::sweep(&f).unwrap();
    let t = drop_text(&l, "the folder", 1);
    let files =
        json!([{ "role": "main", "name": "Studio", "root": got.root, "size": got.size, "tree": true }]);
    l.set(&t, "files", files).unwrap();
    yfme_core::keep::sweep(&f).unwrap();
    assert_eq!(yfme_core::keep::sum(&f, &t).unwrap().files, 2);
    for e in &tree.files {
        assert_eq!(f.piece(&e.root, 0).unwrap().len(), 3);
    }
    // Once nothing speaks of them they go at once.
    l.set(&t, "files", json!(null)).unwrap();
    yfme_core::keep::sweep(&f).unwrap();
    assert!(tree.files.iter().all(|e| !f.whole(&e.root).unwrap()));
}

#[test]
fn a_recording_taken_right_before_a_stop_is_not_lost() {
    let d = tempfile::tempdir().unwrap();
    let from = d.path().join("Voice.wav");
    std::fs::write(&from, "what I said").unwrap();
    let first = {
        let l = Arc::new(Log::open(&d.path().join("yfme.db"), "a").unwrap());
        let f = Files::new(l, d.path().join("files")).unwrap();
        f.keep(&from, "Voice.wav", How::Take).unwrap()
    };
    assert!(!from.exists());
    // yfme was stopped before the thing heard of the file. It takes it in once more.
    let l = Arc::new(Log::open(&d.path().join("yfme.db"), "a").unwrap());
    let f = Files::new(l, d.path().join("files")).unwrap();
    f.mend().unwrap();
    assert_eq!(f.keep(&from, "Voice.wav", How::Take).unwrap(), first);
    assert_eq!(f.piece(&first.root, 0).unwrap(), b"what I said");
}

#[test]
fn two_files_of_one_name_at_the_same_moment_stay_two() {
    let d = tempfile::tempdir().unwrap();
    let l = Arc::new(Log::open(&d.path().join("yfme.db"), "a").unwrap());
    let f = Files::new(l, d.path().join("files")).unwrap();
    let all: Vec<String> = std::thread::scope(|s| {
        let jobs: Vec<_> = (0..40)
            .map(|n| {
                let f = &f;
                s.spawn(move || {
                    f.keep_bytes(format!("picture {n}").as_bytes(), "image.png")
                        .unwrap()
                        .root
                })
            })
            .collect();
        jobs.into_iter().map(|j| j.join().unwrap()).collect()
    });
    for (n, root) in all.iter().enumerate() {
        assert_eq!(f.piece(root, 0).unwrap(), format!("picture {n}").as_bytes());
    }
}
