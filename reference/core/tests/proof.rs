use iroh::SecretKey;
use serde_json::json;
use std::sync::atomic::Ordering;
use tempfile::TempDir;
use yfme_core_proof::{files::PIECE, log::Log, node::Node, CoreError};

async fn device(name: &str) -> (Node, TempDir) {
    let d = tempfile::tempdir().unwrap();
    (
        Node::start(d.path(), name, SecretKey::generate())
            .await
            .unwrap(),
        d,
    )
}
async fn pair(a: &Node, b: &Node) {
    let o = a.show_offer();
    b.join_qr(a.at(), o.secret).await.unwrap();
}
async fn sync(a: &Node, b: &Node) {
    a.sync(&a.connect(b.at()).await.unwrap()).await.unwrap();
}
fn blob(n: usize) -> Vec<u8> {
    let mut x = 7u64;
    (0..n)
        .map(|_| {
            x = x.wrapping_mul(6364136223846793005).wrapping_add(1);
            (x >> 33) as u8
        })
        .collect()
}

#[tokio::test]
async fn a_qr_adds_a_device_once() {
    let ((pc, _a), (phone, _b), (other, _c)) = (
        device("PC").await,
        device("Phone").await,
        device("Other").await,
    );
    let o = pc.show_offer();
    assert!(matches!(
        other.join_qr(pc.at(), [0; 32]).await,
        Err(CoreError::WrongCode)
    ));
    phone.join_qr(pc.at(), o.secret).await.unwrap();
    assert!(pc.log.trusts(&phone.id()).unwrap() && phone.log.trusts(&pc.id()).unwrap());
    assert!(
        other.join_qr(pc.at(), o.secret).await.is_err(),
        "a used code must not work again"
    );
    assert!(!pc.log.trusts(&other.id()).unwrap());
}

#[tokio::test]
async fn six_digits_work_and_three_wrong_ones_end_the_code() {
    let ((pc, _a), (phone, _b)) = (device("PC").await, device("Phone").await);
    let o = pc.show_offer();
    let wrong = if o.code == "000000" {
        "000001"
    } else {
        "000000"
    };
    assert!(matches!(
        phone.join_code(pc.at(), wrong).await,
        Err(CoreError::WrongCode)
    ));
    phone.join_code(pc.at(), &o.code).await.unwrap();
    assert!(pc.log.trusts(&phone.id()).unwrap());

    let (late, _c) = device("Late").await;
    let o = pc.show_offer();
    let wrong = if o.code == "000000" {
        "000001"
    } else {
        "000000"
    };
    for _ in 0..3 {
        assert!(late.join_code(pc.at(), wrong).await.is_err());
    }
    assert!(
        late.join_code(pc.at(), &o.code).await.is_err(),
        "the right code is too late now"
    );
}

#[tokio::test]
async fn a_home_device_carries_things_between_devices_that_never_meet() {
    let ((home, _a), (phone, _b), (ipad, _c)) = (
        device("Home").await,
        device("Phone").await,
        device("iPad").await,
    );
    pair(&home, &phone).await;
    pair(&home, &ipad).await;
    for i in 0..4500 {
        phone
            .log
            .set(&format!("note{i}"), "text", json!(format!("Buy basil {i}")))
            .unwrap();
    }
    sync(&phone, &home).await;
    phone.stop().await; // asleep from here on
    sync(&ipad, &home).await;
    assert_eq!(
        ipad.log.get("note4499", "text").unwrap(),
        Some(json!("Buy basil 4499"))
    );
    assert!(
        ipad.log.trusts(&phone.id()).unwrap(),
        "devices learn about each other"
    );
    assert_eq!(ipad.log.picture().unwrap(), home.log.picture().unwrap());
}

#[test]
fn any_order_gives_the_same_chat() {
    let dirs: Vec<TempDir> = (0..3).map(|_| tempfile::tempdir().unwrap()).collect();
    let logs: Vec<Log> = dirs
        .iter()
        .enumerate()
        .map(|(i, d)| Log::open(&d.path().join("l.db"), &format!("d{i}")).unwrap())
        .collect();
    let mut x = 42u64;
    let mut rnd = |n: u64| {
        x = x
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        (x >> 33) % n
    };
    for _ in 0..600 {
        let (a, b) = (rnd(3) as usize, rnd(3) as usize);
        if rnd(3) > 0 {
            logs[a]
                .set(
                    &format!("i{}", rnd(6)),
                    ["text", "pinned", "removed"][rnd(3) as usize],
                    json!(rnd(100)),
                )
                .unwrap();
        } else if a != b {
            let ops = logs[a]
                .missing(&logs[b].have().unwrap(), 1 + rnd(40) as usize)
                .unwrap();
            logs[b].apply(&ops).unwrap();
            logs[b].apply(&ops).unwrap(); // twice does no harm
        }
    }
    for _ in 0..3 {
        for (a, b) in [(0, 1), (1, 2), (2, 0), (1, 0), (2, 1), (0, 2)] {
            logs[b]
                .apply(&logs[a].missing(&logs[b].have().unwrap(), 99999).unwrap())
                .unwrap();
        }
    }
    assert_eq!(logs[0].picture().unwrap(), logs[1].picture().unwrap());
    assert_eq!(logs[1].picture().unwrap(), logs[2].picture().unwrap());
}

