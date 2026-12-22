//! Download jobs: run the parts, report progress, join and place the file.

use super::names::{sanitize_stem, unique_path};
use super::net::NetError;
use super::progress::Ctl;
use super::{http_dl, mp4mux, segments, ts};
use crate::api::types::{JobEvent, JobSpec, JobState, PartKind, PartSpec};
use crate::core::lock;
use anyhow::{anyhow, Result};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::Semaphore;
use tokio_util::sync::CancellationToken;

pub type Sink = Arc<dyn Fn(JobEvent) + Send + Sync>;

const STOP_NONE: u8 = 0;
const STOP_PAUSE: u8 = 1;
const STOP_CANCEL: u8 = 2;

struct Handle {
    cancel: CancellationToken,
    stop: Arc<AtomicU8>,
}

pub struct Engine {
    data_dir: PathBuf,
    rt: tokio::runtime::Runtime,
    jobs: Mutex<HashMap<String, Handle>>,
    sink: Mutex<Option<Sink>>,
    slots: Arc<Semaphore>,
}

impl Engine {
    pub fn new(data_dir: PathBuf) -> Result<Arc<Self>> {
        std::fs::create_dir_all(data_dir.join("jobs"))?;
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(4)
            .enable_all()
            .thread_name("yfme")
            .build()?;
        Ok(Arc::new(Self {
            data_dir,
            rt,
            jobs: Mutex::default(),
            sink: Mutex::default(),
            slots: Arc::new(Semaphore::new(3)),
        }))
    }

    pub fn runtime(&self) -> &tokio::runtime::Runtime {
        &self.rt
    }

    pub fn set_sink(&self, sink: Sink) {
        *lock(&self.sink) = Some(sink);
    }

    fn emit(&self, e: JobEvent) {
        if let Some(s) = lock(&self.sink).clone() {
            s(e);
        }
    }

    fn work_dir(&self, id: &str) -> PathBuf {
        let safe: String = id
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
            .collect();
        self.data_dir.join("jobs").join(safe)
    }

    pub fn start(self: &Arc<Self>, spec: JobSpec) {
        let mut jobs = lock(&self.jobs);
        if jobs.contains_key(&spec.id) {
            return;
        }
        let cancel = CancellationToken::new();
        let stop = Arc::new(AtomicU8::new(STOP_NONE));
        jobs.insert(
            spec.id.clone(),
            Handle {
                cancel: cancel.clone(),
                stop: stop.clone(),
            },
        );
        drop(jobs);
        let me = self.clone();
        self.emit(event(&spec.id, JobState::Queued, 0, 0, 0));
        self.rt.spawn(async move {
            let id = spec.id.clone();
            let permit = tokio::select! {
                p = me.slots.clone().acquire_owned() => p.ok(),
                _ = cancel.cancelled() => None,
            };
            let outcome = match permit {
                Some(_permit) => me.run(&spec, &cancel).await,
                None => Err(anyhow!(NetError::Stopped)),
            };
            lock(&me.jobs).remove(&id);
            match outcome {
                Ok(Made { path, sound }) => {
                    let _ = std::fs::remove_dir_all(me.work_dir(&id));
                    let size = std::fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
                    let mut e = event(&id, JobState::Done, size, size, 0);
                    e.path = Some(path.display().to_string());
                    e.sound = sound.map(|p| p.display().to_string());
                    me.emit(e);
                }
                Err(err) => match stop.load(Ordering::SeqCst) {
                    STOP_PAUSE => me.emit(event(&id, JobState::Paused, 0, 0, 0)),
                    STOP_CANCEL => {
                        let _ = std::fs::remove_dir_all(me.work_dir(&id));
                        me.emit(event(&id, JobState::Cancelled, 0, 0, 0));
                    }
                    _ => {
                        let mut e = event(&id, JobState::Failed, 0, 0, 0);
                        e.error_kind = Some(error_kind(&err).to_string());
                        e.error = Some(format!("{err:#}"));
                        me.emit(e);
                    }
                },
            }
        });
    }

