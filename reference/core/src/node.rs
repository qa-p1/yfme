//! One device on the network. `iroh` gives the encrypted link, finds the way through home routers, and
//! knows the other side by its key. This file decides who may talk and what is said.
use crate::files::{valid_root, PIECE};
use crate::log::{Have, Log, Op};
use crate::pair::{proof, same, Offer, Typed};
use crate::{link, CoreError, Result};
use iroh::endpoint::{presets, Connection, RecvStream, SendStream};
use iroh::{Endpoint, EndpointAddr, SecretKey};
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

pub const PAIR: &[u8] = b"yfme/1/pair";
pub const TALK: &[u8] = b"yfme/1";
const MAX: usize = 32 * 1024 * 1024;
const BATCH: usize = 2000;

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "t", rename_all = "snake_case")]
enum Msg {
    JoinQr {
        name: String,
        proof: String,
    },
    JoinCode {
        name: String,
        spake: String,
    },
    CodeAnswer {
        spake: String,
    },
    CodeProof {
        proof: String,
    },
    Welcome {
        name: String,
        proof: String,
    },
    Sync {
        have: Have,
    },
    Ops {
        have: Have,
        ops: Vec<Op>,
        more: bool,
    },
    List {
        root: String,
    },
    Listed {
        size: u64,
        bytes: u64,
    },
    Piece {
        root: String,
        i: u64,
    },
    Sending {
        bytes: u64,
    },
    No {
        why: String,
    },
    Done,
}

async fn say(s: &mut SendStream, m: &Msg) -> Result<()> {
    let b = serde_json::to_vec(m)?;
    s.write_all(&(b.len() as u32).to_be_bytes())
        .await
        .map_err(link)?;
    s.write_all(&b).await.map_err(link)
}

async fn hear(r: &mut RecvStream) -> Result<Msg> {
    let mut n = [0u8; 4];
    r.read_exact(&mut n).await.map_err(link)?;
    let n = u32::from_be_bytes(n) as usize;
    if n > MAX {
        return Err(CoreError::Refused("too long"));
    }
    match serde_json::from_slice(&raw(r, n).await?)? {
        Msg::No { why } if why == "gone" => Err(CoreError::Refused("this device was removed")),
        Msg::No { why } if why == "code" => Err(CoreError::WrongCode),
        Msg::No { .. } => Err(CoreError::Missing),
        m => Ok(m),
    }
}

async fn raw(r: &mut RecvStream, n: usize) -> Result<Vec<u8>> {
    let mut b = vec![0u8; n];
    r.read_exact(&mut b).await.map_err(link)?;
    Ok(b)
}

#[derive(Clone)]
pub struct Node {
    pub log: Arc<Log>,
    pub name: String,
    pub offer: Arc<Mutex<Option<Offer>>>,
    ep: Endpoint,
    /// Pieces sent, for tests and for the speed on screen.
    pub sent: Arc<AtomicU64>,
}

impl Node {
    /// `presets::Minimal` stays on the local network. The app uses `presets::N0` when "Away from home" is on.
    pub async fn start(dir: &Path, name: &str, key: SecretKey) -> Result<Node> {
        let id = key.public().to_string();
        let ep = Endpoint::builder(presets::Minimal)
            .secret_key(key)
            .alpns(vec![PAIR.to_vec(), TALK.to_vec()])
            .bind()
            .await
            .map_err(link)?;
        let log = Arc::new(Log::open(&dir.join("yfme.db"), &id)?);
        log.add_device(&id, name)?;
        let node = Node {
            log,
            name: name.into(),
            offer: Arc::default(),
            ep,
            sent: Arc::default(),
        };
        let me = node.clone();
        tokio::spawn(async move {
            while let Some(inc) = me.ep.accept().await {
                let me = me.clone();
                tokio::spawn(async move {
                    if let Ok(c) = inc.await {
                        let _ = if c.alpn() == PAIR {
                            me.welcome(c).await
                        } else {
                            me.serve(c).await
                        };
                    }
                });
            }
        });
        Ok(node)
    }

    pub fn id(&self) -> String {
        self.log.me.clone()
    }

    /// Where this device is on this computer, for tests. The app fills in the found addresses.
    pub fn at(&self) -> EndpointAddr {
        let port = self
            .ep
            .bound_sockets()
            .iter()
            .find(|a| a.is_ipv4())
            .map(|a| a.port())
            .unwrap_or(0);
        EndpointAddr::new(self.ep.id()).with_ip_addr(([127, 0, 0, 1], port).into())
    }

    pub async fn stop(&self) {
        self.ep.close().await;
    }

