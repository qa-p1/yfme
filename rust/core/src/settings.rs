//! Settings. Those of one device are in `settings.json` in its folder. Those that all devices share are in
//! the log as `set:<name>`.
use crate::log::Log;
use crate::Result;
use serde_json::{json, Map, Value};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// Names that belong to the chat and not to one device.
const SHARED: &[&str] = &[
    "clip_skip_secrets",
    "clip_ignore",
    "clip_days",
    "clip_lines",
    "bring_back_old",
    "lock_after",
    "week_start",
    "rates",
    "backup_seen",
    "codes_after",
    "places",
    "old_devices",
];

/// What each setting is until the person changes it.
fn first(name: &str) -> Value {
    match name {
        "look" => json!("system"),
        "text_size" => json!(1.0),
        "haptics" | "save_video" | "words" | "away" | "clip_watch" | "clip_skip_secrets" | "clip_lines"
        | "bring_back_old" | "big_on_wifi" | "pause_low_battery" | "background" | "blur"
        | "save_captions" | "tray_hint" => json!(true),
        "speech" | "meaning" | "picture" | "lock" | "start_with_system" | "codes_to_pc" | "bubble"
        | "set_up" | "sound_only" => json!(false),
        "big_from" => json!(50u64 * 1024 * 1024),
        "low_battery" => json!(20),
        "video_size" => json!("1080"),
        "clip_days" => json!(30),
        "clip_ignore" | "watched" | "albums" | "searches" | "first_done" | "places" | "old_devices" => {
            json!([])
        }
        "plugins" => json!({}),
        "lock_after" => json!(60),
        "codes_after" => json!(60),
        "relay" => json!(""),
        "keep" => json!({}),
        "shortcuts" => json!({ "picker": "Ctrl+Shift+V", "popup": "Ctrl+Shift+Y", "shot": "Ctrl+Shift+S" }),
        _ => Value::Null,
    }
}

pub struct Settings {
    file: PathBuf,
    here: Mutex<Map<String, Value>>,
}

impl Settings {
    pub fn open(dir: &Path) -> Settings {
        let file = dir.join("settings.json");
        let here = std::fs::read(&file)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        Settings {
            file,
            here: Mutex::new(here),
        }
    }

    pub fn get(&self, log: &Log, name: &str) -> Value {
        let v = if SHARED.contains(&name) {
            log.shared(name).ok().flatten()
        } else {
            crate::held(&self.here).get(name).cloned()
        };
        v.unwrap_or_else(|| first(name))
    }

    pub fn on(&self, log: &Log, name: &str) -> bool {
        self.get(log, name).as_bool().unwrap_or(false)
    }

    pub fn set(&self, log: &Log, name: &str, value: Value) -> Result<()> {
        if SHARED.contains(&name) {
            log.set(&format!("set:{name}"), "v", value)?;
            return Ok(());
        }
        let bytes = {
            let mut m = crate::held(&self.here);
            m.insert(name.to_string(), value);
            serde_json::to_vec_pretty(&*m)?
        };
        crate::seal::write_private(&self.file, &bytes)
    }

    /// All of them, for the screens.
    pub fn all(&self, log: &Log) -> Map<String, Value> {
        const NAMES: &[&str] = &[
            "look",
            "maps",
            "text_size",
            "haptics",
            "save_video",
            "words",
            "speech",
            "ear",
            "meaning",
            "picture",
            "lock",
            "away",
            "relay",
            "clip_watch",
            "bring_back_old",
            "big_on_wifi",
            "pause_low_battery",
            "background",
            "blur",
            "tray_hint",
            "start_with_system",
            "codes_to_pc",
            "bubble",
            "set_up",
            "big_from",
            "low_battery",
            "video_size",
            "sound_only",
            "save_captions",
            "clip_days",
            "clip_ignore",
            "clip_skip_secrets",
            "clip_lines",
            "watched",
            "albums",
            "searches",
            "first_done",
            "lock_after",
            "keep",
            "shortcuts",
            "codes_after",
            "week_start",
            "places",
            "old_devices",
            "plugins",
            "backup_seen",
            "rates",
        ];
        let mut out: Map<String, Value> = NAMES.iter().map(|n| (n.to_string(), self.get(log, n))).collect();
        for (k, v) in crate::held(&self.here).iter() {
            out.entry(k.clone()).or_insert_with(|| v.clone());
        }
        out
    }
}
