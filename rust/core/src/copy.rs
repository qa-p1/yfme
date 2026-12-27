//! The copy that stays when yfme is deleted. On a phone everything an app keeps goes with the app, so yfme writes the chat into a
//! plain folder outside of it, by itself, after every change.
//!
//! It is a backup without a password (`backup.rs`). On Android the files of the chat live in that folder too, so nothing takes
//! room twice: `Documents/yfme` holds the files as a person can read them, and `Documents/yfme/yfme-backup` the chat. An iPhone
//! lets an app write only into a folder that the person picked, so there the files are copied into the backup as well.
use crate::backup::{self, Backup, Head};
use crate::engine::Engine;
use crate::log::Have;
use crate::seal::write_private;
use crate::{held, CoreError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tokio::sync::Notify;

const README: &str = "yfme keeps your chat here, so that it stays when you delete the app.\n\n\
The folders hold your files as they are. The folder yfme-backup holds the chat, and no password protects it: whoever can read\n\
this folder can read the chat. Please do not change or move anything in here.\n\n\
To bring it back, install yfme and tap \"Bring your chat back\".\n";

/// What this device knows about its copy. In the data folder, readable by the owner only.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Own {
    /// Empty: there is none.
    pub folder: String,
    pub key: String,
    /// The files of the chat live in that folder too.
    pub files: bool,
    /// They are on their way there. After a stop it goes on.
    pub moving: bool,
    /// The person turned it off. It never comes back by itself.
    pub off: bool,
    pub at: u64,
    pub bytes: u64,
    pub things: u64,
    pub away: u64,
    pub problem: Option<String>,
    /// The copy before this one. It goes when the new one is whole.
    pub before: Option<String>,
    /// When it was said that this phone is still the only device.
    pub told: u64,
    /// That it does not go on was said. Until it does again.
    pub said: bool,
}

#[derive(Default)]
pub struct Copying {
    /// Something changed.
    pub changed: Notify,
    /// It does not wait for its turn: the app goes to the back.
    pub soon: Notify,
    pub stop: AtomicBool,
    /// The person asked for it.
    pub again: AtomicBool,
    running: AtomicBool,
    /// Held while the copy is written, moved or taken away.
    busy: Mutex<()>,
}

/// Whether this chat knows everything that the copy knows, so that it is a copy of this chat and not of another one.
fn same_chat(e: &Engine, head: &Head) -> Result<bool> {
    let mine = e.log.have()?;
    Ok(head
        .have
        .iter()
        .all(|(d, n)| mine.get(d).copied().unwrap_or(0) >= *n))
}

fn denied() -> CoreError {
    std::io::Error::from(std::io::ErrorKind::PermissionDenied).into()
}

