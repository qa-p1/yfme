//! What the core does with things after they arrived: rules, gifts, copies, imports, folders, plugins.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use yfme_core::clip::{Board, Copied};
use yfme_core::log::DAY;

fn draw(p: &Path, w: u32, h: u32) {
    let i = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb([(x * 7 % 256) as u8, (y * 5 % 256) as u8, ((x ^ y) % 256) as u8])
    });
    i.save(p).unwrap();
}

#[tokio::test(flavor = "multi_thread")]
async fn rules_run_once_on_the_right_device() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let out = tempfile::tempdir().unwrap();
    let folder = out.path().to_string_lossy().to_string();
    let coll = a
        .run(json!({ "t": "coll.put", "fields": { "name": "Recipes" } }))
        .await
        .unwrap();
    let put = |when: Value, then: Value| json!({ "t": "rule.put", "rule": { "when": when, "then": then, "on": true } });
    // Things from before a rule are left as they are.
    let old = b.drop(json!({ "text": "old basil soup" })).await;
    tokio::time::sleep(Duration::from_millis(50)).await;
    let r1 = a.run(put(json!({ "ext": "pdf", "device": b.core.log.me }), json!([{ "do": "folder", "device": a.core.log.me, "path": folder }, { "do": "tag", "tag": "papers" }]))).await.unwrap();
    a.run(put(
        json!({ "name": "basil" }),
        json!([{ "do": "collection", "id": coll }, { "do": "pin" }]),
    ))
    .await
    .unwrap();
    a.run(put(
        json!({ "collection": coll }),
        json!([{ "do": "tag", "tag": "wrong" }]),
    ))
    .await
    .unwrap();
    a.run(put(
        json!({ "kind": "photo", "larger": 1000 }),
        json!([{ "do": "smaller", "device": a.core.log.me, "most": 100 }, { "do": "remove", "ms": DAY }]),
    ))
    .await
    .unwrap();
    b.wait("the rules", || {
        yfme_core::rules::all(&b.core.log).unwrap().len() == 4
    })
    .await;
    let src = tempfile::tempdir().unwrap();
    let pdf = src.path().join("Invoice.pdf");
    std::fs::write(&pdf, "%PDF-1.5 not really").unwrap();
    std::fs::write(out.path().join("Invoice.pdf"), "taken name").unwrap();
    let id = b.drop(json!({ "files": [{ "path": pdf }] })).await;
    a.until("the rule", &id, |t| t["f"]["tag/papers"] == true).await;
    assert_eq!(
        std::fs::read(out.path().join("Invoice (2).pdf")).unwrap(),
        std::fs::read(&pdf).unwrap()
    );
    let soup = b.drop(json!({ "text": "basil soup" })).await;
    let t = b
        .until("the collection", &soup, |t| t["f"]["pinned"] == true)
        .await;
    assert_eq!(t["f"][format!("in/{}", coll.as_str().unwrap())], true);
    let pic = src.path().join("big.png");
    draw(&pic, 400, 300);
    let photo = b.drop(json!({ "files": [{ "path": pic }] })).await;
    b.until("goes by itself", &photo, |t| t["f"]["until"].is_u64())
        .await;
    a.wait("the smaller copy", || {
        let l = a.core.things(&Default::default(), None, 50).unwrap().things;
        l.iter().any(|t| {
            t.text("of") == photo
                && t.files()
                    .first()
                    .is_some_and(|f| f.name == "big.jpg" && f.w == Some(100))
        })
    })
    .await;
    tokio::time::sleep(Duration::from_millis(600)).await;
    // Once each, no rule set off another one, nothing for the thing from before.
    assert_eq!(std::fs::read_dir(out.path()).unwrap().count(), 2);
    for (x, id) in [(&a, &soup), (&b, &soup)] {
        assert!(x.thing(id).await["f"].get("tag/wrong").is_none());
    }
    assert!(b.thing(&old).await["f"].get("pinned").is_none());
    let l = a.core.things(&Default::default(), None, 50).unwrap().things;
    assert_eq!(l.iter().filter(|t| t.text("of") == photo).count(), 1);
    let rules = a.ask("rules", json!({})).await;
    let one = rules["rules"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == r1)
        .unwrap()
        .clone();
    assert_eq!((one["ran"].as_u64(), one["problem"].is_null()), (Some(1), true));
    // A folder that is gone says so.
    std::fs::remove_dir_all(out.path()).unwrap();
    let pdf2 = src.path().join("Second.pdf");
    std::fs::write(&pdf2, "%PDF-1.5 two").unwrap();
    b.drop(json!({ "files": [{ "path": pdf2 }] })).await;
    a.wait("the problem", || {
        yfme_core::rules::all(&a.core.log)
            .unwrap()
            .iter()
            .any(|(_, m)| m.get("problem").is_some_and(|p| p["code"] == "not_found"))
    })
    .await;
    let tried = a
        .ask(
            "rules_try",
            json!({ "rule": { "when": { "name": "basil" }, "then": [] } }),
        )
        .await;
    assert_eq!(tried["things"].as_array().unwrap().len(), 2);
}

