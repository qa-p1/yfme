//! What Dart can call: four functions, with JSON both ways.
use crate::frb_generated::StreamSink;

/// The version of the core, shown in About.
#[flutter_rust_bridge::frb(sync)]
pub fn version() -> String {
    yfme_core::VERSION.to_string()
}

/// Starts the core of this process, or joins the one that runs already. The first line that comes back is
/// `{"e":"started","port":…,"token":…,"state":…}` or `{"e":"failed","code":…}`; then one line for each change.
pub fn start(config: String, sink: StreamSink<String>) -> Result<(), String> {
    yfme_core::api::start(&config, move |line| sink.add(line).is_ok())
}

/// One question to the core: `things`, `thing`, `find`, `ask`, `drop`, `run`.
pub async fn call(json: String) -> Result<String, String> {
    yfme_core::api::call(&json).await
}

/// One question to the part that saves from links. See `rust/saver/src/api`.
pub fn saver_call(json: String, sink: StreamSink<String>) -> Result<(), String> {
    yfme_saver::api::call(&json, move |line| {
        let _ = sink.add(line);
    })
    .map_err(|e| format!("{e:#}"))
}

/// Stops the core after everything on its way to the disk is written.
pub fn stop() {
    yfme_core::api::stop();
}
