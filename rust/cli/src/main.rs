//! `yfme` on the command line, and the Home device without a window. It asks the yfme that runs, and opens the
//! chat itself when none does.
mod home;

use clap::{Parser, Subcommand};
use serde_json::{json, Value};
use std::io::{IsTerminal, Read, Write};
use std::path::PathBuf;
use std::process::ExitCode;
use std::time::{Duration, Instant};
use yfme_core::commands::Call;
use yfme_core::engine::{Config, Engine};
use yfme_core::local::{computer_name, data_dir, Line};
use yfme_core::CoreError;

#[derive(Parser)]
#[command(
    name = "yfme",
    version,
    about = "Your fav me: one chat with yourself, on every device"
)]
struct Cli {
    /// Answer in JSON.
    #[arg(long, global = true)]
    json: bool,
    /// The folder with the chat, when it is not the usual one.
    #[arg(long, global = true)]
    dir: Option<PathBuf>,
    #[command(subcommand)]
    what: Option<What>,
}

#[derive(Subcommand)]
enum What {
    /// Put files, a folder, a link or a text in the chat. `-` reads a pipe.
    Send {
        #[arg(required = true)]
        what: Vec<String>,
        /// Why you keep it.
        #[arg(long)]
        note: Option<String>,
        /// The name of a file that comes through a pipe.
        #[arg(long)]
        name: Option<String>,
        /// Only for this device.
        #[arg(long)]
        to: Option<String>,
    },
    /// Search.
    Find {
        #[arg(required = true)]
        words: Vec<String>,
        #[arg(short = 'n', long, default_value_t = 20)]
        most: usize,
    },
    /// The newest things.
    List {
        /// Like `photo`, `file`, `reel`, `link`.
        #[arg(long)]
        kind: Option<String>,
        #[arg(short = 'n', long, default_value_t = 20)]
        most: usize,
    },
    /// Write a thing's file or text to a file, to a folder, or to `-`.
    Get {
        thing: String,
        #[arg(default_value = ".")]
        to: String,
    },
    /// What was copied last, on any device.
    Paste,
    /// Keep a full copy of everything here, without a window.
    Home {
        /// How much of the disk it may use, like `500GB`, or `none`. It stays until another is given.
        #[arg(long, value_parser = home::limit)]
        limit: Option<u64>,
        /// What this device is called.
        #[arg(long)]
        name: Option<String>,
        /// Your own relay, like `https://relay.example.org`, or `public`. It stays until another is given.
        #[arg(long, value_parser = home::relay)]
        relay: Option<String>,
    },
    /// Your devices.
    Devices,
    /// Add this computer to a chat: with the link in another device's code, or show a code here.
    Pair { link: Option<String> },
    /// Open a window of the app: `chat`, `picker`, `popup`, `shot`. For the shortcuts of your desktop. Or a `yfme:` link.
    Open {
        #[arg(default_value = "chat")]
        window: String,
        /// Files for the page that asks where they should go.
        #[arg(long, num_args = 1..)]
        files: Vec<String>,
    },
}

/// The yfme that runs, or one of our own for this one command.
enum Core {
    Runs(Box<Line>),
    Own(Engine),
}

impl Core {
    async fn open(dir: &std::path::Path) -> Result<Core, String> {
        if let Ok(l) = Line::open(dir).await {
            return Ok(Core::Runs(Box::new(l)));
        }
        let e = Engine::start(config(dir, None))
            .await
            .map_err(|e| e.code().to_string())?;
        Ok(Core::Own(e))
    }

    async fn ask(&mut self, v: Value) -> Result<Value, String> {
        match self {
            Core::Runs(l) => l.ask(&v).await.map_err(|e| e.code().to_string())?,
            Core::Own(e) => {
                let c: Call = serde_json::from_value(v).map_err(|_| "unknown".to_string())?;
                e.call(c).await.map_err(|e| e.code().to_string())
            }
        }
    }

    async fn close(self) {
        if let Core::Own(e) = self {
            e.stop().await;
        }
    }
}

pub fn config(dir: &std::path::Path, name: Option<String>) -> Config {
    let kind = if cfg!(windows) {
        "windows"
    } else if cfg!(target_os = "macos") {
        "macos"
    } else {
        "linux"
    };
    Config {
        dir: dir.to_string_lossy().into(),
        name: name.unwrap_or_else(computer_name),
        kind: kind.into(),
        locale: std::env::var("LC_ALL")
            .or_else(|_| std::env::var("LANG"))
            .unwrap_or_default(),
        ..Default::default()
    }
}