    pub fn show_offer(&self) -> Offer {
        let o = Offer::new();
        *self.offer.lock().unwrap_or_else(|e| e.into_inner()) = Some(o.clone());
        o
    }

    pub async fn join_qr(&self, at: EndpointAddr, secret: [u8; 32]) -> Result<()> {
        let them = at.id.to_string();
        let c = self.ep.connect(at, PAIR).await.map_err(link)?;
        let (mut s, mut r) = c.open_bi().await.map_err(link)?;
        let p = proof(&secret, "join", &self.id(), &them);
        say(
            &mut s,
            &Msg::JoinQr {
                name: self.name.clone(),
                proof: p,
            },
        )
        .await?;
        self.welcomed(&mut r, &secret, &them).await
    }

    pub async fn join_code(&self, at: EndpointAddr, code: &str) -> Result<()> {
        let them = at.id.to_string();
        let c = self.ep.connect(at, PAIR).await.map_err(link)?;
        let (mut s, mut r) = c.open_bi().await.map_err(link)?;
        let (t, mine) = Typed::start(code, true, &self.id(), &them);
        say(
            &mut s,
            &Msg::JoinCode {
                name: self.name.clone(),
                spake: mine,
            },
        )
        .await?;
        let Msg::CodeAnswer { spake } = hear(&mut r).await? else {
            return Err(CoreError::Refused("out of turn"));
        };
        let key = t.finish(&spake)?;
        say(
            &mut s,
            &Msg::CodeProof {
                proof: proof(&key, "join", &self.id(), &them),
            },
        )
        .await?;
        self.welcomed(&mut r, &key, &them).await
    }

    async fn welcomed(&self, r: &mut RecvStream, key: &[u8; 32], them: &str) -> Result<()> {
        let Msg::Welcome { name, proof: p } = hear(r).await? else {
            return Err(CoreError::Refused("out of turn"));
        };
        if !same(&p, &proof(key, "show", &self.id(), them)) {
            return Err(CoreError::WrongCode);
        }
        self.log.add_device(them, &name)
    }

    async fn welcome(&self, c: Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        let (mut s, mut r) = c.accept_bi().await.map_err(link)?;
        // One try is used up before anything is checked, so many connections at once gain nothing.
        let offer = {
            let mut o = self.offer.lock().unwrap_or_else(|e| e.into_inner());
            match o.as_mut() {
                Some(x) if x.good() => {
                    x.tries -= 1;
                    Some(x.clone())
                }
                _ => None,
            }
        };
        let answer = async {
            let offer = offer.ok_or(CoreError::WrongCode)?;
            let (name, key, p) = match hear(&mut r).await? {
                Msg::JoinQr { name, proof } => (name, offer.secret, proof),
                Msg::JoinCode { name, spake } => {
                    let (t, mine) = Typed::start(&offer.code, false, &them, &self.id());
                    let key = t.finish(&spake)?;
                    say(&mut s, &Msg::CodeAnswer { spake: mine }).await?;
                    let Msg::CodeProof { proof } = hear(&mut r).await? else {
                        return Err(CoreError::WrongCode);
                    };
                    (name, key, proof)
                }
                _ => return Err(CoreError::Refused("out of turn")),
            };
            if !same(&p, &proof(&key, "join", &them, &self.id())) {
                return Err(CoreError::WrongCode);
            }
            self.log.add_device(&them, &name)?;
            *self.offer.lock().unwrap_or_else(|e| e.into_inner()) = None;
            let p = proof(&key, "show", &them, &self.id());
            say(
                &mut s,
                &Msg::Welcome {
                    name: self.name.clone(),
                    proof: p,
                },
            )
            .await
        }
        .await;
        if answer.is_err() {
            say(&mut s, &Msg::No { why: "code".into() }).await?;
        }
        s.finish().map_err(link)?;
        c.closed().await;
        answer
    }

    async fn serve(&self, c: Connection) -> Result<()> {
        let them = c.remote_id().to_string();
        while let Ok((mut s, mut r)) = c.accept_bi().await {
            // Asked for every request, so a device removed a moment ago is out at once.
            if !self.log.trusts(&them)? {
                say(&mut s, &Msg::No { why: "gone".into() }).await?;
                s.finish().map_err(link)?;
                continue;
            }
            let me = self.clone();
            tokio::spawn(async move {
                if me.answer(&mut s, &mut r).await.is_err() {
                    let _ = say(
                        &mut s,
                        &Msg::No {
                            why: "missing".into(),
                        },
                    )
                    .await;
                }
                let _ = s.finish();
            });
        }
        Ok(())
    }