    pub fn pause(&self, id: &str) {
        self.stop_job(id, STOP_PAUSE);
    }

    pub fn cancel(&self, id: &str) {
        if !self.stop_job(id, STOP_CANCEL) {
            // Not running (paused or failed): just clear its leftovers.
            let _ = std::fs::remove_dir_all(self.work_dir(id));
        }
    }

    fn stop_job(&self, id: &str, how: u8) -> bool {
        if let Some(h) = lock(&self.jobs).get(id) {
            h.stop.store(how, Ordering::SeqCst);
            h.cancel.cancel();
            true
        } else {
            false
        }
    }

    async fn run(self: &Arc<Self>, spec: &JobSpec, cancel: &CancellationToken) -> Result<Made> {
        let work = self.work_dir(&spec.id);
        std::fs::create_dir_all(&work)?;
        let ctls: Vec<Ctl> = spec
            .parts
            .iter()
            .map(|_| Ctl {
                cancel: cancel.child_token(),
                counter: Default::default(),
            })
            .collect();

        let reporter = {
            let me = self.clone();
            let id = spec.id.clone();
            let ctls = ctls.clone();
            let stop = cancel.child_token();
            let handle = tokio::spawn({
                let stop = stop.clone();
                async move {
                    let mut last = sum(&ctls).0;
                    let mut speed = 0f64;
                    let tick = 0.4f64;
                    loop {
                        tokio::select! {
                            _ = stop.cancelled() => break,
                            _ = tokio::time::sleep(Duration::from_millis(400)) => {}
                        }
                        let (done, total) = sum(&ctls);
                        let inst = done.saturating_sub(last) as f64 / tick;
                        speed = if speed == 0.0 {
                            inst
                        } else {
                            speed * 0.7 + inst * 0.3
                        };
                        last = done;
                        me.emit(event(&id, JobState::Running, done, total, speed as u64));
                    }
                }
            });
            (handle, stop)
        };

        let mut futs = Vec::new();
        for (i, (part, ctl)) in spec.parts.iter().zip(ctls.iter()).enumerate() {
            let dest = work.join(format!("part{i}"));
            futs.push(run_part(part.clone(), dest, ctl.clone()));
        }
        let results = futures::future::join_all(futs).await;
        reporter.1.cancel();
        let _ = reporter.0.await;
        let mut stopped = None;
        for r in results {
            if let Err(e) = r {
                // A real failure wins over the "stopped" echo from sibling parts.
                if matches!(e.downcast_ref::<NetError>(), Some(NetError::Stopped)) {
                    stopped.get_or_insert(e);
                } else {
                    for c in &ctls {
                        c.cancel.cancel();
                    }
                    return Err(e);
                }
            }
        }
        if let Some(e) = stopped {
            return Err(e);
        }
        if cancel.is_cancelled() {
            return Err(anyhow!(NetError::Stopped));
        }

        let (done, total) = sum(&ctls);
        self.emit(event(&spec.id, JobState::Merging, done, total, 0));
        let spec2 = spec.clone();
        let work2 = work.clone();
        tokio::task::spawn_blocking(move || finalize(&spec2, &work2)).await?
    }
}

fn sum(ctls: &[Ctl]) -> (u64, u64) {
    ctls.iter()
        .fold((0, 0), |(d, t), c| (d + c.counter.done(), t + c.counter.total()))
}

fn event(id: &str, state: JobState, done: u64, total: u64, speed: u64) -> JobEvent {
    JobEvent {
        id: id.to_string(),
        state,
        done,
        total,
        speed,
        path: None,
        sound: None,
        error: None,
        error_kind: None,
    }
}

pub fn error_kind(e: &anyhow::Error) -> &'static str {
    if let Some(n) = e.downcast_ref::<NetError>() {
        return match n {
            NetError::Expired(_) => "expired",
            NetError::Status(_) => "http",
            NetError::Changed => "expired",
            NetError::Stopped => "stopped",
        };
    }
    if e.downcast_ref::<mp4mux::NotFragmented>().is_some() {
        return "merge";
    }
    if let Some(io) = e.downcast_ref::<std::io::Error>() {
        return match io.kind() {
            std::io::ErrorKind::StorageFull | std::io::ErrorKind::QuotaExceeded => "disk",
            _ => "file",
        };
    }
    let s = format!("{e:#}").to_ascii_lowercase();
    if s.contains("expired") {
        return "expired";
    }
    if s.contains("drm") || s.contains("protected") {
        return "protected";
    }
    "network"
}