#[tokio::test]
async fn a_stopped_file_goes_on_where_it_was() {
    let ((pc, pd), (phone, fd)) = (device("PC").await, device("Phone").await);
    pair(&pc, &phone).await;
    let data = blob(PIECE * 9 + 123);
    let src = pd.path().join("film.mov");
    std::fs::write(&src, &data).unwrap();
    let got = pc.log.keep_file(&src).unwrap();
    let to = fd.path().join("film.mov");
    let c = phone.connect(pc.at()).await.unwrap();
    assert!(!phone
        .fetch(std::slice::from_ref(&c), &got.root, &to, Some(4))
        .await
        .unwrap());
    assert_eq!(phone.log.wanted(&got.root).unwrap().len(), 6);
    c.close(0u32.into(), b"wifi lost");
    let c = phone.connect(pc.at()).await.unwrap();
    assert!(phone.fetch(&[c], &got.root, &to, None).await.unwrap());
    assert_eq!(
        pc.sent.load(Ordering::Relaxed),
        10,
        "no piece is sent twice"
    );
    assert_eq!(
        blake3::hash(&std::fs::read(&to).unwrap()),
        blake3::hash(&data)
    );
}

#[tokio::test]
async fn two_devices_send_one_file_together_and_a_changed_one_is_refused() {
    let ((pc, pd), (home, hd), (phone, fd)) = (
        device("PC").await,
        device("Home").await,
        device("Phone").await,
    );
    pair(&pc, &home).await;
    pair(&pc, &phone).await;
    sync(&home, &pc).await;
    let data = blob(PIECE * 12);
    let (a, b) = (pd.path().join("f"), hd.path().join("f"));
    std::fs::write(&a, &data).unwrap();
    std::fs::write(&b, &data).unwrap();
    let got = pc.log.keep_file(&a).unwrap();
    home.log.keep_file(&b).unwrap();
    let mut bad = data.clone();
    bad[PIECE * 3 + 5] ^= 1; // edited on the PC after it was dropped
    std::fs::write(&a, &bad).unwrap();
    sync(&phone, &pc).await; // the phone and Home learn about each other from the PC
    sync(&home, &pc).await;
    let cs = [
        phone.connect(pc.at()).await.unwrap(),
        phone.connect(home.at()).await.unwrap(),
    ];
    let to = fd.path().join("f");
    assert!(phone.fetch(&cs, &got.root, &to, None).await.unwrap());
    assert_eq!(
        blake3::hash(&std::fs::read(&to).unwrap()),
        blake3::hash(&data)
    );
    assert!(pc.log.piece(&got.root, 3).is_err());
}

#[tokio::test]
async fn a_removed_device_is_out_at_once_and_everywhere() {
    let ((pc, _a), (home, _b), (lost, _c)) = (
        device("PC").await,
        device("Home").await,
        device("Lost").await,
    );
    pair(&pc, &home).await;
    pair(&pc, &lost).await;
    sync(&home, &pc).await;
    let open = lost.connect(pc.at()).await.unwrap();
    lost.sync(&open).await.unwrap();
    pc.log.remove_device(&lost.id()).unwrap();
    assert!(matches!(lost.sync(&open).await, Err(CoreError::Refused(_))));
    sync(&home, &pc).await;
    lost.log.add_device(&home.id(), "Home").unwrap();
    let c = lost.connect(home.at()).await.unwrap();
    assert!(
        matches!(lost.sync(&c).await, Err(CoreError::Refused(_))),
        "home heard about it from the PC"
    );
}

#[test]
fn search_finds_starts_of_words_accents_and_words_in_pictures() {
    let d = tempfile::tempdir().unwrap();
    let l = Log::open(&d.path().join("l.db"), "me").unwrap();
    l.set("reel", "title", json!("One-pot tomato pasta"))
        .unwrap();
    l.set("receipt", "read", json!("Tomatoes 2.40 TOTAL 129.00"))
        .unwrap();
    l.set("cafe", "text", json!("Crème brûlée")).unwrap();
    assert_eq!(l.find("tomat", 10).unwrap().len(), 2);
    assert_eq!(l.find("creme bru", 10).unwrap(), ["cafe"]);
    assert_eq!(l.find("\"*(", 10).unwrap().len(), 0);
    l.set("reel", "removed", json!(true)).unwrap();
    assert_eq!(l.find("tomat", 10).unwrap(), ["receipt"]);
}