impl Engine {
    pub(crate) fn own_copy(&self) -> Own {
        std::fs::read(self.dir.join("copy.json"))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    pub(crate) fn keep_copy(&self, o: &Own) -> Result<()> {
        write_private(&self.dir.join("copy.json"), &serde_json::to_vec_pretty(o)?)
    }

    /// Moves the files of the chat into `to` itself.
    pub(crate) fn files_to(&self, to: &Path) -> Result<()> {
        if self.files.dir() == to {
            return Ok(());
        }
        let mut told = Instant::now();
        self.files.move_to(to, |a, b| {
            if told.elapsed().as_millis() > 300 || a == b {
                told = Instant::now();
                self.event(json!({ "t": "moving_files", "done": a, "of": b }));
            }
        })?;
        self.settings.set(&self.log, "files_dir", json!(to))
    }

    /// For the page Backup.
    pub fn copy_state(&self) -> Value {
        let o = self.own_copy();
        json!({
            "on": !o.folder.is_empty(), "off": o.off, "folder": if o.folder.is_empty() { None } else { Some(&o.folder) },
            "files": o.files, "moving": o.moving, "at": if o.at > 0 { Some(o.at) } else { None }, "bytes": o.bytes,
            "things": o.things, "away": o.away, "problem": o.problem, "running": self.copy.running.load(Ordering::Relaxed),
        })
    }

    /// What lies in a folder from before: null when there is no copy. `hidden`: there is one and the system does not let yfme read
    /// it yet. `mine`: it is a copy of this chat.
    pub fn copy_look(&self, folder: &str) -> Result<Value> {
        let at = &backup::newest(Path::new(folder));
        let place = backup::place(at);
        if !place.is_dir() {
            return Ok(Value::Null);
        }
        if std::fs::read(place.join("keys.json")).is_err() {
            return Ok(json!({ "hidden": true }));
        }
        let Some(b) = backup::open_without(at)? else {
            return Ok(Value::Null);
        };
        let Some(h) = b.head()? else {
            return Ok(Value::Null);
        };
        Ok(json!({
            "at": h.at, "things": h.things, "bytes": h.bytes, "device": h.device, "mine": same_chat(self, &h)?,
        }))
    }

    /// Turns the copy on, or goes on with the one that is there. `files`: the files of the chat live in the folder. `sees`: this
    /// device can read what others wrote there, so what it does not see is not there. `beside`: when a copy of another chat lies
    /// there, a folder next to it is taken. Without that the answer is `{other: true}` and nothing happens. `inside`: yfme may write
    /// in this folder alone, so the one that is taken lies in it. That is also so when a backup with a password lies there.
    pub fn copy_on(
        &self,
        folder: &str,
        files: bool,
        sees: bool,
        beside: bool,
        inside: bool,
    ) -> Result<Value> {
        let first = PathBuf::from(folder);
        if !first.is_absolute() || first.starts_with(&self.dir) || self.dir.starts_with(&first) {
            return Err(CoreError::Refused("inside yfme"));
        }
        self.copy.stop.store(true, Ordering::SeqCst);
        let _one = held(&self.copy.busy);
        self.copy.stop.store(false, Ordering::SeqCst);
        let old = self.own_copy();
        let mut at = first.clone();
        let mut n = 1;
        let b = loop {
            if n > 99 {
                return Err(CoreError::Refused("too many copies"));
            }
            let place = backup::place(&at);
            let there = place.is_dir();
            let unseen = there && !sees && std::fs::read(place.join("keys.json")).is_err();
            if unseen && !beside {
                // One of an earlier yfme on this phone, most likely. Nothing is written over what cannot be seen.
                return Err(denied());
            }
            std::fs::create_dir_all(&at)?;
            let b = if unseen {
                None
            } else if there && place.join("keys.json").exists() {
                backup::open_without(&at)?
            } else {
                Some(backup::make_open(&at)?)
            };
            let fits = match &b {
                Some(b) => match b.head()? {
                    Some(h) => same_chat(self, &h)?,
                    None => true,
                },
                None => false,
            };
            match b {
                Some(b) if fits => break b,
                Some(_) if !beside => return Ok(json!({ "other": true })),
                _ => {
                    n += 1;
                    at = if inside {
                        first.join(if n == 2 {
                            "yfme".into()
                        } else {
                            format!("yfme {}", n - 1)
                        })
                    } else {
                        let name = first.file_name().map(|n| n.to_string_lossy().into_owned());
                        first.with_file_name(format!("{} {n}", name.unwrap_or_else(|| "yfme".into())))
                    };
                }
            }
        };
        // Pictures and films of the chat stay out of the phone's gallery, as they did inside the app.
        let _ = std::fs::write(at.join(".nomedia"), b"");
        let _ = std::fs::write(at.join("Read me.txt"), README);
        let place = at.to_string_lossy().into_owned();
        let known = old.key == b.key();
        if files && self.files.dir() == at && self.files.away() {
            self.files.begin_again()?;
            self.count_all()?;
        }
        // Never the folder that is written now, also when all of it was deleted and made again.
        let before = match &old {
            o if known || o.folder.is_empty() || o.folder == place => o.before.clone(),
            o => Some(o.folder.clone()),
        }
        .filter(|b| *b != place);
        self.keep_copy(&Own {
            key: b.key(),
            files,
            moving: files && self.files.dir() != at,
            before,
            told: old.told,
            folder: place.clone(),
            ..if known { old } else { Own::default() }
        })?;
        self.copy.changed.notify_one();
        self.copy.soon.notify_one();
        self.refresh();
        Ok(json!({ "folder": place, "other": n > 1 }))
    }

    /// Turned on, tried, and it does not work.
    pub(crate) fn copy_stands(&self) -> bool {
        let o = self.own_copy();
        !o.folder.is_empty() && o.problem.is_some()
    }

    /// Goes on with the copy that this chat was just brought back from.
    pub(crate) fn copy_goes_on(&self, b: &Backup) -> Result<()> {
        let old = self.own_copy();
        let folder = b.beside().to_string_lossy().into_owned();
        let before = (!old.folder.is_empty() && old.folder != folder).then_some(old.folder);
        self.keep_copy(&Own {
            folder,
            key: b.key(),
            files: true,
            before,
            told: old.told,
            ..Default::default()
        })?;
        self.copy.changed.notify_one();
        Ok(())
    }

    /// Turns it off. The files come back into the app, and what only the copy still had comes with them. Then the copy goes.
    pub fn copy_off(&self) -> Result<()> {
        self.copy.stop.store(true, Ordering::SeqCst);
        let _one = held(&self.copy.busy);
        self.copy.stop.store(false, Ordering::SeqCst);
        let o = self.own_copy();
        if !o.folder.is_empty() {
            let at = PathBuf::from(&o.folder);
            if self.files.dir() == at && !at.is_dir() {
                self.files.begin_again()?;
                self.count_all()?;
            }
            if let Ok(b) = backup::open_with_key(&at, &o.key) {
                if b.head()?.is_some() {
                    b.restore(&self.files, |_, _| true)?;
                }
            }
            if self.files.dir() == at {
                self.files_to(&self.dir.join("files"))?;
            }
            remove_copy(&at);
            if let Some(b) = &o.before {
                remove_copy(Path::new(b));
            }
        }
        self.keep_copy(&Own {
            off: true,
            told: o.told,
            ..Default::default()
        })?;
        self.refresh();
        Ok(())
    }

    /// This device was removed from the chat: the copy goes too.
    pub(crate) fn copy_forget(&self) {
        let o = self.own_copy();
        for f in [Some(o.folder), o.before]
            .into_iter()
            .flatten()
            .filter(|f| !f.is_empty())
        {
            remove_copy(Path::new(&f));
        }
    }

    /// Writes the copy a few seconds after something changed, and never more than a sixtieth of the time.
    pub(crate) async fn copying(self) {
        let mut last: Option<Have> = None;
        self.copy.changed.notify_one();
        loop {
            tokio::select! {
                _ = self.copy.changed.notified() => {}
                // What did not work is tried again.
                _ = tokio::time::sleep(Duration::from_secs(600)) => {}
            }
            tokio::select! {
                _ = self.copy.soon.notified() => {}
                _ = tokio::time::sleep(Duration::from_secs(3)) => {}
            }
            if self.is_stopping() {
                return;
            }
            let t = Instant::now();
            let me = self.clone();
            let was = last.take();
            last = tokio::task::spawn_blocking(move || me.copy_step(was))
                .await
                .ok()
                .flatten();
            let rest = (t.elapsed() * 60).clamp(Duration::from_secs(10), Duration::from_secs(600));
            tokio::select! {
                _ = self.copy.soon.notified() => self.copy.changed.notify_one(),
                _ = tokio::time::sleep(rest) => {}
            }
        }
    }

    /// One turn. Gives what the chat knew when the copy was made, or nothing when it did not work.
    pub fn copy_step(&self, was: Option<Have>) -> Option<Have> {
        let _one = held(&self.copy.busy);
        let mut o = self.own_copy();
        if o.folder.is_empty() || self.is_stopping() {
            return None;
        }
        let have = self.log.have().ok()?;
        let there = backup::place(Path::new(&o.folder)).join("head.json").is_file();
        let again = self.copy.again.swap(false, Ordering::SeqCst);
        if !again && there && o.at > 0 && !o.moving && o.problem.is_none() && was.as_ref() == Some(&have) {
            return was;
        }
        self.copy.running.store(true, Ordering::SeqCst);
        let out = self.copy_now(&mut o);
        self.copy.running.store(false, Ordering::SeqCst);
        let first = o.at == 0;
        match &out {
            Ok(h) => {
                (o.at, o.bytes, o.things, o.away, o.problem) = (h.at, h.bytes, h.things, h.away, None);
                o.said = false;
                if let Some(b) = o.before.take().filter(|b| *b != o.folder) {
                    remove_copy(Path::new(&b));
                }
            }
            Err(e) if e.why() == "stopped" => return None,
            Err(e) => {
                log::warn!("copy: {}", e.code());
                o.problem = Some(e.code().into());
            }
        }
        if let Err(e) = self.keep_copy(&o) {
            log::warn!("copy: {}", e.code());
        }
        self.event(json!({ "t": "copied_out", "first": first && out.is_ok(), "problem": o.problem }));
        self.refresh();
        out.is_ok().then_some(have)
    }

    fn copy_now(&self, o: &mut Own) -> Result<Head> {
        let at = PathBuf::from(&o.folder);
        if !at.is_dir() || (o.files && !o.moving && self.files.away()) {
            // Taken away by hand, or the right to it was. It is not made anew behind the person's back.
            return Err(denied());
        }
        if o.moving {
            self.files_to(&at)?;
            o.moving = false;
            self.keep_copy(o)?;
        }
        if !backup::place(&at).is_dir() {
            // Only the chat was deleted there, and the files are left. It is written again.
            o.key = backup::make_open(&at)?.key();
            self.keep_copy(o)?;
        }
        let b = backup::open_without(&at)?
            .filter(|b| b.key() == o.key)
            .ok_or(CoreError::Refused("another chat"))?;
        b.run(&self.files, self.head_now(), |_, _| {
            !self.copy.stop.load(Ordering::Relaxed) && !self.is_stopping()
        })
    }
}

/// Takes a copy away, and its folder when nothing else is in it.
fn remove_copy(folder: &Path) {
    let _ = std::fs::remove_dir_all(backup::place(folder));
    for f in [".nomedia", ".yfme", "Read me.txt"] {
        let _ = std::fs::remove_file(folder.join(f));
    }
    crate::engine::empty_dirs(folder);
    let _ = std::fs::remove_dir(folder);
}
