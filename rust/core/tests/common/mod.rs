#![allow(dead_code, clippy::unwrap_used)]
//! Devices for tests, all in this process, talking over this machine's own network.
use iroh::SecretKey;
use serde_json::{json, Value};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::mpsc;
use yfme_core::files::{Files, Got};
use yfme_core::log::Log;
use yfme_core::moves::Mover;
use yfme_core::node::{Event, Node, Setup, Ways};
use yfme_core::seal::Seal;
use yfme_core::settings::Settings;

pub struct Dev {
    pub node: Node,
    pub mover: Mover,
    pub log: Arc<Log>,
    pub files: Arc<Files>,
    pub seal: Arc<Seal>,
    pub dir: tempfile::TempDir,
    answer: Arc<Mutex<Option<bool>>>,
    listeners: Arc<Mutex<Vec<mpsc::UnboundedSender<Event>>>>,
}

pub fn id(n: u8) -> String {
    format!("{n:032x}")
}

pub async fn dev(name: &str) -> Dev {
    make(name, Ways::default()).await
}

pub async fn make(name: &str, ways: Ways) -> Dev {
    let dir = tempfile::tempdir().unwrap();
    let key = SecretKey::from_bytes(&rand::random());
    let log = Arc::new(Log::open(&dir.path().join("log.db"), &key.public().to_string()).unwrap());
    let files = Arc::new(Files::new(log.clone(), dir.path().join("files")).unwrap());
    let seal = Arc::new(Seal::start(dir.path(), &log).unwrap());
    let settings = Arc::new(Settings::open(dir.path()));
    let node = Node::start(Setup {
        log: log.clone(),
        files: files.clone(),
        seal: seal.clone(),
        name: name.into(),
        kind: "linux".into(),
        key,
        ways,
    })
    .await
    .unwrap();
    let mover = Mover::start(node.clone(), settings);
    let answer: Arc<Mutex<Option<bool>>> = Arc::default();
    let listeners: Arc<Mutex<Vec<mpsc::UnboundedSender<Event>>>> = Arc::default();
    let (a, l, n, m) = (
        answer.clone(),
        listeners.clone(),
        Arc::downgrade(&node.0),
        mover.clone(),
    );
    node.on(Arc::new(move |e| {
        if let (Event::AskJoin { .. }, Some(n)) = (&e, n.upgrade()) {
            let yes = a.lock().unwrap().take().unwrap_or(false);
            Node(n).answer_join(yes);
        }
        if matches!(e, Event::Changed(_) | Event::Links) {
            m.poke();
        }
        l.lock().unwrap().retain(|x| x.send(e.clone()).is_ok());
    }));
    Dev {
        node,
        mover,
        log,
        files,
        seal,
        dir,
        answer,
        listeners,
    }
}

impl Dev {
    pub fn asked(&self, yes: bool) {
        *self.answer.lock().unwrap() = Some(yes);
    }
    pub fn events(&self) -> mpsc::UnboundedReceiver<Event> {
        let (tx, rx) = mpsc::unbounded_channel();
        self.listeners.lock().unwrap().push(tx);
        rx
    }
    pub fn drop_file(&self, id: &str, kind: &str, name: &str, got: &Got) {
        self.log
            .set_all(&[
                (id.into(), "kind".into(), json!(kind)),
                (id.into(), "at".into(), json!(self.log.now())),
                (
                    id.into(),
                    "files".into(),
                    json!([{"role": "main", "name": name, "root": got.root, "size": got.size}]),
                ),
                (
                    id.into(),
                    format!("on/{}", self.node.id()),
                    json!({"files": 1, "bytes": got.size, "all": true}),
                ),
            ])
            .unwrap();
        self.node.nudge();
    }
}

pub async fn pair(shows: &Dev, joins: &Dev) {
    let o = shows.node.show_offer();
    joins.asked(true);
    joins.node.join_qr(shows.node.at(), o.secret).await.unwrap();
}

/// They keep connections, as the app does. Where a device is, is told as the local network would.
pub fn everyone(all: &[&Dev]) {
    for a in all {
        for b in all {
            if a.node.id() != b.node.id() && !b.node.at().is_empty() {
                a.node.found(b.node.at());
            }
        }
    }
    for a in all {
        a.node.connect_all();
        let n = a.node.clone();
        tokio::spawn(async move {
            for _ in 0..200 {
                tokio::time::sleep(Duration::from_millis(100)).await;
                n.connect_all();
            }
        });
    }
}

