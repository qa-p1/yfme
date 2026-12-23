#![allow(clippy::unwrap_used, clippy::expect_used)]
//! The program as a person uses it.
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::path::Path;
use std::process::{Command, Output, Stdio};
use std::time::{Duration, Instant};
use yfme_core::commands::Call;
use yfme_core::engine::{Config, Engine};

fn yfme(dir: &Path) -> Command {
    let mut c = Command::new(env!("CARGO_BIN_EXE_yfme"));
    c.env("YFME_DIR", dir).env("YFME_OFFLINE", "1");
    c
}

fn run(dir: &Path, args: &[&str], stdin: &[u8]) -> Output {
    let mut p = yfme(dir)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    p.stdin.take().unwrap().write_all(stdin).unwrap();
    p.wait_with_output().unwrap()
}

fn out(o: &Output) -> String {
    assert!(o.status.success(), "{}", String::from_utf8_lossy(&o.stderr));
    String::from_utf8_lossy(&o.stdout).trim().to_string()
}

#[test]
fn pipes_in_and_out() {
    let dir = tempfile::tempdir().unwrap();
    let d = dir.path();
    out(&run(d, &["send", "-"], b"hi there\n"));
    let hits: Value = serde_json::from_str(&out(&run(d, &["find", "hi", "--json"], b""))).unwrap();
    let first = &hits["words"][0]["thing"];
    assert_eq!(first["f"]["text"], "hi there", "{hits:#}");
    let id = first["id"].as_str().unwrap();
    assert_eq!(out(&run(d, &["get", id, "-"], b"")), "hi there");
    assert_eq!(out(&run(d, &["get", &id[..8], "-"], b"")), "hi there");

    let f = d.join("a list.csv");
    std::fs::write(&f, b"a,b\n1,2\n").unwrap();
    let sent = run(
        d,
        &["send", f.to_str().unwrap(), "--json", "--note", "for Mia"],
        b"",
    );
    let t: Value = serde_json::from_str(&out(&sent)).unwrap();
    assert_eq!(t["f"]["files"][0]["name"], "a list.csv");
    assert_eq!(t["f"]["note"], "for Mia");
    let back = d.join("back");
    std::fs::create_dir(&back).unwrap();
    out(&run(
        d,
        &["get", t["id"].as_str().unwrap(), back.to_str().unwrap()],
        b"",
    ));
    assert_eq!(std::fs::read(back.join("a list.csv")).unwrap(), b"a,b\n1,2\n");
    assert!(out(&run(d, &["list"], b"")).contains("a list.csv"));
}

#[test]
fn says_when_it_did_not_work() {
    let dir = tempfile::tempdir().unwrap();
    for args in [
        &["get", "0123456789abcdef0123456789abcdef"][..],
        &["get", "zzzz"],
        &["pair", "https://example.org/x"],
        &["open", "chat"],
        &["nonsense"],
    ] {
        let o = run(dir.path(), args, b"");
        assert!(!o.status.success(), "{args:?}");
        assert!(!o.stderr.is_empty(), "{args:?}");
    }
}

async fn call(e: &Engine, v: Value) -> Value {
    let c: Call = serde_json::from_value(v).unwrap();
    e.call(c).await.unwrap()
}

