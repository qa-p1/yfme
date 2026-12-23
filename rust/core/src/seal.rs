//! Hidden things. Their fields and their files are sealed with XChaCha20-Poly1305 under the chat's key.
//!
//! Until something is hidden for the first time the key lies in `chat.key`, readable by the owner only.
//! From then on it lies nowhere in the clear: a PIN opens it (Argon2id), and phones and computers with
//! a fingerprint reader keep it in the system's own safe. The sealed key is shared by all devices, so one
//! PIN opens them all, and a device that joins gets hidden things as they are: sealed.
use crate::files::PIECE;
use crate::log::Log;
use crate::{hex, unhex, CoreError, Result};
use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// What sealing adds to each piece: a nonce and a mark that shows changes.
pub const EXTRA: usize = 24 + 16;
/// Plain bytes in one sealed piece, so that a sealed piece is a piece.
pub const PLAIN: usize = PIECE - EXTRA;
const TRIES: u64 = 5;

pub fn seal(key: &[u8; 32], plain: &[u8], about: &[u8]) -> Result<Vec<u8>> {
    let nonce: [u8; 24] = rand::random();
    let c = XChaCha20Poly1305::new(&Key::from(*key));
    let sealed = c
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: plain,
                aad: about,
            },
        )
        .map_err(|_| CoreError::Damaged)?;
    let mut out = nonce.to_vec();
    out.extend(sealed);
    Ok(out)
}

pub fn unseal(key: &[u8; 32], sealed: &[u8], about: &[u8]) -> Result<Vec<u8>> {
    if sealed.len() < EXTRA {
        return Err(CoreError::Damaged);
    }
    let (n, body) = sealed.split_at(24);
    let mut nonce = [0u8; 24];
    nonce.copy_from_slice(n);
    let c = XChaCha20Poly1305::new(&Key::from(*key));
    c.decrypt(
        &XNonce::from(nonce),
        Payload {
            msg: body,
            aad: about,
        },
    )
    .map_err(|_| CoreError::Damaged)
}

/// A key made from what a person typed. Slow on purpose: 64 MB and three rounds.
pub fn stretch(secret: &str, salt: &[u8]) -> Result<[u8; 32]> {
    let mut out = [0u8; 32];
    let p =
        Params::new(if cfg!(test) { 1024 } else { 65536 }, 3, 1, Some(32)).map_err(|_| CoreError::Damaged)?;
    Argon2::new(Algorithm::Argon2id, Version::V0x13, p)
        .hash_password_into(secret.as_bytes(), salt, &mut out)
        .map_err(|_| CoreError::Damaged)?;
    Ok(out)
}

/// A secret kept so that only what the person types opens it.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Wrapped {
    pub salt: String,
    pub sealed: String,
}

pub fn wrap(secret: &[u8; 32], typed: &str) -> Result<Wrapped> {
    let salt: [u8; 16] = rand::random();
    let k = stretch(typed, &salt)?;
    Ok(Wrapped {
        salt: hex(&salt),
        sealed: hex(&seal(&k, secret, b"yfme/key")?),
    })
}

pub fn unwrap(w: &Wrapped, typed: &str) -> Result<[u8; 32]> {
    let salt = unhex(&w.salt).ok_or(CoreError::Damaged)?;
    let sealed = unhex(&w.sealed).ok_or(CoreError::Damaged)?;
    let plain =
        unseal(&stretch(typed, &salt)?, &sealed, b"yfme/key").map_err(|_| CoreError::WrongPassword)?;
    plain.try_into().map_err(|_| CoreError::Damaged)
}

