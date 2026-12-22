//! The one core of this process, and the JSON that goes to it and comes back.
use crate::commands::Call;
use crate::engine::{Config, Engine};
use crate::{held, CoreError, Result};
use serde_json::{json, Value};
use std::sync::{Arc, Mutex, OnceLock};
use tokio::runtime::Runtime;

static CORE: Mutex<Option<Engine>> = Mutex::new(None);
/// Held while a core starts, so that two starts at the same moment give one.
static STARTING: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

/// The core has threads of its own, so nothing on a screen ever waits for it.
pub fn runtime() -> Result<&'static Runtime> {
    static RT: OnceLock<Option<Runtime>> = OnceLock::new();
    RT.get_or_init(|| {
        let n = std::thread::available_parallelism()
            .map(|n| n.get())
            .unwrap_or(4)
            .clamp(2, 4);
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(n)
            .thread_name("yfme")
            .enable_all()
            .build()
            .ok()
    })
    .as_ref()
    .ok_or(CoreError::NotSupported("threads"))
}

pub fn error_json(e: &CoreError) -> String {
    json!({ "code": e.code(), "why": e.why() }).to_string()
}

pub fn running() -> Option<Engine> {
    held(&CORE).clone()
}

/// Starts the core, or joins the one that runs. `out` gets the first line `started`, then one line for each
/// change, until it gives false.
pub fn start(
    config: &str,
    out: impl Fn(String) -> bool + Send + Sync + 'static,
) -> std::result::Result<(), String> {
    let out: Arc<dyn Fn(String) -> bool + Send + Sync> = Arc::new(out);
    let config: Config = serde_json::from_str(config).map_err(|_| "config".to_string())?;
    let rt = runtime().map_err(|e| error_json(&e))?;
    rt.spawn(async move {
        let _one = STARTING.lock().await;
        let core = match running() {
            Some(c) => Ok(c),
            None => Engine::start(config)
                .await
                .inspect(|c| *held(&CORE) = Some(c.clone())),
        };
        match core {
            Ok(c) => c.listen(out),
            Err(e) => {
                log::error!("core: did not start: {}", e.code());
                let mut v: Value = json!({ "e": "failed" });
                v["code"] = json!(e.code());
                v["why"] = json!(e.why());
                out(v.to_string());
            }
        }
    });
    Ok(())
}

pub async fn call(json: &str) -> std::result::Result<String, String> {
    let core = running().ok_or_else(|| json!({ "code": "unknown", "why": "not started" }).to_string())?;
    let call: Call = serde_json::from_str(json)
        .map_err(|e| json!({ "code": "unknown", "why": e.to_string() }).to_string())?;
    let rt = runtime().map_err(|e| error_json(&e))?;
    let out = rt
        .spawn(async move { core.call(call).await })
        .await
        .map_err(|_| error_json(&CoreError::Damaged))?;
    out.map(|v| v.to_string()).map_err(|e| error_json(&e))
}

/// Stops after everything on its way to the disk is written.
pub fn stop() {
    let Some(core) = held(&CORE).take() else { return };
    if let Ok(rt) = runtime() {
        let (tx, rx) = std::sync::mpsc::channel();
        rt.spawn(async move {
            core.stop().await;
            let _ = tx.send(());
        });
        let _ = rx.recv_timeout(std::time::Duration::from_secs(5));
    }
}

/// Forgets a core that wiped itself, so that the next start begins anew.
pub fn forget() {
    *held(&CORE) = None;
}
