//! What the app asks the core. JSON goes both ways.

pub fn start(_config: &str, _out: impl Fn(String) -> bool + Send + Sync + 'static) -> Result<(), String> {
    Err("not yet".into())
}

pub async fn call(_json: &str) -> Result<String, String> {
    Err("not yet".into())
}

pub fn stop() {}
