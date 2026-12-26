//! Devices that talk: pairing, syncing, joining chats, moving files, going away and coming back.
mod common;
use common::*;
use serde_json::json;
use std::time::Duration;
use yfme_core::files::{How, PIECE};
use yfme_core::node::{Event, Msg, Way, TALK};
use yfme_core::{hidden, near, CoreError};

#[tokio::test(flavor = "multi_thread")]
async fn pair_by_qr_and_by_digits() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    a.log.set(&id(1), "kind", json!("note")).unwrap();
    // A wrong secret three times, and the offer is used up.
    let o = a.node.show_offer();
    for _ in 0..3 {
        assert!(matches!(
            b.node.join_qr(a.node.at(), [7; 32]).await,
            Err(CoreError::WrongCode)
        ));
    }
    assert!(
        b.node.join_qr(a.node.at(), o.secret).await.is_err(),
        "three tries are all"
    );
    let o = a.node.show_offer();
    let link = a.node.offer_link(&o);
    assert!(link.starts_with("https://qa-p1.github.io/yfme/#p="));
    let (at, secret, name) = b.node.read_link(&link).unwrap();
    assert_eq!(name, "a");
    b.node.join_qr(at.clone(), secret).await.unwrap();
    assert!(b.node.join_qr(at, secret).await.is_err(), "it works once");
    let o = a.node.show_offer();
    let wrong = if o.code == "000000" { "000001" } else { "000000" };
    assert!(matches!(
        c.node.join_code(a.node.at(), wrong).await,
        Err(CoreError::WrongCode)
    ));
    c.node.join_code(a.node.at(), &o.code).await.unwrap();
    everyone(&[&a, &b, &c]);
    same(&[&a, &b, &c]).await;
    assert_eq!(a.seal.key().unwrap(), b.seal.key().unwrap(), "one chat, one key");
    assert_eq!(a.seal.key().unwrap(), c.seal.key().unwrap());
    for (t, e) in [("hello", "not_ours"), ("https://x.org/#p=abc", "not_ours")] {
        assert_eq!(b.node.read_link(t).unwrap_err().code(), e);
    }
    a.log
        .skew
        .store(-20 * 60_000, std::sync::atomic::Ordering::Relaxed);
    let old = a.node.offer_link(&a.node.show_offer());
    assert_eq!(b.node.read_link(&old).unwrap_err().code(), "old_code");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_drop_on_one_is_on_the_others_in_a_second() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    pair(&a, &b).await;
    pair(&a, &c).await;
    everyone(&[&a, &b, &c]);
    same(&[&a, &b, &c]).await;
    for (n, d) in [&a, &b, &c].into_iter().enumerate() {
        let i = id(n as u8 + 10);
        d.log
            .set_all(&[
                (i.clone(), "kind".into(), json!("text")),
                (i.clone(), "text".into(), json!("hi")),
            ])
            .unwrap();
        d.node.nudge();
        for o in [&a, &b, &c] {
            until(Duration::from_secs(1), || {
                o.log.get(&i, "text").unwrap() == Some(json!("hi"))
            })
            .await;
        }
    }
    until(Duration::from_secs(5), || a.node.way(&b.node.id()) == Way::Nearby).await;
    // b and c found each other through a.
    until(Duration::from_secs(10), || b.node.conn(&c.node.id()).is_some()).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn two_chats_become_one() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    a.log.set(&id(1), "kind", json!("note")).unwrap();
    for (n, w) in [(2, "plum cake"), (3, "secret place")] {
        b.log
            .set_all(&[
                (id(n), "kind".into(), json!("note")),
                (id(n), "text".into(), json!(w)),
            ])
            .unwrap();
    }
    pair(&b, &c).await;
    everyone(&[&b, &c]);
    same(&[&b, &c]).await;
    hidden::hide(&b.files, &b.seal, &[id(3)]).unwrap();
    b.node.nudge();
    same(&[&b, &c]).await;

    // The person says no: nothing changes.
    let o = a.node.show_offer();
    b.asked(false);
    assert!(b.node.join_qr(a.node.at(), o.secret).await.is_err());
    assert!(!b.log.trusts(&a.node.id()).unwrap() && !a.log.trusts(&b.node.id()).unwrap());

    let o = a.node.show_offer();
    b.asked(true);
    b.node.join_qr(a.node.at(), o.secret).await.unwrap();
    everyone(&[&a, &b, &c]);
    same(&[&a, &b, &c]).await;
    until(Duration::from_secs(5), || {
        c.seal.key().unwrap() == a.seal.key().unwrap()
    })
    .await;
    for d in [&a, &b, &c] {
        assert_eq!(d.log.get(&id(2), "text").unwrap(), Some(json!("plum cake")));
        assert!(d.log.get(&id(1), "kind").unwrap().is_some());
        let t = hidden::look(&d.files, &d.seal, &id(3)).unwrap().unwrap();
        assert_eq!(
            t.text("text"),
            "secret place",
            "hidden things open with the one key"
        );
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_removed_device_is_out_for_good() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    pair(&a, &b).await;
    pair(&a, &c).await;
    everyone(&[&a, &b, &c]);
    same(&[&a, &b, &c]).await;
    let mut told = c.events();
    a.log.remove_device(&c.node.id()).unwrap();
    a.node.nudge();
    tokio::time::timeout(Duration::from_secs(10), async {
        while told.recv().await.unwrap() != Event::Gone {}
    })
    .await
    .expect("c hears that it is out");
    until(Duration::from_secs(5), || b.log.is_gone(&c.node.id()).unwrap()).await;
    a.log.set(&id(1), "text", json!("not for c")).unwrap();
    a.node.nudge();
    // With its old key it gets nothing, and it cannot pair again with it.
    for d in [&a, &b] {
        let conn = c.node.ep().connect(d.node.at(), TALK).await.unwrap();
        let no = c
            .node
            .ask(
                &conn,
                &Msg::Sync {
                    have: Default::default(),
                },
            )
            .await;
        assert!(matches!(no, Err(CoreError::Gone)));
    }
    let o = a.node.show_offer();
    assert!(matches!(
        c.node.join_qr(a.node.at(), o.secret).await,
        Err(CoreError::Gone)
    ));
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert!(c.log.get(&id(1), "text").unwrap().is_none());
}

