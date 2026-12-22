//! What the app calls. One JSON question in, one or more JSON answers out.
//!
//! `init {dir}`, `events`, `start {spec}`, `pause {id}`, `cancel {id}`, `probe {url}`,
//! `variants {url, headers}`, `js {script}`, `stem {name}`, `private {path, text}`.
pub mod types;

use crate::core::{job::Engine, js, names, net, scan, segments};
use anyhow::{anyhow, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use types::{FoundFile, FoundMedia, JobSpec, LinkKind, LinkProbe, StreamVariant};

static ENGINE: OnceLock<Arc<Engine>> = OnceLock::new();

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
enum Ask {
    Init {
        dir: String,
    },
    Events,
    Start {
        spec: JobSpec,
    },
    Pause {
        id: String,
    },
    Cancel {
        id: String,
    },
    Probe {
        url: String,
    },
    Variants {
        url: String,
        #[serde(default)]
        headers: Vec<(String, String)>,
    },
    Js {
        script: String,
    },
    Stem {
        name: String,
    },
    Private {
        path: String,
        text: String,
    },
}

fn engine() -> Result<&'static Arc<Engine>> {
    ENGINE.get().ok_or_else(|| anyhow!("the saver is not started"))
}

fn online(url: &str) -> Result<()> {
    if net::allowed(url) {
        Ok(())
    } else {
        Err(anyhow!("offline"))
    }
}

/// Answers go to `out`: `{"ok": …}` or `{"error": …}`; for `events` one line for each change.
/// Work that takes time goes on in the saver's own threads.
///
/// A question that cannot be asked at all is answered with an error too: an `Err` would reach nobody, because the
/// app listens to the answers only.
pub fn call(question: &str, out: impl Fn(String) + Send + Sync + 'static) -> Result<()> {
    let out = Arc::new(out);
    let answers = out.clone();
    if let Err(e) = answer_to(question, move |s| answers(s)) {
        out(json!({ "error": format!("{e:#}") }).to_string());
    }
    Ok(())
}

fn answer_to(question: &str, out: impl Fn(String) + Send + Sync + 'static) -> Result<()> {
    let ask: Ask = serde_json::from_str(question)?;
    let answer = |r: Result<Value>| match r {
        Ok(v) => json!({ "ok": v }).to_string(),
        Err(e) => json!({ "error": format!("{e:#}") }).to_string(),
    };
    match ask {
        Ask::Init { dir } => {
            if ENGINE.get().is_none() {
                let e = Engine::new(PathBuf::from(dir))?;
                let _ = ENGINE.set(e);
            }
            out(answer(Ok(Value::Null)));
        }
        Ask::Events => {
            engine()?.set_sink(Arc::new(move |e| {
                if let Ok(s) = serde_json::to_string(&e) {
                    out(s);
                }
            }));
        }
        Ask::Start { spec } => {
            for p in &spec.parts {
                online(&p.url)?;
            }
            engine()?.start(spec);
            out(answer(Ok(Value::Null)));
        }
        Ask::Pause { id } => {
            engine()?.pause(&id);
            out(answer(Ok(Value::Null)));
        }
        Ask::Cancel { id } => {
            engine()?.cancel(&id);
            out(answer(Ok(Value::Null)));
        }
        Ask::Probe { url } => {
            online(&url)?;
            engine()?.runtime().spawn(async move {
                let r = scan::probe(&url)
                    .await
                    .and_then(|p| Ok(serde_json::to_value(said(p))?));
                out(answer(r));
            });
        }
        Ask::Variants { url, headers } => {
            online(&url)?;
            engine()?.runtime().spawn(async move {
                let r = segments::variants(&url, &headers).await.and_then(|v| {
                    let v: Vec<StreamVariant> = v
                        .into_iter()
                        .map(|v| StreamVariant {
                            url: v.url,
                            bandwidth: v.bandwidth,
                            width: v.width,
                            height: v.height,
                            codecs: v.codecs,
                            audio_url: v.audio_url,
                        })
                        .collect();
                    Ok(serde_json::to_value(v)?)
                });
                out(answer(r));
            });
        }
        Ask::Js { script } => {
            engine()?
                .runtime()
                .spawn_blocking(move || out(answer(js::eval(&script).map(Value::from))));
        }
        Ask::Private { path, text } => {
            out(answer(private(&PathBuf::from(path), &text).map(|()| Value::Null)));
        }
        Ask::Stem { name } => out(answer(Ok(Value::from(names::sanitize_stem(&name))))),
    }
    Ok(())
}

/// Writes a file that only its owner can read, whole or not at all. For sign-ins.
fn private(path: &Path, text: &str) -> Result<()> {
    use std::io::Write;
    let tmp = path.with_extension("new");
    let _ = std::fs::remove_file(&tmp);
    let mut how = std::fs::OpenOptions::new();
    how.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut how, 0o600);
    let mut f = how.open(&tmp)?;
    f.write_all(text.as_bytes())?;
    f.sync_all()?;
    drop(f);
    std::fs::rename(&tmp, path)?;
    Ok(())
}

fn said(p: scan::Probe) -> LinkProbe {
    LinkProbe {
        final_url: p.final_url,
        kind: match p.kind {
            scan::LinkKind::File => LinkKind::File,
            scan::LinkKind::Stream => LinkKind::Stream,
            scan::LinkKind::Page => LinkKind::Page,
        },
        status: p.status,
        mime: p.mime,
        size: p.size,
        file_name: p.file_name,
        title: p.title,
        description: p.description,
        site_name: p.site_name,
        thumbnail: p.thumbnail,
        video_page: p.video_page,
        media: p
            .media
            .into_iter()
            .map(|m| FoundMedia {
                url: m.url,
                kind: match m.kind {
                    scan::MediaKind::Video => "video",
                    scan::MediaKind::Audio => "audio",
                    scan::MediaKind::Stream => "stream",
                }
                .into(),
                mime: m.mime,
            })
            .collect(),
        images: p.images,
        files: p
            .files
            .into_iter()
            .map(|f| FoundFile {
                url: f.url,
                name: f.name,
                ext: f.ext,
            })
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;
    use std::time::Duration;

    #[test]
    fn questions_get_json_answers() {
        let dir = tempfile::tempdir().unwrap();
        let ask = |q: Value| -> Value {
            let (tx, rx) = mpsc::channel();
            let tx = std::sync::Mutex::new(tx);
            call(&q.to_string(), move |s| {
                let _ = tx.lock().unwrap().send(s);
            })
            .unwrap();
            serde_json::from_str(&rx.recv_timeout(Duration::from_secs(20)).unwrap()).unwrap()
        };
        assert_eq!(ask(json!({"op": "init", "dir": dir.path()})), json!({"ok": null}));
        assert_eq!(
            ask(json!({"op": "js", "script": "console.log(6*7)"})),
            json!({"ok": "42\n"})
        );
        assert_eq!(ask(json!({"op": "stem", "name": "a:b?"})), json!({"ok": "a-b"}));
        let f = dir.path().join("cookies.txt");
        for text in ["one", "two"] {
            assert_eq!(
                ask(json!({"op": "private", "path": f, "text": text})),
                json!({"ok": null})
            );
            assert_eq!(std::fs::read_to_string(&f).unwrap(), text);
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(std::fs::metadata(&f).unwrap().permissions().mode() & 0o777, 0o600);
        }
        assert!(ask(json!({"op": "nothing"}))["error"].is_string());
    }
}