/// Writes a file that only its owner can read, whole or not at all.
pub fn write_private(path: &Path, bytes: &[u8]) -> Result<()> {
    let tmp = path.with_extension("new");
    {
        #[allow(unused_mut)]
        let mut o = std::fs::OpenOptions::new();
        o.write(true).create(true).truncate(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            o.mode(0o600);
        }
        let mut f = o.open(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
    }
    std::fs::rename(&tmp, path)?;
    Ok(())
}

pub struct Seal {
    file: PathBuf,
    key: Mutex<Option<[u8; 32]>>,
}

impl Seal {
    /// Opens the key of the chat if it lies in the clear, or makes one for a new chat.
    pub fn start(dir: &Path, log: &Log) -> Result<Seal> {
        let file = dir.join("chat.key");
        let read = |p: &Path| -> Option<[u8; 32]> {
            let s = std::fs::read_to_string(p).ok()?;
            unhex(s.trim()).and_then(|k| k.try_into().ok())
        };
        let me = Seal {
            file,
            key: Mutex::new(None),
        };
        let next = me.file.with_extension("next");
        if me.wrapped(log)?.is_some() {
            // With a PIN it lies nowhere in the clear. A stop right after it was set may have left it there.
            for f in [&me.file, &next] {
                let _ = std::fs::remove_file(f);
            }
            return Ok(me);
        }
        if let Some(k) = read(&next) {
            if log.shared("key_id")? == Some(json!(crate::node::key_id(&k))) {
                std::fs::rename(&next, &me.file)?;
            } else {
                let _ = std::fs::remove_file(&next);
            }
        }
        let key = read(&me.file);
        me.put(key);
        if key.is_none() {
            if me.file.exists() && !log.sealed()?.is_empty() {
                // It cannot be read now. A new one in its place would make all that is hidden unreadable for good.
                return Err(CoreError::Damaged);
            }
            let k: [u8; 32] = rand::random();
            write_private(&me.file, hex(&k).as_bytes())?;
            me.put(Some(k));
        }
        Ok(me)
    }

    fn put(&self, k: Option<[u8; 32]>) {
        *self.key.lock().unwrap_or_else(|e| e.into_inner()) = k;
    }

    pub fn key(&self) -> Result<[u8; 32]> {
        self.key
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .ok_or(CoreError::Locked)
    }

    pub fn is_open(&self) -> bool {
        self.key().is_ok()
    }

    /// The key as the other devices hold it, once there is a PIN.
    pub fn wrapped(&self, log: &Log) -> Result<Option<Wrapped>> {
        Ok(log.shared("lock")?.and_then(|v| serde_json::from_value(v).ok()))
    }

    pub fn has_pin(&self, log: &Log) -> bool {
        matches!(self.wrapped(log), Ok(Some(_)))
    }

    /// Sets or changes the PIN. From now on the key is in memory only while open.
    pub fn set_pin(&self, log: &Log, pin: &str) -> Result<()> {
        if pin.chars().count() < 4 {
            return Err(CoreError::Refused("too short"));
        }
        let k = self.key()?;
        log.set_all(&[
            (
                "set:lock".into(),
                "v".into(),
                serde_json::to_value(wrap(&k, pin)?)?,
            ),
            ("set:key_id".into(), "v".into(), json!(crate::node::key_id(&k))),
        ])?;
        match std::fs::remove_file(&self.file) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.into()),
            _ => Ok(()),
        }
    }

    /// How long to wait before the next try, in milliseconds.
    pub fn wait(&self, log: &Log) -> Result<u64> {
        let v = log.local("pin")?.unwrap_or(Value::Null);
        // Never longer than the last wrong one costs: the clock may have been ahead then.
        let most = Self::pause(v["wrong"].as_u64().unwrap_or(0));
        Ok(v["next"]
            .as_u64()
            .unwrap_or(0)
            .saturating_sub(log.now())
            .min(most))
    }

    fn pause(wrong: u64) -> u64 {
        if wrong < TRIES {
            return 0;
        }
        30_000u64 << (wrong - TRIES).min(12)
    }

    /// Five tries, then a wait that doubles with each wrong one.
    pub fn open_pin(&self, log: &Log, pin: &str) -> Result<()> {
        if self.wait(log)? > 0 {
            return Err(CoreError::Refused("wait"));
        }
        let w = self.wrapped(log)?.ok_or(CoreError::Missing)?;
        let wrong = log.local("pin")?.and_then(|v| v["wrong"].as_u64()).unwrap_or(0) + 1;
        // Counted before it is checked, so that pulling the plug does not give a free try.
        let next = if wrong >= TRIES {
            log.now() + Self::pause(wrong)
        } else {
            0
        };
        log.set_local("pin", &json!({ "wrong": wrong, "next": next }))?;
        let k = unwrap(&w, pin)?;
        log.set_local("pin", &json!({ "wrong": 0, "next": 0 }))?;
        self.put(Some(k));
        Ok(())
    }

    /// With the key from the system's safe, after a fingerprint or a face.
    pub fn open_key(&self, log: &Log, key: &str) -> Result<()> {
        let k: [u8; 32] = unhex(key)
            .and_then(|k| k.try_into().ok())
            .ok_or(CoreError::WrongPassword)?;
        // Of another chat, or from before two chats became one: it would open nothing, and seal what nobody can read.
        let right = match (self.key(), log.shared("key_id")?) {
            (Ok(open), _) => open == k,
            (_, Some(id)) => id == json!(crate::node::key_id(&k)),
            _ => true,
        };
        if !right {
            return Err(CoreError::WrongPassword);
        }
        self.put(Some(k));
        Ok(())
    }

    /// Forgets the key, once there is a PIN to open it again.
    pub fn close(&self, log: &Log) -> Result<()> {
        if self.has_pin(log) {
            self.put(None);
        }
        Ok(())
    }

    /// Lays the key of another chat ready, before anything is sealed with it. A stop in between leaves either the old key and
    /// what it opens, or the new one: `start` sees from the chat which of them it is.
    pub fn ready(&self, key: &[u8; 32]) -> Result<()> {
        write_private(&self.file.with_extension("next"), hex(key).as_bytes())
    }

    /// Takes the key of the chat this device joined.
    pub fn take(&self, key: [u8; 32], keep_on_disk: bool) -> Result<()> {
        if keep_on_disk {
            write_private(&self.file, hex(&key).as_bytes())?;
        } else {
            let _ = std::fs::remove_file(&self.file);
        }
        let _ = std::fs::remove_file(self.file.with_extension("next"));
        self.put(Some(key));
        Ok(())
    }

    /// The key is known only sealed: the PIN comes later, from the person.
    pub fn forget(&self) {
        let _ = std::fs::remove_file(&self.file);
        self.put(None);
    }
}