    async fn answer(&self, s: &mut SendStream, r: &mut RecvStream) -> Result<()> {
        match hear(r).await? {
            Msg::Sync { have } => {
                let ops = self.log.missing(&have, BATCH)?;
                let more = ops.len() == BATCH;
                say(
                    s,
                    &Msg::Ops {
                        have: self.log.have()?,
                        ops,
                        more,
                    },
                )
                .await?;
                if let Msg::Ops { ops, .. } = hear(r).await? {
                    self.log.apply(&ops)?;
                }
                say(s, &Msg::Done).await
            }
            Msg::List { root } => {
                let (size, list, _) = self.log.file(&root)?.ok_or(CoreError::Missing)?;
                say(
                    s,
                    &Msg::Listed {
                        size,
                        bytes: list.len() as u64,
                    },
                )
                .await?;
                s.write_all(&list).await.map_err(link)
            }
            Msg::Piece { root, i } => {
                let b = self.log.piece(&root, i)?;
                say(
                    s,
                    &Msg::Sending {
                        bytes: b.len() as u64,
                    },
                )
                .await?;
                s.write_all(&b).await.map_err(link)?;
                self.sent.fetch_add(1, Ordering::Relaxed);
                Ok(())
            }
            _ => Err(CoreError::Refused("unknown")),
        }
    }

    pub async fn connect(&self, at: EndpointAddr) -> Result<Connection> {
        if !self.log.trusts(&at.id.to_string())? {
            return Err(CoreError::Refused("not one of your devices"));
        }
        self.ep.connect(at, TALK).await.map_err(link)
    }

    /// Both devices end with everything either of them had.
    pub async fn sync(&self, c: &Connection) -> Result<()> {
        loop {
            let (mut s, mut r) = c.open_bi().await.map_err(link)?;
            say(
                &mut s,
                &Msg::Sync {
                    have: self.log.have()?,
                },
            )
            .await?;
            let Msg::Ops { have, ops, more } = hear(&mut r).await? else {
                return Err(CoreError::Refused("out of turn"));
            };
            self.log.apply(&ops)?;
            let mine = self.log.missing(&have, BATCH)?;
            let more_mine = mine.len() == BATCH;
            say(
                &mut s,
                &Msg::Ops {
                    have: Have::new(),
                    ops: mine,
                    more: more_mine,
                },
            )
            .await?;
            hear(&mut r).await?;
            if !more && !more_mine {
                return Ok(());
            }
        }
    }

    /// Fetches what is missing of a file, from as many devices as have it. `stop_after` is for tests.
    pub async fn fetch(
        &self,
        from: &[Connection],
        root: &str,
        to: &Path,
        stop_after: Option<usize>,
    ) -> Result<bool> {
        if !valid_root(root) {
            return Err(CoreError::Damaged);
        }
        if self.log.file(root)?.is_none() {
            for c in from {
                let (mut s, mut r) = c.open_bi().await.map_err(link)?;
                say(&mut s, &Msg::List { root: root.into() }).await?;
                if let Ok(Msg::Listed { size, bytes }) = hear(&mut r).await {
                    if bytes as usize <= MAX * 8 {
                        let list = raw(&mut r, bytes as usize).await?;
                        self.log.note_file(root, size, &list, to)?;
                        break;
                    }
                }
            }
        }
        let mut want = self.log.wanted(root)?;
        let whole = stop_after.is_none_or(|n| n >= want.len());
        want.truncate(stop_after.unwrap_or(usize::MAX));
        let want = Arc::new(Mutex::new(want));
        let mut jobs = tokio::task::JoinSet::new();
        for c in from.iter().flat_map(|c| [c.clone(), c.clone()]) {
            let (me, want, root) = (self.clone(), want.clone(), root.to_string());
            jobs.spawn(async move {
                loop {
                    let next = want.lock().unwrap_or_else(|e| e.into_inner()).pop();
                    let Some(i) = next else { return };
                    if me.one(&c, &root, i).await.is_err() {
                        want.lock().unwrap_or_else(|e| e.into_inner()).push(i);
                        return; // this device cannot help; the others carry on
                    }
                }
            });
        }
        while jobs.join_next().await.is_some() {}
        Ok(whole && self.log.wanted(root)?.is_empty())
    }

    async fn one(&self, c: &Connection, root: &str, i: u64) -> Result<()> {
        let (mut s, mut r) = c.open_bi().await.map_err(link)?;
        say(
            &mut s,
            &Msg::Piece {
                root: root.into(),
                i,
            },
        )
        .await?;
        let Msg::Sending { bytes } = hear(&mut r).await? else {
            return Err(CoreError::Damaged);
        };
        if bytes as usize > PIECE {
            return Err(CoreError::Damaged);
        }
        self.log
            .put_piece(root, i, &raw(&mut r, bytes as usize).await?)
    }
}
