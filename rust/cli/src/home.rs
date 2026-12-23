//! The Home device: a machine that stays on, keeps everything and hands it to the others.
use crate::config;
use qrcode::render::unicode::Dense1x2;
use qrcode::QrCode;
use serde_json::{json, Value};
use std::io::IsTerminal;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use yfme_core::commands::Command;
use yfme_core::engine::Engine;
use yfme_core::CoreError;

/// The code for the other device: a QR, and the six digits below.
pub fn card(offer: &Value, qr: bool) -> String {
    let link = offer["link"].as_str().unwrap_or("");
    let code = offer["code"].as_str().unwrap_or("");
    let mut out = String::new();
    if qr {
        if let Ok(q) = QrCode::with_error_correction_level(link, qrcode::EcLevel::L) {
            out += &q
                .render::<Dense1x2>()
                .dark_color(Dense1x2::Light)
                .light_color(Dense1x2::Dark)
                .build();
            out.push('\n');
        }
    }
    let half = code.len() / 2;
    out + &format!(
        "Scan it with yfme on your phone, or type {} {}.\nIt is good for five minutes.\n{link}",
        &code[..half],
        &code[half..]
    )
}

/// `500GB`, `1.5 TB`, `200 MB`, or plain bytes.
pub fn size(s: &str) -> Option<u64> {
    let s = s.trim().to_lowercase().replace(' ', "");
    let n: String = s
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.')
        .collect();
    let by: f64 = match s[n.len()..].trim_end_matches('b').trim_end_matches('i') {
        "" => 1.0,
        "k" => 1e3,
        "m" => 1e6,
        "g" => 1e9,
        "t" => 1e12,
        _ => return None,
    };
    n.parse::<f64>()
        .ok()
        .filter(|n| *n > 0.0)
        .map(|n| (n * by) as u64)
}

pub fn limit(s: &str) -> Result<u64, String> {
    if s == "none" {
        return Ok(0);
    }
    size(s).ok_or_else(|| "write it like 500GB, or none".into())
}

/// The setting's own text: empty for the public ones.
pub fn relay(s: &str) -> Result<String, String> {
    let s = s.trim();
    if s == "public" {
        return Ok(String::new());
    }
    let host = s.strip_prefix("https://").unwrap_or("");
    let ok = host.contains('.') && !host.contains(char::is_whitespace);
    ok.then(|| s.to_string())
        .ok_or_else(|| "write it like https://relay.example.org, or public".into())
}

/// Waits until nothing moves any more.
pub async fn until_quiet(core: &Engine, most: Duration) {
    let from = Instant::now();
    let mut quiet = 0;
    while quiet < 6 && from.elapsed() < most {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let s = core.state();
        let moving = s["transfers"].as_array().is_some_and(|t| {
            t.iter()
                .any(|t| t["state"] == "moving" || t["state"] == "waiting")
        });
        quiet = if moving { 0 } else { quiet + 1 };
    }
}

async fn stopped() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        if let Ok(mut t) = signal(SignalKind::terminate()) {
            tokio::select! {
                _ = t.recv() => {}
                _ = tokio::signal::ctrl_c() => {}
            }
            return;
        }
    }
    let _ = tokio::signal::ctrl_c().await;
}

pub async fn run(
    dir: &Path,
    limit: Option<u64>,
    name: Option<String>,
    relay: Option<String>,
) -> Result<(), String> {
    let core = Engine::start(config(dir, name.clone()))
        .await
        .map_err(|e| match e {
            CoreError::Locked => "runs".to_string(),
            e => e.code().to_string(),
        })?;
    let me = core.log.me.clone();
    let run = |c: Command| {
        let core = core.clone();
        async move { core.run(c).await.map_err(|e| e.code().to_string()) }
    };
    if let Some(n) = name {
        run(Command::DeviceRename {
            id: me.clone(),
            name: n,
        })
        .await?;
    }
    run(Command::DeviceHome {
        id: me.clone(),
        on: true,
    })
    .await?;
    if let Some(r) = relay {
        run(Command::Setting {
            name: "relay".into(),
            value: json!(r),
        })
        .await?;
    }
    // The limit may have been given earlier, or on another device.
    let limit = limit.unwrap_or_else(|| core.state()["me"]["keep"]["limit"].as_u64().unwrap_or(0));
    let keep = serde_json::from_value(json!({ "mode": "all", "limit": limit })).map_err(|_| "unknown")?;
    run(Command::DeviceKeep { id: me, keep }).await?;
    // A server is awake, plugged in and on a cable.
    let around = serde_json::from_value(json!({ "wifi": true, "battery": 100, "charging": true }))
        .map_err(|_| "unknown")?;
    run(Command::Around(around)).await?;
    let events: Arc<Mutex<Vec<Value>>> = Arc::default();
    let e = events.clone();
    core.listen(Arc::new(move |l| {
        if let Ok(v) = serde_json::from_str::<Value>(&l) {
            if v["e"] == "event" || v["e"] == "gone" {
                if let Ok(mut e) = e.lock() {
                    e.push(v);
                }
            }
        }
        true
    }));
    let tty = std::io::stdout().is_terminal();
    let alone = core.state()["devices"].as_array().is_none_or(|d| d.is_empty());
    println!("yfme keeps a copy of everything in {}", dir.display());
    if alone {
        run(Command::PairShow).await?;
        println!("{}", card(&core.state()["offer"], tty));
    }
    let stop = stopped();
    tokio::pin!(stop);
    let mut shown = Instant::now();
    loop {
        tokio::select! {
            _ = &mut stop => break,
            _ = tokio::time::sleep(Duration::from_millis(500)) => {}
        }
        let all: Vec<Value> = events
            .lock()
            .map(|mut e| std::mem::take(&mut *e))
            .unwrap_or_default();
        for v in all {
            if v["e"] == "gone" {
                println!("This device was removed from the chat. Nothing of it is left here.");
                return Ok(());
            }
            match v["event"]["t"].as_str() {
                Some("paired") => {
                    let id = v["event"]["device"].as_str().unwrap_or("").to_string();
                    println!("{} joined.", core.device_name(&id));
                }
                // Somebody who is at that other device says yes there. Here is nobody to ask.
                Some("pair_ask") => run(Command::PairAnswer { together: true }).await.map(|_| ())?,
                _ => {}
            }
        }
        let s = core.state();
        let alone = s["devices"].as_array().is_none_or(|d| d.is_empty());
        if alone && s["offer"].is_null() && shown.elapsed() > Duration::from_secs(5) {
            shown = Instant::now();
            run(Command::PairShow).await?;
            println!("{}", card(&core.state()["offer"], tty));
        }
    }
    println!("Stopping.");
    core.stop().await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_as_people_write_them() {
        for (s, n) in [
            ("500GB", 500_000_000_000),
            ("1.5 TB", 1_500_000_000_000),
            ("200mb", 200_000_000),
            ("4096", 4096),
            ("10GiB", 10_000_000_000),
        ] {
            assert_eq!(size(s), Some(n), "{s}");
        }
        for s in ["", "much", "5 apples", "-1"] {
            assert_eq!(size(s), None, "{s}");
        }
    }
}