/// What a person reads for a code.
pub fn words(code: &str) -> &str {
    match code {
        "not_found" => "Not found.",
        "no_link" => "That device cannot be reached now.",
        "runs" => "yfme runs here already. In the app, a computer becomes a Home device under Devices.",
        "locked" => "This folder is in use by another yfme that does not answer.",
        "wrong_code" => "That code is wrong.",
        "old_code" => "That code is too old. Make a new one.",
        "not_ours" => "That is not a yfme code.",
        "disk_full" => "The disk is full.",
        "no_permission" => "No permission.",
        "not_supported" => "That does not work here.",
        "refused" => "Not allowed.",
        _ => "It did not work.",
    }
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    let Some(what) = cli.what else {
        use clap::CommandFactory;
        let _ = Cli::command().print_help();
        return ExitCode::from(2);
    };
    let dir = cli.dir.unwrap_or_else(data_dir);
    let Ok(rt) = yfme_core::api::runtime() else {
        return ExitCode::FAILURE;
    };
    let out = rt.block_on(async {
        if let What::Home { limit, name, relay } = what {
            return home::run(&dir, limit, name, relay).await;
        }
        let mut core = Core::open(&dir).await?;
        let out = run(&mut core, what, cli.json).await;
        core.close().await;
        out
    });
    match out {
        Ok(()) => ExitCode::SUCCESS,
        Err(code) => {
            if cli.json {
                println!("{}", json!({ "error": code }));
            } else {
                eprintln!("{}", words(&code));
            }
            ExitCode::FAILURE
        }
    }
}

fn say(json: bool, v: &Value, plain: impl FnOnce() -> String) {
    let text = if json { v.to_string() } else { plain() };
    // A pipe that closed early, as with `head`, is no error.
    let _ = writeln!(std::io::stdout(), "{text}");
}

fn row(t: &Value) -> String {
    let f = &t["f"];
    let name = [
        &f["title"],
        &f["files"][0]["name"],
        &f["text"],
        &f["note"],
        &f["link"]["url"],
    ]
    .iter()
    .find_map(|v| v.as_str().filter(|s| !s.trim().is_empty()))
    .unwrap_or("")
    .lines()
    .next()
    .unwrap_or("")
    .chars()
    .take(90)
    .collect::<String>();
    format!(
        "{}  {:8} {}",
        &t["id"].as_str().unwrap_or("")[..8.min(t["id"].as_str().unwrap_or("").len())],
        t["kind"].as_str().unwrap_or(""),
        name
    )
}

/// The whole id from its first letters, as the lists show them.
async fn full_id(core: &mut Core, short: &str) -> Result<String, String> {
    if short.len() == 32 {
        return Ok(short.into());
    }
    if short.len() < 4 || !short.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("not_found".into());
    }
    let v = core
        .ask(json!({ "q": "ask", "name": "id", "args": { "start": short } }))
        .await?;
    v["id"]
        .as_str()
        .map(str::to_string)
        .ok_or_else(|| "not_found".into())
}

async fn until_taken(core: &mut Core, id: &str) -> Result<Value, String> {
    let from = Instant::now();
    loop {
        let t = core.ask(json!({ "q": "thing", "id": id })).await?;
        if t["f"]["save"]["state"] == "failed" {
            return Err(t["f"]["save"]["code"].as_str().unwrap_or("unknown").into());
        }
        if t["here"].as_f64().unwrap_or(0.0) >= 1.0 {
            return Ok(t);
        }
        // Reading a very large file takes a while, and that is fine.
        if from.elapsed() > Duration::from_secs(24 * 3600) {
            return Err("unknown".into());
        }
        tokio::time::sleep(Duration::from_millis(80)).await;
    }
}