async fn run_part(part: PartSpec, dest: PathBuf, ctl: Ctl) -> Result<()> {
    match part.kind {
        PartKind::Http => http_dl::download(&part.url, &part.headers, &dest, part.size_hint, &ctl).await,
        PartKind::Hls => {
            let plan = tokio::select! {
                _ = ctl.cancel.cancelled() => return Err(anyhow!(NetError::Stopped)),
                p = segments::load_plan(&part.url, &part.headers) => p?,
            };
            segments::download(&plan, &part.headers, &dest, &ctl).await
        }
        PartKind::Segments => {
            let plan = segments::plan_from_urls(part.init_url.clone(), part.segment_urls.clone());
            segments::download(&plan, &part.headers, &dest, &ctl).await
        }
    }
}

fn move_file(src: &Path, dst: &Path) -> Result<()> {
    if std::fs::rename(src, dst).is_ok() {
        return Ok(());
    }
    // Different volumes (app storage -> Downloads): copy under a temporary name, then swap.
    let tmp = PathBuf::from(format!("{}.part", dst.display()));
    std::fs::copy(src, &tmp)?;
    std::fs::rename(&tmp, dst)?;
    let _ = std::fs::remove_file(src);
    Ok(())
}

const MP4ISH: &[&str] = &["mp4", "m4a", "m4v", "mov"];

/// What a job leaves behind.
#[derive(Debug, Clone, PartialEq)]
struct Made {
    path: PathBuf,
    /// The sound on its own, when it could not be joined to the picture.
    sound: Option<PathBuf>,
}

/// Puts transport streams and bare AAC into MP4, all on the same clock. Gives each part's file, and what it
/// is called when it had to stay as it came.
fn repack(parts: Vec<PathBuf>) -> Result<Vec<(PathBuf, Option<&'static str>)>> {
    let sorts: Vec<_> = parts.iter().map(|p| ts::sort_of(p)).collect();
    let mut firsts = vec![];
    for (p, s) in parts.iter().zip(&sorts) {
        if s.is_some() {
            firsts.push(ts::first_time(p).unwrap_or(None).unwrap_or(0));
        }
    }
    let base = firsts.iter().copied().min().unwrap_or(0);
    // Clocks that are far apart have nothing to do with each other: each starts at its own zero.
    let same = firsts.iter().all(|f| f - base < 900_000);
    let mut firsts = firsts.into_iter();
    let mut out = vec![];
    for (p, s) in parts.into_iter().zip(sorts) {
        let Some(s) = s else {
            out.push((p, None));
            continue;
        };
        let own = firsts.next().unwrap_or(0);
        let mp4 = p.with_extension("mp4");
        match ts::to_mp4(&p, &mp4, if same { base } else { own }) {
            Ok(()) => out.push((mp4, None)),
            Err(e) if e.downcast_ref::<ts::CannotRepack>().is_some() => {
                let _ = std::fs::remove_file(&mp4);
                let ext = match s {
                    ts::Sort::Transport => "ts",
                    ts::Sort::Aac => "aac",
                };
                out.push((p, Some(ext)));
            }
            Err(e) => return Err(e),
        }
    }
    Ok(out)
}