#[tokio::test(flavor = "multi_thread")]
async fn reminders_and_what_is_for_later() {
    let a = app("Desk PC").await;
    let now = a.core.log.now();
    let once = a.drop(json!({ "kind": "event", "text": "Dentist", "remind": { "at": now + 3_600_000, "text": "Dentist" } })).await;
    let todo = a.drop(json!({ "kind": "event", "text": "Call the landlord", "remind": { "text": "Call the landlord" } })).await;
    a.drop(json!({ "kind": "event", "text": "Buy basil", "remind": { "text": "Buy basil", "place": { "lat": 1.0, "lon": 2.0, "metres": 100, "name": "the market" } } })).await;
    a.drop(json!({ "kind": "event", "text": "Tax", "remind": { "text": "Tax", "on": a.core.log.me } }))
        .await;
    let list = a
        .drop(json!({ "kind": "list", "title": "Cabin", "text": "Firewood\nTickets", "more": { "todo": true } }))
        .await;
    let secret = a
        .drop(json!({ "kind": "note", "text": "surprise wombat", "more": { "opens": now + DAY } }))
        .await;
    let p = a.ask("plan", json!({})).await;
    assert_eq!(
        (
            p["rings"].as_array().unwrap().len(),
            p["places"].as_array().unwrap().len(),
            p["on"].as_array().unwrap().len()
        ),
        (1, 1, 1)
    );
    assert_eq!(
        (p["rings"][0]["title"].as_str(), p["rings"][0]["ring"].as_u64()),
        (Some("Dentist"), Some(now + 3_600_000))
    );
    let r = a.ask("reminders", json!({})).await;
    assert_eq!(
        (
            r["coming"].as_array().unwrap().len(),
            r["todo"].as_array().unwrap().len()
        ),
        (3, 3),
        "{r:#}"
    );
    assert_eq!(r["later"], json!([{ "thing": secret, "opens": now + DAY }]));
    assert!(!r.to_string().contains("wombat"));
    assert_eq!(
        a.call(json!({ "q": "find", "text": "wombat" })).await.unwrap()["words"],
        json!([])
    );
    a.run(json!({ "t": "set", "thing": list, "field": yfme_core::remind::ticks("Firewood")[0].0, "value": true })).await.unwrap();
    a.run(json!({ "t": "remind.done", "thing": todo })).await.unwrap();
    let r = a.ask("reminders", json!({})).await;
    let done = r["todo"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|t| t["done"] == true)
        .count();
    assert_eq!(done, 2);
    a.run(json!({ "t": "remind.later", "thing": once, "at": now + 600_000 }))
        .await
        .unwrap();
    assert_eq!(a.ask("plan", json!({})).await["rings"][0]["at"], now + 600_000);
    a.run(json!({ "t": "remind.done", "thing": once })).await.unwrap();
    assert_eq!(a.ask("plan", json!({})).await["rings"], json!([]));
    // One old thing a day, and the same one all day.
    let old = a
        .drop(json!({ "text": "https://example.org/stove", "at": now - 200 * DAY, "more": { "save": null } }))
        .await;
    let o = a.ask("old", json!({})).await;
    assert_eq!(
        (o["thing"]["id"].as_str(), o["why"].as_str()),
        (Some(old.as_str()), Some("never"))
    );
    assert_eq!(a.ask("old", json!({})).await["thing"]["id"], old);
    a.run(json!({ "t": "set", "thing": old, "field": "quiet", "value": true }))
        .await
        .unwrap();
    assert!(a.ask("old", json!({})).await["thing"].is_null());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_gift_near_and_far() {
    let (a, c) = (app("Desk PC").await, app("Friend").await);
    let src = tempfile::tempdir().unwrap();
    for (n, b) in [("one.txt", "one"), ("deep/two.txt", "two")] {
        let p = src.path().join("Trip").join(n);
        std::fs::create_dir_all(p.parent().unwrap()).unwrap();
        std::fs::write(p, b).unwrap();
    }
    let folder = a
        .drop(json!({ "files": [{ "path": src.path().join("Trip"), "folder": true }] }))
        .await;
    a.until("folder", &folder, |t| {
        t["here"] == 1.0 && t["f"]["files"].is_array()
    })
    .await;
    std::fs::write(src.path().join("a & b.pdf"), vec![9u8; 100_000]).unwrap();
    let file = a
        .drop(json!({ "note": "secret note", "files": [{ "path": src.path().join("a & b.pdf") }] }))
        .await;
    a.until("file", &file, |t| t["here"] == 1.0 && t["f"]["files"].is_array())
        .await;

    let local = |u: &str| {
        let rest = u.split_once("://").unwrap().1;
        format!("http://127.0.0.1:{}", rest.split_once(':').unwrap().1)
    };
    let web = reqwest::Client::builder().no_proxy().build().unwrap();
    let g = a.run(json!({ "t": "gift.start", "thing": file })).await.unwrap();
    let url = local(g["url"].as_str().unwrap());
    let page = web.get(&url).send().await.unwrap().text().await.unwrap();
    assert!(page.contains("a &amp; b.pdf") && !page.contains("a & b") && !page.contains("secret note"));
    let r = web
        .get(format!("{url}0/x?get"))
        .header("range", "bytes=99990-")
        .send()
        .await
        .unwrap();
    assert_eq!((r.status().as_u16(), r.bytes().await.unwrap().len()), (206, 10));
    assert_eq!(
        web.get(format!("{url}0/x?get"))
            .send()
            .await
            .unwrap()
            .bytes()
            .await
            .unwrap()
            .len(),
        100_000
    );
    a.wait("it says how much went", || a.core.state()["gift"]["done"] == 2)
        .await;
    let base = url
        .rsplit_once("/")
        .unwrap()
        .0
        .rsplit_once('/')
        .unwrap()
        .0
        .to_string();
    for bad in ["/", "/0000/", "/0000/0/x"] {
        let r = web.get(format!("{base}{bad}")).send().await.unwrap();
        assert_eq!((r.status().as_u16(), r.bytes().await.unwrap().len()), (404, 0));
    }
    assert_eq!(
        web.get(format!("{url}7/x"))
            .send()
            .await
            .unwrap()
            .status()
            .as_u16(),
        404
    );
    // A folder as a zip.
    let g = a
        .run(json!({ "t": "gift.start", "thing": folder }))
        .await
        .unwrap();
    assert!(web.get(&url).send().await.is_err(), "the page before is gone");
    let z = web
        .get(format!("{}all.zip", local(g["url"].as_str().unwrap())))
        .send()
        .await
        .unwrap()
        .bytes()
        .await
        .unwrap();
    let mut z = zip::ZipArchive::new(std::io::Cursor::new(z.to_vec())).unwrap();
    let mut names: Vec<String> = (0..z.len())
        .map(|i| z.by_index(i).unwrap().name().unwrap().to_string())
        .collect();
    names.sort();
    assert_eq!(names, ["Trip/deep/two.txt", "Trip/one.txt"]);
    a.run(json!({ "t": "gift.stop" })).await.unwrap();
    assert!(
        a.core.state()["gift"].is_null() && web.get(local(g["url"].as_str().unwrap())).send().await.is_err()
    );

    // Far: only with "Away from home" on. Here both are on this machine, so no relay is asked.
    assert_eq!(
        a.run(json!({ "t": "gift.start", "thing": folder, "far": true }))
            .await
            .unwrap_err(),
        "not_supported"
    );
    a.core.settings.set(&a.core.log, "away", json!(true)).unwrap();
    let g = a
        .run(json!({ "t": "gift.start", "thing": folder, "far": true }))
        .await
        .unwrap();
    let link = g["url"].as_str().unwrap();
    let data = link.strip_prefix("https://qa-p1.github.io/yfme/#g=").unwrap();
    let mut v: Value = serde_json::from_slice(&yfme_core::node::unb64(data).unwrap()).unwrap();
    v["a"] = json!([format!(
        "127.0.0.1:{}",
        v["a"][0].as_str().unwrap().rsplit_once(':').unwrap().1
    )]);
    let link = format!(
        "https://qa-p1.github.io/yfme/#g={}",
        yfme_core::node::b64(v.to_string().as_bytes())
    );
    let got = c.run(json!({ "t": "gift.take", "link": link })).await.unwrap();
    let t = c
        .until("the gift", got.as_str().unwrap(), |t| t["here"] == 1.0)
        .await;
    assert_eq!(
        (
            t["kind"].as_str(),
            t["f"]["files"][0]["count"].as_u64(),
            t["f"]["friend"].as_str()
        ),
        (Some("folder"), Some(2), Some("Desk PC"))
    );
    // Once is once. And the friend is no device of the chat.
    assert_eq!(
        c.run(json!({ "t": "gift.take", "link": link }))
            .await
            .unwrap_err(),
        "old_code"
    );
    assert_eq!(
        (
            a.core.state()["devices"].as_array().unwrap().len(),
            a.core.state()["gift"]["done"].as_u64()
        ),
        (0, Some(1))
    );
}

struct Fake(Mutex<Option<Copied>>, Mutex<u32>);
impl Board for Fake {
    fn write(&self, c: &Copied) -> yfme_core::Result<()> {
        *self.0.lock().unwrap() = Some(c.clone());
        *self.1.lock().unwrap() += 1;
        Ok(())
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn copies_go_everywhere_and_never_round() {
    let all = [app("One").await, app("Two").await, app("Three").await];
    pair(&all[0], &all[1]).await;
    pair(&all[0], &all[2]).await;
    all[1].hears(&all[2]);
    all[2].hears(&all[1]);
    let boards: Vec<Arc<Fake>> = all
        .iter()
        .map(|x| {
            let f = Arc::new(Fake(Mutex::default(), Mutex::default()));
            *x.core.clips.board.lock().unwrap() = Some(f.clone());
            f
        })
        .collect();
    let shows = |i: usize| {
        boards[i]
            .0
            .lock()
            .unwrap()
            .as_ref()
            .map(|c| c.text.clone())
            .unwrap_or_default()
    };
    let copy = |i: usize, t: &str| {
        // The system tells yfme of each change, its own as well.
        *boards[i].0.lock().unwrap() = Some(Copied {
            text: t.into(),
            ..Default::default()
        });
        all[i]
            .core
            .copied(Copied {
                text: t.into(),
                app: "Editor".into(),
                ..Default::default()
            })
            .unwrap()
    };
    for n in 0..60 {
        let t = format!("copy {n}");
        copy(n % 3, &t);
        all[0].wait(&t, || (0..3).all(|i| shows(i) == t)).await;
        for (x, b) in all.iter().zip(&boards) {
            let now = b.0.lock().unwrap().clone().unwrap();
            assert_eq!(
                x.core.copied(now).unwrap(),
                None,
                "what yfme put there is not taken in again"
            );
        }
    }
    let q = json!({ "q": "things", "query": { "kinds": ["clip"], "clips": true }, "limit": 200 });
    assert_eq!(
        all[2].call(q.clone()).await.unwrap()["things"]
            .as_array()
            .unwrap()
            .len(),
        60
    );
    // The same words again and again on all three: one thing, and it stays quiet.
    for n in 0..300 {
        copy(n % 3, if n % 2 == 0 { "ping" } else { "pong" });
    }
    tokio::time::sleep(Duration::from_millis(1500)).await;
    let writes: u32 = boards.iter().map(|b| *b.1.lock().unwrap()).sum();
    tokio::time::sleep(Duration::from_millis(700)).await;
    assert_eq!(
        boards.iter().map(|b| *b.1.lock().unwrap()).sum::<u32>(),
        writes,
        "nothing goes round"
    );
    let l = all[0].call(q.clone()).await.unwrap();
    let same = l["things"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|t| t["f"]["text"] == "ping")
        .count();
    assert!((1..=3).contains(&same), "{same}");
    // A password is not kept, not sent, not in any file.
    let c = Copied {
        text: "hunter2 narwhal".into(),
        secret: true,
        ..Default::default()
    };
    assert_eq!(all[0].core.copied(c).unwrap(), None);
    all[0]
        .run(json!({ "t": "setting", "name": "clip_ignore", "value": ["KeePass"] }))
        .await
        .unwrap();
    assert_eq!(
        all[0]
            .core
            .copied(Copied {
                text: "narwhal 2".into(),
                app: "KeePassXC".into(),
                ..Default::default()
            })
            .unwrap(),
        None
    );
    for x in &all {
        assert!(find_in_files(x.dir.path(), &["narwhal"]).is_empty());
    }
    // Several in order.
    let ids: Vec<String> = ["a1", "b2", "c3"].iter().map(|t| copy(0, t).unwrap()).collect();
    all[0]
        .run(json!({ "t": "clip.order", "ids": ids }))
        .await
        .unwrap();
    let mut got = vec![shows(0)];
    while all[0].core.clip_next().unwrap() > 0 {
        got.push(shows(0));
    }
    assert_eq!(got, ["a1", "b2", "c3"]);
    // A picture stays the same, pixel by pixel.
    let p = all[0].dir.path().join("pic.png");
    draw(&p, 90, 40);
    let before = image::open(&p).unwrap().to_rgba8();
    all[0]
        .core
        .copied(Copied {
            picture: Some(p.to_string_lossy().into()),
            ..Default::default()
        })
        .unwrap()
        .unwrap();
    all[1]
        .wait("the picture", || {
            boards[1]
                .0
                .lock()
                .unwrap()
                .as_ref()
                .is_some_and(|c| c.picture.is_some())
        })
        .await;
    let path = boards[1].0.lock().unwrap().clone().unwrap().picture.unwrap();
    assert!(image::open(path).unwrap().to_rgba8() == before);
}

#[tokio::test(flavor = "multi_thread")]
async fn out_and_in_again() {
    let (a, b) = (app("Desk PC").await, app("New PC").await);
    let src = tempfile::tempdir().unwrap();
    std::fs::write(src.path().join("plan.txt"), "the plan").unwrap();
    let coll = a
        .run(json!({ "t": "coll.put", "fields": { "name": "Cabin" } }))
        .await
        .unwrap();
    let file = a.drop(json!({ "note": "keep", "collections": [coll], "files": [{ "path": src.path().join("plan.txt") }] })).await;
    a.until("file", &file, |t| t["here"] == 1.0 && t["f"]["files"].is_array())
        .await;
    let note = a
        .drop(json!({ "kind": "note", "title": "Stove", "text": "Dry wood" }))
        .await;
    let gone = a.drop(json!({ "text": "hidden quoll" })).await;
    a.run(json!({ "t": "hide", "ids": [gone] })).await.unwrap();
    let out = tempfile::tempdir().unwrap();
    let r = a.run(json!({ "t": "take_out", "to": out.path() })).await.unwrap();
    let top = Path::new(r["folder"].as_str().unwrap()).to_path_buf();
    assert_eq!(
        (r["things"].as_u64(), top.join("index.html").is_file()),
        (Some(2), true)
    );
    assert!(find_in_files(&top, &["quoll"]).is_empty());
    // Once as the file. The list of all things has its words too, when they were read by now.
    let plan = find_in_files(&top, &["the plan"]);
    assert_eq!(plan.iter().filter(|f| f.ends_with(".txt")).count(), 1);
    assert_eq!(find_in_files(&top, &["# Stove"]).len(), 1);
    let look = b.ask("bring_look", json!({ "path": top })).await;
    assert_eq!(
        (look["from"].as_str(), look["things"].as_u64()),
        (Some("yfme"), Some(2))
    );
    let r = b.run(json!({ "t": "bring", "path": top })).await.unwrap();
    assert_eq!((r["came"].as_u64(), r["there"].as_u64()), (Some(2), Some(0)));
    let (x, y) = (a.thing(&file).await, b.thing(&file).await);
    for k in ["kind", "at"] {
        assert_eq!(x[k], y[k]);
    }
    assert_eq!(
        (x["f"]["note"].clone(), x["f"]["files"][0]["root"].clone()),
        (y["f"]["note"].clone(), y["f"]["files"][0]["root"].clone())
    );
    assert_eq!(b.thing(&note).await["f"]["text"], "Dry wood");
    let c = b.ask("collections", json!({})).await;
    assert_eq!(
        (
            c["collections"][0]["name"].as_str(),
            c["collections"][0]["count"].as_u64()
        ),
        (Some("Cabin"), Some(1))
    );
    // Twice is once. Undone, all of it is removed, and it can come again.
    let again = b.run(json!({ "t": "bring", "path": top })).await.unwrap();
    assert_eq!(
        (again["came"].as_u64(), again["there"].as_u64()),
        (Some(0), Some(2))
    );
    assert_eq!(
        b.run(json!({ "t": "bring.undo", "batch": r["batch"] }))
            .await
            .unwrap(),
        2
    );
    assert_eq!(b.core.state()["counts"]["things"], 0);
    assert_eq!(
        b.run(json!({ "t": "bring", "path": top })).await.unwrap()["came"],
        2
    );
    assert_eq!(b.core.state()["counts"]["things"], 2);
    // A zip of a chat.
    let zipped = out.path().join("chat.zip");
    let chat = src.path().join("_chat.txt");
    std::fs::write(
        &chat,
        "[12/03/26, 21:45:10] Sam: Bread\n[13/03/26, 08:00:00] Sam: <attached: 1-PHOTO.jpg>",
    )
    .unwrap();
    draw(&src.path().join("p.jpg"), 30, 30);
    yfme_core::gift::zip_to(
        std::fs::File::create(&zipped).unwrap(),
        &[
            (chat, "_chat.txt".into(), 90, 0),
            (src.path().join("p.jpg"), "1-PHOTO.jpg".into(), 5000, 0),
        ],
    )
    .unwrap();
    let r = b.run(json!({ "t": "bring", "path": zipped })).await.unwrap();
    assert_eq!(
        (r["from"].as_str(), r["came"].as_u64(), r["left_out"].as_u64()),
        (Some("whatsapp"), Some(2), Some(0))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_folder_that_sends_itself() {
    let a = app("Desk PC").await;
    let dir = tempfile::tempdir().unwrap();
    let (plain, kept) = (dir.path().join("Downloads"), dir.path().join("Studio"));
    for d in [&plain, &kept] {
        std::fs::create_dir(d).unwrap();
    }
    std::fs::write(plain.join("old.txt"), "was there").unwrap();
    std::fs::write(kept.join("song.txt"), "first").unwrap();
    let e = a
        .call(json!({ "q": "ask", "name": "may_watch", "args": { "path": a.core.files.dir() } }))
        .await
        .unwrap_err();
    assert_eq!(e, "refused");
    a.run(json!({ "t": "setting", "name": "watched", "value": [{ "path": plain, "on": true }, { "path": kept, "on": true, "versions": true }] })).await.unwrap();
    let names = |a: &App| -> Vec<String> {
        a.core
            .things(&Default::default(), None, 500)
            .unwrap()
            .things
            .iter()
            .map(|t| t.name())
            .collect()
    };
    a.wait("what is in the kept folder", || names(&a) == ["song.txt"])
        .await;
    // Written slowly, once. Half files and hidden ones never.
    std::fs::write(plain.join("film.mkv.part"), "x").unwrap();
    std::fs::write(plain.join(".hidden"), "x").unwrap();
    let mut f = std::fs::File::create(plain.join("slow.txt")).unwrap();
    for _ in 0..12 {
        use std::io::Write;
        f.write_all(b"0123456789").unwrap();
        tokio::time::sleep(Duration::from_millis(250)).await;
    }
    drop(f);
    a.wait("the slow one", || names(&a).contains(&"slow.txt".to_string()))
        .await;
    let id = a
        .core
        .things(&Default::default(), None, 50)
        .unwrap()
        .things
        .iter()
        .find(|t| t.name() == "slow.txt")
        .unwrap()
        .id
        .clone();
    assert_eq!(a.thing(&id).await["f"]["files"][0]["size"], 120);
    // Another name: the same thing.
    std::fs::rename(plain.join("slow.txt"), plain.join("quick.txt")).unwrap();
    a.wait("the new name", || names(&a).contains(&"quick.txt".to_string()))
        .await;
    assert_eq!(names(&a).len(), 2);
    // Changed: what it was before is kept.
    std::fs::write(kept.join("song.txt"), "second verse").unwrap();
    let song = a
        .core
        .things(&Default::default(), None, 50)
        .unwrap()
        .things
        .iter()
        .find(|t| t.name() == "song.txt")
        .unwrap()
        .id
        .clone();
    a.until("the change", &song, |t| t["f"]["files"][0]["size"] == 12)
        .await;
    let v = a.ask("versions", json!({ "thing": song })).await;
    assert_eq!(v["versions"].as_array().unwrap().len(), 1);
    let w = a.ask("watched", json!({})).await;
    assert_eq!(
        (w["folders"][0]["sent"].as_u64(), w["folders"][1]["sent"].as_u64()),
        (Some(1), Some(1))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn plugins_do_only_what_they_may() {
    let a = app("Desk PC").await;
    let d = tempfile::tempdir().unwrap();
    let make = |permissions: Value, code: &str| {
        std::fs::write(d.path().join("plugin.json"), json!({ "id": "shout", "name": "Shout", "version": "1", "permissions": permissions, "main": "main.lua" }).to_string()).unwrap();
        std::fs::write(d.path().join("main.lua"), code).unwrap();
    };
    make(
        json!([]),
        r#"return { buttons = {
            { id = "up", label = "Shout it", kinds = { "text" }, run = function(t) return { text = t.text:upper(), say = "Done" } end },
            { id = "loop", label = "Loop", run = function(t) while true do end end },
            { id = "eat", label = "Eat", run = function(t) local x = {} for i = 1, 1e9 do x[i] = "aaaaaaaaaaaaaaaaaaaaaaaa" .. i end end },
            { id = "read", label = "Read", run = function(t) return { text = yfme.file(t.id) } end },
            { id = "out", label = "Out", run = function(t) return { text = tostring(io) .. tostring(os) .. tostring(require) .. tostring(load) } end },
        } }"#,
    );
    let i = a
        .run(json!({ "t": "plugin.add", "path": d.path() }))
        .await
        .unwrap();
    assert_eq!(i["id"], "shout");
    let l = a.ask("plugins", json!({})).await;
    assert_eq!(
        (
            l["plugins"][0]["buttons"].as_array().unwrap().len(),
            l["plugins"][0]["asks"].clone()
        ),
        (5, json!([]))
    );
    std::fs::write(d.path().join("a.txt"), "inside").unwrap();
    let id = a.drop(json!({ "text": "quiet words" })).await;
    let press = |b: &str, id: &str| json!({ "t": "plugin.run", "id": "shout", "button": b, "thing": id });
    let r = a.run(press("up", &id)).await.unwrap();
    assert_eq!(r["say"], "Done");
    assert_eq!(
        a.thing(r["thing"].as_str().unwrap()).await["f"]["text"],
        "QUIET WORDS"
    );
    for bad in ["loop", "eat", "read", "nothing"] {
        assert_eq!(
            a.run(press(bad, &id)).await.unwrap_err(),
            "not_supported",
            "{bad}"
        );
    }
    let r = a.run(press("out", &id)).await.unwrap();
    assert_eq!(
        a.thing(r["thing"].as_str().unwrap()).await["f"]["text"],
        "nilnilnilnil"
    );
    // A new version that wants more asks again, and does nothing before.
    make(
        json!(["files", "net:api.example.org"]),
        r#"return { buttons = { { id = "read", label = "Read", run = function(t) return { text = yfme.file(t.id) } end }, { id = "net", label = "Net", run = function(t) return { text = yfme.fetch({ url = "https://elsewhere.example.org/" }).body } end } } }"#,
    );
    a.run(json!({ "t": "plugin.add", "path": d.path() }))
        .await
        .unwrap();
    assert_eq!(
        a.ask("plugins", json!({})).await["plugins"][0]["asks"],
        json!(["files", "net:api.example.org"])
    );
    let f = a
        .drop(json!({ "files": [{ "path": d.path().join("a.txt") }] }))
        .await;
    a.until("file", &f, |t| t["here"] == 1.0 && t["f"]["files"].is_array())
        .await;
    assert_eq!(a.run(press("read", &f)).await.unwrap_err(), "refused");
    a.run(json!({ "t": "plugin.allow", "id": "shout", "permissions": ["files", "net:api.example.org", "run:rm"] })).await.unwrap();
    let r = a.run(press("read", &f)).await.unwrap();
    assert_eq!(a.thing(r["thing"].as_str().unwrap()).await["f"]["text"], "inside");
    assert_eq!(a.run(press("net", &f)).await.unwrap_err(), "not_supported");
    a.run(json!({ "t": "plugin.remove", "id": "shout" }))
        .await
        .unwrap();
    assert!(
        !a.dir.path().join("plugins/shout").exists() && a.core.state()["settings"]["plugins"] == json!({})
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_backup_brings_back_the_chat_on_a_new_device() {
    let (a, b) = (app("Desk PC").await, app("Phone").await);
    pair(&a, &b).await;
    let disk = tempfile::tempdir().unwrap();
    let id = a.drop(json!({ "text": "from before" })).await;
    let gone = a.drop(json!({ "text": "hidden echidna" })).await;
    a.run(json!({ "t": "hide", "ids": [gone] })).await.unwrap();
    assert_eq!(
        a.run(json!({ "t": "backup.run", "folder": disk.path(), "password": "no" }))
            .await
            .unwrap_err(),
        "refused"
    );
    let r = a
        .run(json!({ "t": "backup.run", "folder": disk.path(), "password": "blue disk" }))
        .await
        .unwrap();
    assert_eq!(r["words"].as_str().unwrap().split(' ').count(), 12);
    a.wait("the backup", || !a.events("backed_up").is_empty()).await;
    let s = a.ask("backup", json!({})).await;
    assert!(
        s["at"].is_u64() && s["problem"].is_null() && s["fresh"] == 0,
        "{s}"
    );
    // The same folder under another path, as an iPhone gives it: only one with this backup in it is taken.
    let moved = tempfile::tempdir().unwrap();
    let to = |p: &std::path::Path| json!({ "t": "backup.set", "folder": p });
    assert!(a.run(to(moved.path())).await.is_err());
    assert_eq!(a.ask("backup", json!({})).await["folder"], json!(disk.path()));
    let now = moved.path().join("disk");
    std::fs::rename(disk.path(), &now).unwrap();
    a.run(to(&now)).await.unwrap();
    let s = a.ask("backup", json!({})).await;
    assert_eq!((&s["folder"], &s["there"]), (&json!(now), &json!(true)));
    std::fs::rename(&now, disk.path()).unwrap();
    let n = app("New phone").await;
    let look = n
        .ask(
            "restore_look",
            json!({ "folder": disk.path(), "words": r["words"] }),
        )
        .await;
    assert_eq!(
        (look["things"].as_u64(), look["device"].as_str()),
        (Some(1), Some("Desk PC"))
    );
    n.run(json!({ "t": "backup.restore", "folder": disk.path(), "words": r["words"] }))
        .await
        .unwrap();
    assert_eq!(n.thing(&id).await["f"]["text"], "from before");
    let h = n
        .call(json!({ "q": "things", "query": { "hidden": true } }))
        .await
        .unwrap();
    assert_eq!(h["things"][0]["f"]["text"], "hidden echidna");
    let s = n.core.state();
    assert_ne!(s["me"]["id"], a.core.state()["me"]["id"]);
    assert_eq!(
        (
            s["me"]["name"].as_str(),
            s["settings"]["old_devices"].as_array().unwrap().len()
        ),
        (Some("New phone"), 2)
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_socket_for_the_command_line() {
    let a = app("Desk PC").await;
    let dir = a.dir.path().to_path_buf();
    a.wait("the socket", || dir.join("yfme.sock").exists() || cfg!(windows))
        .await;
    let mut l = yfme_core::local::Line::open(&dir).await.unwrap();
    let id = l
        .ask(&json!({ "q": "drop", "drop": { "text": "from the shell" } }))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(a.thing(id.as_str().unwrap()).await["f"]["text"], "from the shell");
    assert_eq!(
        l.ask(&json!({ "q": "ask", "name": "nothing" }))
            .await
            .unwrap()
            .unwrap_err(),
        "not_supported"
    );
    l.ask(&json!({ "open": "picker" })).await.unwrap().unwrap();
    assert_eq!(a.events("open_window")[0]["window"], "picker");
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            dir.join("yfme.sock").metadata().unwrap().permissions().mode() & 0o777,
            0o600
        );
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_post_with_several_pictures_keeps_them_all() {
    let a = app("Phone").await;
    let id = a.drop(json!({ "text": "https://example.org/p/1" })).await;
    let put = |n: &str, b: &[u8]| {
        let p = a.dir.path().join(n);
        std::fs::write(&p, b).unwrap();
        json!({ "path": p, "name": n })
    };
    let mut files = vec![put("1.jpg", b"one"), put("2.jpg", b"two"), put("3.jpg", b"three")];
    let mut thumb = put("small.jpg", b"small");
    thumb["role"] = json!("thumb");
    files.push(thumb);
    a.run(
        json!({ "t": "saved", "thing": id, "result": { "state": "done", "kind": "photo", "files": files } }),
    )
    .await
    .unwrap();
    // Saved again, as after "Try again": the new ones take the place of the old.
    let files = vec![put("1.jpg", b"one!"), put("2.jpg", b"two!")];
    let names = |t: &serde_json::Value| -> Vec<String> {
        t["f"]["files"]
            .as_array()
            .unwrap()
            .iter()
            .map(|f| f["name"].as_str().unwrap().into())
            .collect()
    };
    assert_eq!(
        names(&a.thing(&id).await),
        ["1.jpg", "2.jpg", "3.jpg", "small.jpg"]
    );
    a.run(json!({ "t": "saved", "thing": id, "result": { "state": "done", "files": files } }))
        .await
        .unwrap();
    assert_eq!(names(&a.thing(&id).await), ["small.jpg", "1.jpg", "2.jpg"]);
}