async fn run(core: &mut Core, what: What, json_out: bool) -> Result<(), String> {
    let io = |e: std::io::Error| CoreError::from(e).code().to_string();
    match what {
        What::Send { what, note, name, to } => {
            let to = match to {
                Some(n) => Some(device(core, &n).await?),
                None => None,
            };
            let mut d = json!({});
            if let Some(n) = note {
                d["note"] = json!(n);
            }
            if let Some(t) = to {
                d["to"] = json!(t);
            }
            let paths: Vec<PathBuf> = what.iter().map(PathBuf::from).collect();
            if what == ["-"] {
                let mut b = vec![];
                std::io::stdin().lock().read_to_end(&mut b).map_err(io)?;
                match (name, String::from_utf8(b)) {
                    (None, Ok(t)) => d["text"] = json!(t),
                    (name, b) => {
                        let b = b.map(String::into_bytes).unwrap_or_else(|e| e.into_bytes());
                        let p = std::env::temp_dir().join(format!("yfme-{}", std::process::id()));
                        std::fs::write(&p, b).map_err(io)?;
                        d["files"] = json!([{ "path": p, "name": name.unwrap_or_else(|| "file".into()), "take": true }]);
                    }
                }
            } else if paths.iter().all(|p| p.exists()) {
                let files: Result<Vec<Value>, std::io::Error> = paths.iter().map(|p| Ok(json!({ "path": p.canonicalize()?, "folder": p.is_dir(), "name": p.canonicalize()?.file_name().map(|n| n.to_string_lossy()) }))).collect();
                d["files"] = json!(files.map_err(io)?);
            } else {
                d["text"] = json!(what.join(" "));
            }
            let id = core.ask(json!({ "q": "drop", "drop": d })).await?;
            let id = id.as_str().unwrap_or("").to_string();
            let t = until_taken(core, &id).await?;
            if matches!(core, Core::Own(e) if e.state()["devices"].as_array().is_some_and(|d| !d.is_empty()))
            {
                // Give it a moment to reach a device that is near.
                tokio::time::sleep(Duration::from_millis(1500)).await;
            }
            say(json_out, &t, || row(&t));
        }
        What::Find { words, most } => {
            let v = core
                .ask(json!({ "q": "find", "text": words.join(" "), "limit": most }))
                .await?;
            let hits = v["words"].as_array().cloned().unwrap_or_default();
            let meant = v["meaning"].as_array().cloned().unwrap_or_default();
            if hits.is_empty() && meant.is_empty() {
                if json_out {
                    say(true, &v, String::new);
                }
                return Err("not_found".into());
            }
            say(json_out, &v, || {
                hits.iter()
                    .chain(&meant)
                    .map(|h| row(&h["thing"]))
                    .collect::<Vec<_>>()
                    .join("\n")
            });
        }
        What::List { kind, most } => {
            let q = match kind {
                Some(k) => json!({ "kinds": [k] }),
                None => json!({}),
            };
            let v = core
                .ask(json!({ "q": "things", "query": q, "limit": most }))
                .await?;
            say(json_out, &v, || {
                v["things"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(row)
                    .collect::<Vec<_>>()
                    .join("\n")
            });
        }
        What::Get { thing, to } => {
            let id = full_id(core, &thing).await?;
            // It comes from another device first when it is not here.
            let c = loop {
                match core
                    .ask(json!({ "q": "ask", "name": "copy", "args": { "thing": id } }))
                    .await
                {
                    Err(e) if e == "not_found" => {
                        let t = core.ask(json!({ "q": "thing", "id": id })).await?;
                        if t.is_null() || t["here"].as_f64().unwrap_or(1.0) >= 1.0 {
                            return Err("not_found".into());
                        }
                        tokio::time::sleep(Duration::from_millis(300)).await;
                    }
                    r => break r?,
                }
            };
            let mut files: Vec<PathBuf> = c["files"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|f| f.as_str().map(PathBuf::from))
                .collect();
            files.extend(c["picture"].as_str().map(PathBuf::from));
            let text = c["text"].as_str().unwrap_or("");
            if to == "-" {
                let mut out = std::io::stdout().lock();
                match files.first() {
                    Some(f) => std::io::copy(&mut std::fs::File::open(f).map_err(io)?, &mut out)
                        .map(|_| ())
                        .map_err(io)?,
                    None => writeln!(out, "{text}").map_err(io)?,
                }
                return Ok(());
            }
            let to = PathBuf::from(to);
            if files.len() > 1 {
                // Under one name each would take the place of the one before.
                std::fs::create_dir_all(&to).map_err(io)?;
            }
            let mut wrote = vec![];
            if files.is_empty() {
                let p = if to.is_dir() {
                    yfme_core::files::free_name(&to, "yfme.txt")
                } else {
                    to.clone()
                };
                std::fs::write(&p, text).map_err(io)?;
                wrote.push(p);
            }
            for f in files {
                let name = f
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_default();
                let p = if to.is_dir() {
                    yfme_core::files::free_name(&to, &name)
                } else {
                    to.clone()
                };
                std::fs::copy(&f, &p).map_err(io)?;
                wrote.push(p);
            }
            say(json_out, &json!({ "files": wrote }), || {
                wrote
                    .iter()
                    .map(|p| p.display().to_string())
                    .collect::<Vec<_>>()
                    .join("\n")
            });
        }
        What::Paste => {
            let v = core
                .ask(json!({ "q": "things", "query": { "kinds": ["clip"], "clips": true }, "limit": 1 }))
                .await?;
            let t = &v["things"][0];
            let Some(id) = t["id"].as_str() else {
                return Err("not_found".into());
            };
            let c = core
                .ask(json!({ "q": "ask", "name": "copy", "args": { "thing": id } }))
                .await?;
            let files: Vec<&str> = c["files"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
                .chain(c["picture"].as_str())
                .collect();
            say(json_out, &c, || {
                if files.is_empty() {
                    c["text"].as_str().unwrap_or("").to_string()
                } else {
                    files.join("\n")
                }
            });
        }
        What::Devices => {
            let v = core.ask(json!({ "q": "ask", "name": "state" })).await?;
            let all: Vec<&Value> = std::iter::once(&v["me"])
                .chain(v["devices"].as_array().into_iter().flatten())
                .collect();
            say(json_out, &json!(all), || {
                all.iter()
                    .enumerate()
                    .map(|(i, d)| {
                        let way = match d["way"].as_str() {
                            _ if i == 0 => "this one",
                            Some("nearby" | "direct") => "connected",
                            Some("relay") => "connected through a relay",
                            _ => "not connected",
                        };
                        format!(
                            "{:24} {:8} {}{}",
                            d["name"].as_str().unwrap_or(""),
                            d["kind"].as_str().unwrap_or(""),
                            way,
                            if d["home"] == true { ", Home device" } else { "" }
                        )
                    })
                    .collect::<Vec<_>>()
                    .join("\n")
            });
        }
        What::Pair { link: Some(link) } => {
            core.ask(json!({ "q": "run", "command": { "t": "pair.join", "link": link } }))
                .await?;
            say(json_out, &json!({ "ok": true }), || {
                "Paired. The chat comes in now.".into()
            });
            if let Core::Own(e) = core {
                home::until_quiet(e, Duration::from_secs(600)).await;
            }
        }
        What::Pair { link: None } => {
            core.ask(json!({ "q": "run", "command": { "t": "pair.show" } }))
                .await?;
            let v = core.ask(json!({ "q": "ask", "name": "state" })).await?;
            let n = v["devices"].as_array().map(Vec::len).unwrap_or(0);
            say(json_out, &v["offer"], || {
                home::card(&v["offer"], std::io::stdout().is_terminal())
            });
            // The code is good for five minutes.
            for _ in 0..600 {
                tokio::time::sleep(Duration::from_millis(500)).await;
                let v = core.ask(json!({ "q": "ask", "name": "state" })).await?;
                if v["devices"].as_array().map(Vec::len).unwrap_or(0) > n {
                    say(json_out, &json!({ "ok": true }), || "Paired.".into());
                    if let Core::Own(e) = core {
                        home::until_quiet(e, Duration::from_secs(600)).await;
                    }
                    return Ok(());
                }
            }
            return Err("old_code".into());
        }
        What::Open { window, files } => match core {
            Core::Runs(l) => {
                l.ask(&json!({ "open": window, "paths": files }))
                    .await
                    .map_err(|e| e.code().to_string())??;
            }
            // The app itself is not running, and a command line has no window.
            Core::Own(_) => return Err("not_supported".into()),
        },
        What::Home { .. } => {}
    }
    Ok(())
}

async fn device(core: &mut Core, name: &str) -> Result<String, String> {
    let v = core.ask(json!({ "q": "ask", "name": "state" })).await?;
    v["devices"]
        .as_array()
        .into_iter()
        .flatten()
        .find(|d| d["name"].as_str().is_some_and(|n| n.eq_ignore_ascii_case(name)) || d["id"] == name)
        .and_then(|d| d["id"].as_str().map(str::to_string))
        .ok_or_else(|| "not_found".into())
}
