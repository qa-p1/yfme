//! Runs one download job the way the app does and prints the saved path.
//! Usage: fetch <spec.json>   (fields mirror JobSpec/PartSpec)
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::sync::{mpsc, Arc, Mutex};
use std::time::Duration;
use yfme_saver::api::types::*;
use yfme_saver::core::job::Engine;

fn main() {
    let path = std::env::args().nth(1).expect("spec path");
    let j: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let s = |v: &serde_json::Value| v.as_str().unwrap_or_default().to_string();
    let parts = j["parts"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| PartSpec {
            kind: match p["kind"].as_str().unwrap() {
                "hls" => PartKind::Hls,
                "segments" => PartKind::Segments,
                _ => PartKind::Http,
            },
            url: s(&p["url"]),
            headers: p["headers"]
                .as_object()
                .map(|m| m.iter().map(|(k, v)| (k.clone(), s(v))).collect())
                .unwrap_or_default(),
            size_hint: p["size"].as_u64(),
            ext: s(&p["ext"]),
            init_url: None,
            segment_urls: p["segments"]
                .as_array()
                .map(|a| a.iter().map(s).collect())
                .unwrap_or_default(),
        })
        .collect();
    let spec = JobSpec {
        id: s(&j["id"]),
        dir: s(&j["dir"]),
        stem: s(&j["stem"]),
        ext: s(&j["ext"]),
        parts,
        mux: j["mux"].as_bool().unwrap_or(false),
    };
    let work = std::env::temp_dir().join("yfme-fetch");
    let engine = Engine::new(work).unwrap();
    let (tx, rx) = mpsc::channel::<JobEvent>();
    let tx = Mutex::new(tx);
    engine.set_sink(Arc::new(move |e| {
        let _ = tx.lock().unwrap().send(e);
    }));
    engine.start(spec);
    let started = std::time::Instant::now();
    loop {
        let e = rx.recv_timeout(Duration::from_secs(600)).expect("job stalled");
        match e.state {
            JobState::Done => {
                eprintln!("done in {:.1}s", started.elapsed().as_secs_f64());
                println!("{}", e.path.unwrap());
                if let Some(p) = e.sound {
                    eprintln!("sound beside it: {p}");
                }
                return;
            }
            JobState::Failed => {
                eprintln!(
                    "failed [{}]: {}",
                    e.error_kind.unwrap_or_default(),
                    e.error.unwrap_or_default()
                );
                std::process::exit(2);
            }
            JobState::Running if e.total > 0 => {
                eprint!(
                    "\r{:5.1}%  {:>8} KB/s ",
                    e.done as f64 * 100.0 / e.total as f64,
                    e.speed / 1000
                );
            }
            _ => {}
        }
    }
}