#[tokio::test(flavor = "multi_thread")]
async fn files_come_by_themselves_and_go_on_after_a_stop() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    pair(&a, &b).await;
    pair(&a, &c).await;
    b.log
        .set(&format!("device:{}", b.node.id()), "keep", json!({"mode": "all"}))
        .unwrap();
    c.log
        .set(
            &format!("device:{}", c.node.id()),
            "keep",
            json!({"mode": "small", "up_to": 1000}),
        )
        .unwrap();
    let bytes: Vec<u8> = (0..PIECE * 5 + 123).map(|i| (i / 7 % 251) as u8).collect();
    let got = a.files.keep_bytes(&bytes, "film.mp4").unwrap();
    a.drop_file(&id(5), "video", "film.mp4", &got);
    everyone(&[&a, &b, &c]);
    b.mover
        .wait_whole(&got.root, Duration::from_secs(30))
        .await
        .unwrap();
    let k = b.files.known(&got.root).unwrap().unwrap();
    assert!(k.path.ends_with("film.mp4"));
    assert!(std::fs::read(&k.path).unwrap() == bytes);
    // Everyone sees how many devices have it.
    until(Duration::from_secs(5), || {
        a.log
            .get(&id(5), &format!("on/{}", b.node.id()))
            .unwrap()
            .is_some_and(|v| v["all"] == json!(true))
    })
    .await;

    // Stopped after the last piece and before the file got its name: it is finished, and nothing is sent again.
    let half: Vec<u8> = (0..PIECE + 50).map(|i| (i % 241) as u8).collect();
    let got2 = a.files.keep_bytes(&half, "half.bin").unwrap();
    let k2 = a.files.known(&got2.root).unwrap().unwrap();
    b.files
        .expect(&got2.root, got2.size, &k2.list, "half.bin")
        .unwrap();
    for (i, p) in half.chunks(PIECE).enumerate() {
        b.files.put_piece(&got2.root, i as u64, p).unwrap();
    }
    a.drop_file(&id(6), "file", "half.bin", &got2);
    everyone(&[&a, &b, &c]);
    b.mover
        .wait_whole(&got2.root, Duration::from_secs(15))
        .await
        .unwrap();

    // c has a limit, so it does not come. A tap brings it, from a and b at once.
    until(Duration::from_secs(5), || {
        c.log.get(&id(5), "files").unwrap().is_some()
    })
    .await;
    tokio::time::sleep(Duration::from_millis(400)).await;
    assert!(!c.files.whole(&got.root).unwrap());
    until(Duration::from_secs(10), || c.node.linked().len() == 2).await;
    yfme_core::keep::tap(&c.files, &id(5), None, false).unwrap();
    c.mover.poke();
    c.mover
        .wait_whole(&got.root, Duration::from_secs(30))
        .await
        .unwrap();

    // It lets go again: the others have it.
    let plan = yfme_core::keep::could_go(
        &c.files,
        &yfme_core::keep::keep_of(&c.log, &c.node.id()).unwrap(),
        None,
    )
    .unwrap();
    assert_eq!(plan.len(), 1);
    let freed = c.mover.free(plan).await.unwrap();
    assert_eq!((freed.files, freed.bytes, freed.kept), (1, bytes.len() as u64, 0));
    assert!(!c.files.whole(&got.root).unwrap() && !k.path.to_string_lossy().is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn pause_and_resume_many_times_sends_nothing_twice() {
    let (a, b) = (dev("a").await, dev("b").await);
    pair(&a, &b).await;
    b.log
        .set(&format!("device:{}", b.node.id()), "keep", json!({"mode": "all"}))
        .unwrap();
    let bytes: Vec<u8> = (0..PIECE * 12).map(|i| (i / 5 % 253) as u8).collect();
    let got = a.files.keep_bytes(&bytes, "big.bin").unwrap();
    a.drop_file(&id(5), "file", "big.bin", &got);
    everyone(&[&a, &b]);
    for _ in 0..30 {
        tokio::time::sleep(Duration::from_millis(15)).await;
        b.node.pause();
        tokio::time::sleep(Duration::from_millis(5)).await;
        b.node.resume().await;
    }
    if b.mover
        .wait_whole(&got.root, Duration::from_secs(15))
        .await
        .is_err()
    {
        panic!(
            "stuck: {:#?} {} links, {:?}",
            b.mover.transfers(),
            b.node.linked().len(),
            b.files.wanted(&got.root)
        );
    }
    assert!(b.files.verify(&got.root).unwrap());
    let sent = a.node.sent.load(std::sync::atomic::Ordering::Relaxed);
    // A piece on its way when the app went away comes again. Counted ones never do: at most two for each stop.
    assert!(sent <= 12 + 60, "{sent} pieces for a file of 12");
}

#[tokio::test(flavor = "multi_thread")]
async fn through_a_relay_that_reads_nothing() {
    let (url, seen, _server) = relay_here().await;
    let (a, b) = (dev_relay("a", &url).await, dev_relay("b", &url).await);
    pair(&a, &b).await;
    everyone(&[&a, &b]);
    let secret = "words that no relay may see ".repeat(4000);
    let got = a.files.keep_bytes(secret.as_bytes(), "open-secret.txt").unwrap();
    a.drop_file(&id(7), "file", "open-secret.txt", &got);
    b.mover
        .wait_whole(&got.root, Duration::from_secs(20))
        .await
        .unwrap();
    assert_eq!(a.node.way(&b.node.id()), Way::Relay);
    let seen = seen.lock().unwrap().clone();
    assert!(
        seen.len() > secret.len(),
        "it went through the relay: {}",
        seen.len()
    );
    for w in ["words that no relay", "open-secret", "device:", "keep"] {
        assert!(!seen.windows(w.len()).any(|x| x == w.as_bytes()), "{w}");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn broken_frames_do_no_harm() {
    use rand::{Rng, SeedableRng};
    let (a, b) = (dev("a").await, dev("b").await);
    pair(&a, &b).await;
    let mut rng = rand::rngs::StdRng::seed_from_u64(1);
    let good = serde_json::to_vec(&Msg::Piece {
        root: "0".repeat(64),
        i: 3,
        have: 0,
    })
    .unwrap();
    let mut conn = b.node.ep().connect(a.node.at(), TALK).await.unwrap();
    for n in 0..10_000 {
        if n % 2500 == 0 {
            conn = b.node.ep().connect(a.node.at(), TALK).await.unwrap();
        }
        let mut body: Vec<u8> = if rng.random_bool(0.5) {
            good.clone()
        } else {
            (0..rng.random_range(0..60)).map(|_| rng.random()).collect()
        };
        if !body.is_empty() {
            let i = rng.random_range(0..body.len());
            body[i] = rng.random();
        }
        let n: u32 = if rng.random_bool(0.8) {
            body.len() as u32
        } else {
            rng.random()
        };
        let Ok((mut s, _r)) = conn.open_bi().await else {
            continue;
        };
        let _ = s.write_all(&n.to_be_bytes()).await;
        let _ = s.write_all(&body).await;
        let _ = s.finish();
    }
    let conn = b.node.ep().connect(a.node.at(), TALK).await.unwrap();
    assert_eq!(
        b.node
            .ask(
                &conn,
                &Msg::Who {
                    roots: vec!["x".into(), "0".repeat(64)]
                }
            )
            .await
            .unwrap(),
        Msg::Has {
            roots: Default::default()
        }
    );
    assert!(matches!(
        b.node.ask(&conn, &Msg::Unknown).await,
        Err(CoreError::Missing)
    ));
}

#[tokio::test(flavor = "multi_thread")]
async fn nearby_devices_are_found() {
    let (a, b, c) = (dev("a").await, dev("b").await, dev("c").await);
    pair(&a, &b).await;
    c.node.show_offer();
    let hear = |d: &Dev| {
        let (port, w) = near::saying(&d.node);
        let get = |k: &str| w.iter().find(|x| x.0 == k).map(|x| x.1.clone());
        near::Heard {
            h: get("h").unwrap(),
            addrs: vec!["127.0.0.1".parse().unwrap()],
            port,
            id: get("id"),
            name: get("name"),
            kind: get("kind"),
        }
    };
    let (x, y) = (hear(&a), hear(&c));
    assert!(
        x.id.is_none() && x.name.is_none(),
        "without an open page it says nothing but its mark"
    );
    near::heard(&b.node, &[x, y]);
    let n = b.node.nearby.lock().unwrap().clone();
    assert_eq!((n.len(), n[0].name.as_str()), (1, "c"));
    assert_eq!(
        near::addr_of(&b.node, &c.node.id()).unwrap().id.to_string(),
        c.node.id()
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn folders_come_whole() {
    let (a, b) = (dev("a").await, dev("b").await);
    pair(&a, &b).await;
    b.log
        .set(&format!("device:{}", b.node.id()), "keep", json!({"mode": "all"}))
        .unwrap();
    everyone(&[&a, &b]);
    let src = tempfile::tempdir().unwrap();
    make_folder(src.path(), 120);
    let (tree, got) = yfme_core::folder::pack(&a.files, src.path(), "Work", None, |_, _| {}).unwrap();
    assert_eq!(tree.files.len(), 122);
    a.log
        .set_all(&[
            (id(9), "kind".into(), json!("folder")),
            (id(9), "at".into(), json!(a.log.now())),
            (id(9), "files".into(), json!([{"role": "main", "name": "Work", "root": got.root, "size": got.size, "tree": true, "count": 122, "all": tree.size()}])),
        ])
        .unwrap();
    a.node.nudge();
    // 122 files, each written to the disk for good. A slow Windows machine took over 30 seconds.
    until(Duration::from_secs(120), || {
        yfme_core::keep::here(&b.files, &id(9)).unwrap().1 == 1.0 && b.files.whole(&got.root).unwrap()
    })
    .await;
    let to = tempfile::tempdir().unwrap();
    let t = yfme_core::folder::read(&b.files, &got.root).unwrap();
    yfme_core::folder::unpack(&b.files, &t, to.path()).unwrap();
    assert_same_folder(src.path(), to.path());

    // Dropped again after one change: one new file goes over.
    std::fs::write(src.path().join("sub/5.txt"), "changed").unwrap();
    let before = b.files.used().unwrap();
    let (tree2, got2) =
        yfme_core::folder::pack(&a.files, src.path(), "Work", Some(&tree), |_, _| {}).unwrap();
    let new: Vec<_> = tree2
        .files
        .iter()
        .filter(|e| !tree.files.iter().any(|x| x.root == e.root))
        .collect();
    assert_eq!(new.len(), 1);
    a.log
        .set(
            &id(9),
            "files",
            json!([{"role": "main", "name": "Work", "root": got2.root, "size": got2.size, "tree": true}]),
        )
        .unwrap();
    a.node.nudge();
    b.mover
        .wait_whole(&new[0].root, Duration::from_secs(20))
        .await
        .unwrap();
    assert!(b.files.used().unwrap() - before < 20_000);
    let _ = How::Copy;
}

#[tokio::test(flavor = "multi_thread")]
async fn the_last_piece_is_noticed_also_when_it_comes_while_the_others_are_counted() {
    let b = dev("b").await;
    let bytes: Vec<u8> = (0..PIECE as u32 + 1000)
        .map(|i| (i * 31 + i / 977) as u8)
        .collect();
    let list: Vec<u8> = bytes
        .chunks(PIECE)
        .flat_map(|p| *blake3::hash(p).as_bytes())
        .collect();
    let (root, size) = (yfme_core::files::root_of(&list), bytes.len() as u64);
    let files = json!([{ "role": "main", "name": "film.bin", "root": root, "size": size }]);
    b.log
        .set_all(&[
            (id(1), "kind".into(), json!("file")),
            (id(1), "files".into(), files),
        ])
        .unwrap();
    b.files.expect(&root, size, &list, "film.bin").unwrap();
    b.files.put_piece(&root, 0, &bytes[..PIECE]).unwrap();
    // The mover tells this right after it counted. The rest of the file comes in this moment, once.
    let (f, m, r, once) = (
        b.files.clone(),
        b.mover.clone(),
        root.clone(),
        std::sync::Once::new(),
    );
    b.mover.on(std::sync::Arc::new(move |_| {
        once.call_once(|| {
            f.put_piece(&r, 1, &bytes[PIECE..]).unwrap();
            assert!(f.finish(&r).unwrap());
            m.dirty([id(1)]);
        });
    }));
    b.mover.dirty([id(1)]);
    b.mover.poke();
    let on = format!("on/{}", b.node.id());
    until(Duration::from_secs(10), || {
        b.log.get(&id(1), &on).unwrap().is_some_and(|v| v["all"] == true)
    })
    .await;
}
