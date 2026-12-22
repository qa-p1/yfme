//! The engine's surface for the Flutter app.

use super::types::*;
use crate::core::{self, job::Engine};
use crate::frb_generated::StreamSink;
use anyhow::{anyhow, Result};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

static ENGINE: OnceLock<Arc<Engine>> = OnceLock::new();

fn engine() -> Result<&'static Arc<Engine>> {
    ENGINE.get().ok_or_else(|| anyhow!("engine not started"))
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Start the engine; `data_dir` holds partial downloads and their state.
pub fn engine_init(data_dir: String) -> Result<()> {
    if ENGINE.get().is_none() {
        let e = Engine::new(PathBuf::from(data_dir))?;
        let _ = ENGINE.set(e);
    }
    Ok(())
}

/// Progress and state changes for every job.
pub fn engine_events(sink: StreamSink<JobEvent>) -> Result<()> {
    engine()?.set_sink(Arc::new(move |e| {
        let _ = sink.add(e);
    }));
    Ok(())
}

/// Start (or resume) a job. Resuming uses the same spec and id.
pub fn job_start(spec: JobSpec) -> Result<()> {
    engine()?.start(spec);
    Ok(())
}

pub fn job_pause(id: String) -> Result<()> {
    engine()?.pause(&id);
    Ok(())
}

pub fn job_cancel(id: String) -> Result<()> {
    engine()?.cancel(&id);
    Ok(())
}

async fn on_engine<T: Send + 'static>(f: impl std::future::Future<Output = Result<T>> + Send + 'static) -> Result<T> {
    engine()?.runtime().spawn(f).await?
}

/// Look at a link without help: file, stream, or page (with what it contains).
pub async fn link_probe(url: String) -> Result<LinkProbe> {
    on_engine(async move {
        let p = core::scan::probe(&url).await?;
        Ok(LinkProbe {
            final_url: p.final_url,
            kind: match p.kind {
                core::scan::LinkKind::File => LinkKind::File,
                core::scan::LinkKind::Stream => LinkKind::Stream,
                core::scan::LinkKind::Page => LinkKind::Page,
            },
            status: p.status,
            mime: p.mime,
            size: p.size,
            file_name: p.file_name,
            title: p.title,
            description: p.description,
            site_name: p.site_name,
            thumbnail: p.thumbnail,
            media: p
                .media
                .into_iter()
                .map(|m| FoundMedia {
                    url: m.url,
                    kind: match m.kind {
                        core::scan::MediaKind::Video => "video",
                        core::scan::MediaKind::Audio => "audio",
                        core::scan::MediaKind::Stream => "stream",
                    }
                    .into(),
                    mime: m.mime,
                })
                .collect(),
            images: p.images,
            files: p.files.into_iter().map(|f| FoundFile { url: f.url, name: f.name, ext: f.ext }).collect(),
        })
    })
    .await
}

/// Qualities offered by an HLS playlist (empty for a single-quality stream).
pub async fn stream_variants(url: String, headers: Vec<(String, String)>) -> Result<Vec<StreamVariant>> {
    on_engine(async move {
        Ok(core::segments::variants(&url, &headers)
            .await?
            .into_iter()
            .map(|v| StreamVariant { url: v.url, bandwidth: v.bandwidth, width: v.width, height: v.height, codecs: v.codecs, audio_url: v.audio_url })
            .collect())
    })
    .await
}

/// Run a script in the embedded JavaScript engine; returns what it printed.
pub async fn js_eval(script: String) -> Result<String> {
    let rt = engine()?.runtime();
    rt.spawn_blocking(move || core::js::eval(&script)).await?
}

#[flutter_rust_bridge::frb(sync)]
pub fn safe_file_stem(name: String) -> String {
    core::names::sanitize_stem(&name)
}
