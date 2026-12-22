//! What a person can do and what a screen can ask, as the JSON that comes from Dart. The names stand in
//! `docs/architecture.md`, and each has a fixture in `test/fixtures`.
use crate::keep::Keep;
use crate::moves::Around;
use crate::near::Heard;
use crate::thing::{Drop, Query, Rule};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

fn yes() -> bool {
    true
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "t")]
pub enum Command {
    #[serde(rename = "set")]
    Set {
        thing: String,
        field: String,
        value: Value,
    },
    /// Several fields of one thing at once, as when a note is written.
    #[serde(rename = "put")]
    Put {
        thing: String,
        fields: Map<String, Value>,
    },
    #[serde(rename = "remove")]
    Remove { ids: Vec<String> },
    #[serde(rename = "back")]
    Back { ids: Vec<String> },
    #[serde(rename = "empty")]
    Empty,
    #[serde(rename = "hide")]
    Hide { ids: Vec<String> },
    #[serde(rename = "show")]
    Show { ids: Vec<String> },
    #[serde(rename = "get")]
    Get {
        thing: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        path: Option<String>,
    },
    #[serde(rename = "let_go")]
    LetGo { thing: String },
    #[serde(rename = "free")]
    Free,
    #[serde(rename = "move.pause")]
    MovePause {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        id: Option<String>,
        #[serde(default = "yes")]
        paused: bool,
    },
    #[serde(rename = "move.retry")]
    MoveRetry { id: String },
    #[serde(rename = "move.anyway")]
    MoveAnyway { id: String },
    #[serde(rename = "pair.show")]
    PairShow,
    #[serde(rename = "pair.hide")]
    PairHide,
    #[serde(rename = "pair.join")]
    PairJoin { link: String },
    #[serde(rename = "pair.code")]
    PairCode { device: String, code: String },
    #[serde(rename = "pair.answer")]
    PairAnswer { together: bool },
    #[serde(rename = "device.rename")]
    DeviceRename { id: String, name: String },
    #[serde(rename = "device.remove")]
    DeviceRemove { id: String },
    #[serde(rename = "device.home")]
    DeviceHome {
        id: String,
        #[serde(default = "yes")]
        on: bool,
    },
    #[serde(rename = "device.keep")]
    DeviceKeep { id: String, keep: Keep },
    #[serde(rename = "device.wants")]
    DeviceWants { id: String, what: String, on: bool },
    #[serde(rename = "do")]
    DoOn { device: String, what: Value },
    #[serde(rename = "coll.put")]
    CollPut {
        #[serde(default)]
        id: String,
        #[serde(default)]
        fields: Map<String, Value>,
    },
    #[serde(rename = "coll.remove")]
    CollRemove { id: String },
    #[serde(rename = "rule.put")]
    RulePut { rule: Rule },
    #[serde(rename = "rule.remove")]
    RuleRemove { id: String },
    #[serde(rename = "version.back")]
    VersionBack { thing: String, version: String },
    #[serde(rename = "clip.copy")]
    ClipCopy {
        id: String,
        #[serde(default)]
        plain: bool,
    },
    /// The next pastes give these, one after the other.
    #[serde(rename = "clip.order")]
    ClipOrder { ids: Vec<String> },
    /// Puts it on the clipboard and into the app that was in front before.
    #[serde(rename = "clip.paste")]
    ClipPaste {
        id: String,
        #[serde(default)]
        plain: bool,
    },
    #[serde(rename = "lock.pin")]
    LockPin { pin: String },
    #[serde(rename = "lock.open")]
    LockOpen {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        pin: Option<String>,
        /// The key from the system's safe, after a fingerprint or a face.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        key: Option<String>,
    },
    #[serde(rename = "lock.close")]
    LockClose,
    #[serde(rename = "backup.run")]
    BackupRun {
        folder: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        password: Option<String>,
    },
    #[serde(rename = "gift.start")]
    GiftStart {
        thing: String,
        #[serde(default)]
        far: bool,
    },
    #[serde(rename = "gift.stop")]
    GiftStop,
    /// Takes in what a friend's link holds.
    #[serde(rename = "gift.take")]
    GiftTake { link: String },
    #[serde(rename = "job.on")]
    JobOn {
        job: String,
        #[serde(default = "yes")]
        on: bool,
    },
    #[serde(rename = "setting")]
    Setting { name: String, value: Value },
    #[serde(rename = "saved")]
    Saved { thing: String, result: Value },
    #[serde(rename = "near")]
    Near { list: Vec<Heard> },
    #[serde(rename = "around")]
    Around(Around),
    #[serde(rename = "resume")]
    Resume,
    #[serde(rename = "pause")]
    Pause,
    #[serde(rename = "quit")]
    Quit,
}

/// One line from Dart.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "q", rename_all = "snake_case")]
pub enum Call {
    Things {
        #[serde(default)]
        query: Query,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        before: Option<String>,
        #[serde(default = "sixty")]
        limit: usize,
    },
    Thing {
        id: String,
    },
    Find {
        text: String,
        #[serde(default)]
        query: Query,
        #[serde(default = "sixty")]
        limit: usize,
    },
    /// `name` says what, `args` with what. The answers are listed in `docs/architecture.md`.
    Ask {
        name: String,
        #[serde(default)]
        args: Map<String, Value>,
    },
    Drop {
        drop: Drop,
    },
    Run {
        command: Command,
    },
}

fn sixty() -> usize {
    60
}