/// Seals a file piece by piece, in little memory. Every piece knows its number, so none can be moved.
pub fn seal_file(key: &[u8; 32], from: &Path, to: &Path) -> Result<()> {
    let mut f = File::open(from)?;
    let mut out = File::create(to)?;
    let mut buf = vec![0u8; PLAIN];
    let mut i = 0u64;
    loop {
        let n = fill(&mut f, &mut buf)?;
        if n == 0 {
            break;
        }
        out.write_all(&seal(key, &buf[..n], &i.to_be_bytes())?)?;
        i += 1;
    }
    out.sync_all()?;
    Ok(())
}

pub fn unseal_file(key: &[u8; 32], from: &Path, to: &Path) -> Result<()> {
    let mut f = File::open(from)?;
    let mut out = File::create(to)?;
    let mut buf = vec![0u8; PIECE];
    let mut i = 0u64;
    loop {
        let n = fill(&mut f, &mut buf)?;
        if n == 0 {
            break;
        }
        out.write_all(&unseal(key, &buf[..n], &i.to_be_bytes())?)?;
        i += 1;
    }
    out.sync_all()?;
    Ok(())
}

/// The size of a sealed file once it is open.
pub fn plain_size(sealed: u64) -> u64 {
    sealed.saturating_sub(crate::files::pieces(sealed) * EXTRA as u64)
}

pub(crate) fn fill(f: &mut impl Read, buf: &mut [u8]) -> Result<usize> {
    let mut n = 0;
    while n < buf.len() {
        match f.read(&mut buf[n..]) {
            Ok(0) => break,
            Ok(k) => n += k,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => {}
            Err(e) => return Err(e.into()),
        }
    }
    Ok(n)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_sealed_file_opens_again_and_only_as_it_was() {
        let d = tempfile::tempdir().unwrap();
        let (a, b, c) = (d.path().join("a"), d.path().join("b"), d.path().join("c"));
        let key: [u8; 32] = rand::random();
        for n in [0, 1, PLAIN - 1, PLAIN, PLAIN + 1] {
            let plain: Vec<u8> = (0..n).map(|i| (i * 7) as u8).collect();
            std::fs::write(&a, &plain).unwrap();
            seal_file(&key, &a, &b).unwrap();
            assert_eq!(plain_size(std::fs::metadata(&b).unwrap().len()), n as u64);
            unseal_file(&key, &b, &c).unwrap();
            assert!(std::fs::read(&c).unwrap() == plain, "{n}");
        }
        let mut x = std::fs::read(&b).unwrap();
        x[100] ^= 1;
        std::fs::write(&b, x).unwrap();
        assert!(unseal_file(&key, &b, &c).is_err());
    }

    #[test]
    fn five_wrong_pins_wait_and_the_right_one_opens() {
        let d = tempfile::tempdir().unwrap();
        let log = Log::open(&d.path().join("l.db"), "me").unwrap();
        let s = Seal::start(d.path(), &log).unwrap();
        let k = s.key().unwrap();
        assert!(d.path().join("chat.key").exists());
        assert!(s.set_pin(&log, "12").is_err());
        s.set_pin(&log, "2580").unwrap();
        assert!(!d.path().join("chat.key").exists());
        s.close(&log).unwrap();
        assert!(matches!(s.key(), Err(CoreError::Locked)));
        for _ in 0..5 {
            assert!(matches!(s.open_pin(&log, "0000"), Err(CoreError::WrongPassword)));
        }
        assert!(matches!(
            s.open_pin(&log, "2580"),
            Err(CoreError::Refused("wait"))
        ));
        log.skew.store(31_000, std::sync::atomic::Ordering::Relaxed);
        assert!(s.open_pin(&log, "0000").is_err());
        assert!(s.wait(&log).unwrap() > 50_000, "the wait doubles");
        log.skew.store(120_000, std::sync::atomic::Ordering::Relaxed);
        s.open_pin(&log, "2580").unwrap();
        assert_eq!(s.key().unwrap(), k);
        // A device that starts again asks for the PIN.
        assert!(!Seal::start(d.path(), &log).unwrap().is_open());
    }
}