#[tokio::test(flavor = "multi_thread")]
async fn a_home_device_gets_everything_and_stops_on_ctrl_c() {
    let (home, mine) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let me = Engine::start(Config {
        dir: mine.path().to_string_lossy().into(),
        name: "Phone".into(),
        kind: "android".into(),
        locale: "en_GB".into(),
        ..Default::default()
    })
    .await
    .unwrap();
    let big: Vec<u8> = (0..9_000_000u32).map(|i| (i * 7 % 251) as u8).collect();
    std::fs::write(mine.path().join("film.bin"), &big).unwrap();
    call(
        &me,
        json!({ "q": "drop", "drop": { "files": [{ "path": mine.path().join("film.bin") }] } }),
    )
    .await;

    let mut p = yfme(home.path())
        .args(["home", "--name", "Attic"])
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut lines = BufReader::new(p.stdout.take().unwrap()).lines();
    let link = lines
        .by_ref()
        .map(|l| l.unwrap())
        .find(|l| l.starts_with("https://"))
        .unwrap();
    call(
        &me,
        json!({ "q": "run", "command": { "t": "pair.join", "link": link } }),
    )
    .await;
    let from = Instant::now();
    loop {
        let t = call(&me, json!({ "q": "things", "limit": 5 })).await;
        let s = me.state();
        if t["things"][0]["devices"] == 2 && s["devices"][0]["home"] == true {
            assert_eq!(s["devices"][0]["name"], "Attic");
            break;
        }
        assert!(from.elapsed() < Duration::from_secs(40), "{t:#}\n{s:#}");
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    me.stop().await;

    #[cfg(unix)]
    {
        assert!(Command::new("kill")
            .args(["-INT", &p.id().to_string()])
            .status()
            .unwrap()
            .success());
        let from = Instant::now();
        let code = loop {
            if let Some(c) = p.try_wait().unwrap() {
                break c;
            }
            assert!(from.elapsed() < Duration::from_secs(20), "it did not stop");
            std::thread::sleep(Duration::from_millis(50));
        };
        assert!(code.success());
        // And the next one can open the same folder at once.
        assert!(out(&run(home.path(), &["list"], b"")).contains("film.bin"));
    }
    #[cfg(windows)]
    {
        p.kill().unwrap();
        let _ = p.wait();
    }
}

/// Runs `yfme home` until it has shown its code, and what a second one says meanwhile. Then ends it.
#[cfg(unix)]
fn home_once(dir: &Path, args: &[&str]) -> String {
    let mut p = yfme(dir)
        .arg("home")
        .args(args)
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut lines = BufReader::new(p.stdout.take().unwrap()).lines();
    assert!(lines
        .by_ref()
        .map(|l| l.unwrap())
        .any(|l| l.starts_with("https://")));
    let second = run(dir, &["home"], b"");
    assert!(!second.status.success());
    let kill = Command::new("kill").args(["-INT", &p.id().to_string()]).status();
    assert!(kill.unwrap().success());
    assert!(p.wait().unwrap().success());
    String::from_utf8_lossy(&second.stderr).trim().to_string()
}

#[cfg(unix)]
#[test]
fn a_home_device_keeps_its_limit_and_its_relay_when_it_starts_again() {
    let dir = tempfile::tempdir().unwrap();
    let d = dir.path();
    let state = || -> (Value, Value) {
        let all: Value = serde_json::from_str(&out(&run(d, &["devices", "--json"], b""))).unwrap();
        let set: Value = serde_json::from_slice(&std::fs::read(d.join("settings.json")).unwrap()).unwrap();
        (all[0]["keep"]["limit"].clone(), set["relay"].clone())
    };
    let first = ["--limit", "5GB", "--relay", "https://relay.example.org"];
    assert!(home_once(d, &first).starts_with("yfme runs here already."));
    assert_eq!(
        state(),
        (json!(5_000_000_000u64), json!("https://relay.example.org"))
    );
    home_once(d, &[]);
    assert_eq!(
        state(),
        (json!(5_000_000_000u64), json!("https://relay.example.org"))
    );
    home_once(d, &["--limit", "none", "--relay", "public"]);
    assert_eq!(state(), (json!(0), json!("")));
    for (args, says) in [
        (["home", "--limit", "much"], "500GB"),
        (["home", "--relay", "relay"], "https://relay.example.org"),
    ] {
        let o = run(d, &args, b"");
        assert!(!o.status.success());
        assert!(String::from_utf8_lossy(&o.stderr).contains(says), "{args:?}");
    }
}

#[test]
fn several_files_never_end_up_in_one() {
    let dir = tempfile::tempdir().unwrap();
    let d = dir.path();
    let (a, b) = (d.join("a.txt"), d.join("b.txt"));
    std::fs::write(&a, b"first").unwrap();
    std::fs::write(&b, b"second").unwrap();
    let sent = run(
        d,
        &["send", a.to_str().unwrap(), b.to_str().unwrap(), "--json"],
        b"",
    );
    let t: Value = serde_json::from_str(&out(&sent)).unwrap();
    let to = d.join("new");
    out(&run(
        d,
        &["get", t["id"].as_str().unwrap(), to.to_str().unwrap()],
        b"",
    ));
    assert_eq!(std::fs::read(to.join("a.txt")).unwrap(), b"first");
    assert_eq!(std::fs::read(to.join("b.txt")).unwrap(), b"second");
}