fn finalize(spec: &JobSpec, work: &Path) -> Result<Made> {
    let dir = PathBuf::from(&spec.dir);
    std::fs::create_dir_all(&dir)?;
    let stem = sanitize_stem(&spec.stem);
    let parts = repack(
        (0..spec.parts.len())
            .map(|i| work.join(format!("part{i}")))
            .collect(),
    )?;
    let Some((first, first_ext)) = parts.first().cloned() else {
        return Err(anyhow!("nothing was asked for"));
    };
    if parts.len() >= 2 && spec.mux {
        let merged = work.join("merged");
        let refs: Vec<&Path> = parts.iter().map(|p| p.0.as_path()).collect();
        let joined = if parts.iter().any(|p| p.1.is_some()) {
            Err(anyhow!(mp4mux::NotFragmented))
        } else {
            mp4mux::merge(&refs, &merged)
        };
        match joined {
            Ok(()) => {
                let out = unique_path(&dir, &stem, &spec.ext);
                move_file(&merged, &out)?;
                return Ok(Made {
                    path: out,
                    sound: None,
                });
            }
            Err(e) if e.downcast_ref::<mp4mux::NotFragmented>().is_some() => {
                // Joining these would need re-encoding tools: both are kept, side by side.
                let out = unique_path(&dir, &stem, first_ext.unwrap_or(&spec.parts[0].ext));
                move_file(&first, &out)?;
                let mut sound = None;
                if let Some((p, ext)) = parts.get(1) {
                    let to = unique_path(
                        &dir,
                        &format!("{stem} (sound)"),
                        ext.unwrap_or(&spec.parts[1].ext),
                    );
                    move_file(p, &to)?;
                    sound = Some(to);
                }
                return Ok(Made { path: out, sound });
            }
            Err(e) => return Err(e),
        }
    }
    let mut src = first;
    let ext = first_ext.unwrap_or(&spec.ext);
    if MP4ISH.contains(&ext) && mp4mux::is_fragmented(&src) {
        let clean = work.join("clean");
        if mp4mux::merge(&[src.as_path()], &clean).is_ok() {
            src = clean;
        }
    }
    let out = unique_path(&dir, &stem, ext);
    move_file(&src, &out)?;
    Ok(Made {
        path: out,
        sound: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::testserver::{serve_routes, Behavior};
    use std::sync::mpsc;

    #[test]
    fn downloads_and_merges_a_two_part_job() {
        let engine = Engine::new(tempfile::tempdir().unwrap().keep()).unwrap();
        let out_dir = tempfile::tempdir().unwrap();
        let v = crate::core::mp4mux::tests::synth(1, 90000, 4, 10, 3000, 1);
        let a = crate::core::mp4mux::tests::synth(1, 48000, 4, 10, 1024, 0xa0);
        let (srv, tx_rx) = engine.runtime().block_on(async {
            let mut r = HashMap::new();
            r.insert("/v".to_string(), (v, "video/mp4".to_string()));
            r.insert("/a".to_string(), (a, "audio/mp4".to_string()));
            (
                serve_routes(r, Behavior::default()).await,
                mpsc::channel::<JobEvent>(),
            )
        });
        let (tx, rx) = tx_rx;
        let tx = Mutex::new(tx);
        engine.set_sink(Arc::new(move |e| {
            let _ = tx.lock().unwrap().send(e);
        }));
        let part = |u: &str, ext: &str| PartSpec {
            kind: PartKind::Http,
            url: srv.url(u),
            headers: vec![],
            size_hint: None,
            ext: ext.into(),
            init_url: None,
            segment_urls: vec![],
        };
        engine.start(JobSpec {
            id: "j1".into(),
            dir: out_dir.path().display().to_string(),
            stem: "Harbour: at dawn?".into(),
            ext: "mp4".into(),
            parts: vec![part("/v", "mp4"), part("/a", "m4a")],
            mux: true,
        });
        let mut last = None;
        while let Ok(e) = rx.recv_timeout(Duration::from_secs(20)) {
            let terminal = matches!(e.state, JobState::Done | JobState::Failed | JobState::Cancelled);
            last = Some(e);
            if terminal {
                break;
            }
        }
        let last = last.unwrap();
        assert_eq!(last.state, JobState::Done, "{:?}", last.error);
        let path = PathBuf::from(last.path.unwrap());
        assert_eq!(
            path.file_name().unwrap().to_str().unwrap(),
            "Harbour- at dawn.mp4"
        );
        assert!(mp4mux::is_fragmented(&path));
        assert!(!engine.work_dir("j1").exists());
    }
}
