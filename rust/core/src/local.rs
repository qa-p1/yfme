//! How the command line and a second start talk to the yfme that runs: one line of JSON there, one back, over a
//! socket that only this person can open.
use crate::commands::Call;
use crate::engine::Engine;
use crate::{hex, link, CoreError, Result};
use interprocess::local_socket::tokio::prelude::*;
use interprocess::local_socket::{tokio::Stream, ListenerOptions, Name};
use serde_json::{json, Value};
use std::path::Path;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};

const LINE: u64 = 32 * 1024 * 1024;

fn mark(dir: &Path) -> String {
    let d = dir.canonicalize().unwrap_or_else(|_| dir.to_path_buf());
    hex(&blake3::hash(d.to_string_lossy().as_bytes()).as_bytes()[..12])
}

#[cfg(windows)]
fn name(dir: &Path) -> Result<Name<'static>> {
    use interprocess::local_socket::{GenericNamespaced, ToNsName};
    Ok(format!("yfme-{}", mark(dir)).to_ns_name::<GenericNamespaced>()?)
}

#[cfg(not(windows))]
fn socket(dir: &Path) -> std::path::PathBuf {
    let own = dir.join("yfme.sock");
    // A socket's path has a limit of about 100 letters.
    if own.as_os_str().len() < 100 {
        return own;
    }
    let run = std::env::var_os("XDG_RUNTIME_DIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    run.join(format!("yfme-{}.sock", mark(dir)))
}

#[cfg(not(windows))]
fn name(dir: &Path) -> Result<Name<'static>> {
    use interprocess::local_socket::{GenericFilePath, ToFsName};
    Ok(socket(dir).to_fs_name::<GenericFilePath>()?)
}

/// Listens until yfme stops. The folder's lock is held, so an old socket file belongs to nobody.
pub async fn serve(core: Engine) -> Result<()> {
    #[cfg(not(windows))]
    let _ = std::fs::remove_file(socket(&core.dir));
    let o = ListenerOptions::new().name(name(&core.dir)?);
    #[cfg(target_os = "linux")]
    let o = {
        use interprocess::os::unix::local_socket::ListenerOptionsExt;
        o.mode(0o600)
    };
    let l = match o.create_tokio() {
        Ok(l) => l,
        Err(e) => {
            log::warn!("local: no socket: {:?}", e.kind());
            return Err(e.into());
        }
    };
    // Only Linux can make it private from the start. Elsewhere its folder belongs to this person alone anyway.
    #[cfg(all(unix, not(target_os = "linux")))]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(socket(&core.dir), std::fs::Permissions::from_mode(0o600))?;
    }
    loop {
        let Ok(c) = l.accept().await else {
            tokio::time::sleep(Duration::from_millis(200)).await;
            continue;
        };
        let core = core.clone();
        tokio::spawn(async move {
            let _ = talk(core, c).await;
        });
    }
}

async fn talk(core: Engine, c: Stream) -> Result<()> {
    let mut w = &c;
    let mut r = BufReader::new(&c);
    loop {
        let mut line = String::new();
        if (&mut r).take(LINE).read_line(&mut line).await? == 0 {
            return Ok(());
        }
        let v: Value = serde_json::from_str(&line)?;
        let out = if let Some(x) = v["open"].as_str() {
            #[cfg(feature = "desk")]
            crate::clip::system::remember_front();
            // The name of a window, or what a second start was opened with: an address, or files to be kept.
            core.event(if v["paths"].as_array().is_some_and(|p| !p.is_empty()) {
                json!({ "t": "open_files", "paths": v["paths"] })
            } else if x.contains(':') {
                json!({ "t": "open_link", "link": x })
            } else {
                json!({ "t": "open_window", "window": x })
            });
            Ok(Value::Null)
        } else {
            match serde_json::from_value::<Call>(v) {
                Ok(c) => core.call(c).await,
                Err(_) => Err(CoreError::NotSupported("question")),
            }
        };
        let out = match out {
            Ok(v) => json!({ "ok": v }),
            Err(e) => json!({ "error": { "code": e.code(), "why": e.why() } }),
        };
        w.write_all(format!("{out}\n").as_bytes()).await?;
        w.flush().await?;
    }
}

/// The other end: asks the yfme that runs on this folder.
pub struct Line(BufReader<Stream>);

impl Line {
    pub async fn open(dir: &Path) -> Result<Line> {
        let c = Stream::connect(name(dir)?).await.map_err(link)?;
        Ok(Line(BufReader::new(c)))
    }

    /// Gives the answer, or the code of what went wrong.
    pub async fn ask(&mut self, v: &Value) -> Result<std::result::Result<Value, String>> {
        let mut w = self.0.get_ref();
        w.write_all(format!("{v}\n").as_bytes()).await?;
        w.flush().await?;
        let mut line = String::new();
        if self.0.read_line(&mut line).await? == 0 {
            return Err(CoreError::Link("closed".into()));
        }
        let mut v: Value = serde_json::from_str(&line)?;
        Ok(match v["error"]["code"].as_str() {
            Some(c) => Err(c.to_string()),
            None => Ok(v["ok"].take()),
        })
    }
}

/// Where a computer's yfme keeps its chat. `YFME_DIR` puts it elsewhere. `lib/app/boot.dart` says the same.
pub fn data_dir() -> std::path::PathBuf {
    use std::path::PathBuf;
    let env = |k: &str| std::env::var_os(k).filter(|v| !v.is_empty()).map(PathBuf::from);
    if let Some(d) = env("YFME_DIR") {
        return d;
    }
    #[cfg(windows)]
    return env("APPDATA").unwrap_or_else(std::env::temp_dir).join("yfme");
    #[cfg(target_os = "macos")]
    return env("HOME")
        .unwrap_or_else(std::env::temp_dir)
        .join("Library/Application Support/yfme");
    #[cfg(not(any(windows, target_os = "macos")))]
    return env("XDG_DATA_HOME")
        .unwrap_or_else(|| {
            env("HOME")
                .unwrap_or_else(std::env::temp_dir)
                .join(".local/share")
        })
        .join("yfme");
}

/// This computer's own name.
pub fn computer_name() -> String {
    let named = |v: Option<String>| v.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
    let run = |p: &str, a: &[&str]| {
        let o = std::process::Command::new(p).args(a).output().ok()?;
        o.status
            .success()
            .then(|| String::from_utf8_lossy(&o.stdout).into_owned())
    };
    let n = if cfg!(windows) {
        named(std::env::var("COMPUTERNAME").ok())
    } else if cfg!(target_os = "macos") {
        named(run("scutil", &["--get", "ComputerName"]))
    } else {
        named(std::fs::read_to_string("/etc/hostname").ok()).or_else(|| named(run("hostname", &[])))
    };
    n.unwrap_or_else(|| "Computer".into())
}