pub async fn until(most: Duration, mut ok: impl FnMut() -> bool) {
    let t = Instant::now();
    while !ok() {
        assert!(t.elapsed() < most, "it took longer than {most:?}");
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
}

pub async fn same(all: &[&Dev]) {
    until(Duration::from_secs(15), || {
        let p: Vec<String> = all.iter().map(|d| d.log.picture().unwrap()).collect();
        p.windows(2).all(|w| w[0] == w[1])
    })
    .await;
}

/// A relay in this process, behind a wire that writes down every byte.
pub async fn relay_here() -> (String, Arc<Mutex<Vec<u8>>>, iroh_relay::server::Server) {
    use iroh_relay::server::{RelayConfig, Server, ServerConfig};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let mut c = ServerConfig::default();
    c.relay = Some(RelayConfig::new(([127, 0, 0, 1], 0)));
    let server = Server::spawn(c).await.unwrap();
    let to = server.http_addr().unwrap();
    let seen: Arc<Mutex<Vec<u8>>> = Arc::default();
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = l.local_addr().unwrap();
    let s = seen.clone();
    tokio::spawn(async move {
        while let Ok((a, _)) = l.accept().await {
            let b = tokio::net::TcpStream::connect(to).await.unwrap();
            let ((mut ar, mut aw), (mut br, mut bw)) = (a.into_split(), b.into_split());
            let s = s.clone();
            tokio::spawn(async move {
                let mut buf = vec![0; 65536];
                while let Ok(n @ 1..) = ar.read(&mut buf).await {
                    s.lock().unwrap().extend_from_slice(&buf[..n]);
                    if bw.write_all(&buf[..n]).await.is_err() {
                        break;
                    }
                }
            });
            tokio::spawn(async move { tokio::io::copy(&mut br, &mut aw).await });
        }
    });
    (format!("http://{at}"), seen, server)
}

pub async fn dev_relay(name: &str, url: &str) -> Dev {
    let d = make(
        name,
        Ways {
            away: true,
            relay: url.into(),
            only_relay: true,
        },
    )
    .await;
    d.node.ep().online().await;
    d
}

pub fn make_folder(at: &Path, n: usize) {
    std::fs::create_dir_all(at.join("sub/deep/er")).unwrap();
    for i in 0..n {
        let d = if i % 3 == 0 { "sub/deep/er" } else { "sub" };
        std::fs::write(
            at.join(d).join(format!("{i}.txt")),
            format!("file {i} ").repeat(i % 40),
        )
        .unwrap();
    }
    std::fs::write(at.join("run.sh"), "#!/bin/sh\necho hi\n").unwrap();
    std::fs::write(at.join("ünï 日本.txt"), "").unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::{symlink, PermissionsExt};
        std::fs::set_permissions(at.join("run.sh"), std::fs::Permissions::from_mode(0o755)).unwrap();
        symlink("/etc", at.join("out")).unwrap();
        symlink("..", at.join("sub/round")).unwrap();
        symlink("/etc/hostname", at.join("host")).unwrap();
    }
}

pub fn assert_same_folder(a: &Path, b: &Path) {
    fn all(d: &Path, top: &Path, out: &mut std::collections::BTreeMap<String, (Vec<u8>, u64, bool)>) {
        for e in std::fs::read_dir(d).unwrap().flatten() {
            let t = e.file_type().unwrap();
            if t.is_dir() {
                all(&e.path(), top, out);
            } else if t.is_file() {
                let m = e.metadata().unwrap();
                let ms = m
                    .modified()
                    .unwrap()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap()
                    .as_millis() as u64;
                #[cfg(unix)]
                let x = std::os::unix::fs::PermissionsExt::mode(&m.permissions()) & 0o100 != 0;
                #[cfg(not(unix))]
                let x = false;
                let p = e
                    .path()
                    .strip_prefix(top)
                    .unwrap()
                    .to_string_lossy()
                    .replace('\\', "/");
                out.insert(p, (std::fs::read(e.path()).unwrap(), ms, x));
            }
        }
    }
    let (mut x, mut y) = Default::default();
    all(a, a, &mut x);
    all(b, b, &mut y);
    assert!(!x.is_empty());
    assert_eq!(x.keys().collect::<Vec<_>>(), y.keys().collect::<Vec<_>>());
    for (k, v) in &x {
        assert!(v == &y[k], "{k}");
    }
}

pub fn text(s: &str) -> Value {
    json!(s)
}
