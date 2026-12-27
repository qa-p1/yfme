//! What a person can do and what a screen can ask, as the JSON that comes from Dart. The names stand in
//! `docs/architecture.md`, and each has a fixture in `test/fixtures`.
use crate::clip::Copied;
use crate::keep::Keep;
use crate::moves::Around;
use crate::near::Heard;
use crate::pdf_tools::Words;
use crate::thing::{Drop, DropFile, Query, Rule};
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
    /// A phone's app read its clipboard and hands it over.
    #[serde(rename = "clip.take")]
    ClipTake { copied: Copied },
    /// One of several was pasted by an app that does it itself.
    #[serde(rename = "clip.next")]
    ClipNext,
    /// Sets the shortcuts over other apps. Gives those that did not work, and why.
    #[serde(rename = "clip.keys")]
    ClipKeys,
    #[serde(rename = "remind.done")]
    RemindDone { thing: String },
    #[serde(rename = "remind.later")]
    RemindLater { thing: String, at: u64 },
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
    #[serde(rename = "backup.set")]
    BackupSet {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        nightly: Option<bool>,
        /// The recovery words were written down.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        written: Option<bool>,
        /// Where the same backup is now. A folder without it changes nothing.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        folder: Option<String>,
    },
    #[serde(rename = "backup.restore")]
    BackupRestore {
        folder: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        password: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        words: Option<String>,
        /// The folder is the one where this phone keeps its copy: its files stay there.
        #[serde(default, skip_serializing_if = "std::ops::Not::not")]
        here: bool,
        /// The copy goes on in it, as on an iPhone.
        #[serde(default, skip_serializing_if = "std::ops::Not::not")]
        stays: bool,
        /// Whether this is the device that wrote it. Said by the person, where nobody else can know.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        same: Option<bool>,
    },
    /// A device on the list is this one, from before it was installed again.
    #[serde(rename = "device.same")]
    DeviceSame { id: String },
    /// The copy that stays when yfme is deleted. `copy.rs` says what each means.
    #[serde(rename = "copy.on")]
    CopyOn {
        folder: String,
        #[serde(default)]
        files: bool,
        #[serde(default)]
        sees: bool,
        #[serde(default)]
        beside: bool,
        #[serde(default, skip_serializing_if = "std::ops::Not::not")]
        inside: bool,
    },
    #[serde(rename = "copy.off")]
    CopyOff,
    /// The app goes to the back: what is not copied yet is copied now.
    #[serde(rename = "copy.now")]
    CopyNow {
        /// The person asked for it, so it is done also when nothing is new.
        #[serde(default, skip_serializing_if = "std::ops::Not::not")]
        again: bool,
    },
    #[serde(rename = "bring")]
    Bring { path: String },
    #[serde(rename = "bring.undo")]
    BringUndo { batch: String },
    #[serde(rename = "take_out")]
    TakeOut {
        to: String,
        #[serde(default)]
        hidden: bool,
    },
    /// Stops a backup, an import or a taking out.
    #[serde(rename = "long.stop")]
    LongStop,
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
    /// A part of a video or a sound is playing here: work that needs the processor waits.
    #[serde(rename = "playing")]
    Playing { on: bool },
    /// The person does something here now.
    #[serde(rename = "using")]
    Using,
    /// The system's own reader found these words on a picture.
    #[serde(rename = "read")]
    ReadLines { thing: String, lines: Vec<Words> },
    /// Pictures out of a video, one every few seconds, for finding it by what it shows.
    #[serde(rename = "frames")]
    Frames { thing: String, paths: Vec<String> },
    /// Small pictures and sounds that the app made for a thing.
    #[serde(rename = "attach")]
    Attach { thing: String, files: Vec<DropFile> },
    /// Saves what is behind a link that is no video.
    #[serde(rename = "page.save")]
    PageSave { thing: String, url: String },
    /// Keeps an edited file: as a new thing, or as a new version of the one it came from.
    #[serde(rename = "edit.keep")]
    EditKeep {
        thing: String,
        path: String,
        name: String,
        #[serde(default)]
        version: bool,
    },
    #[serde(rename = "print")]
    Print { thing: String },
    #[serde(rename = "plugin.add")]
    PluginAdd { path: String },
    #[serde(rename = "plugin.allow")]
    PluginAllow { id: String, permissions: Vec<String> },
    #[serde(rename = "plugin.on")]
    PluginOn {
        id: String,
        #[serde(default = "yes")]
        on: bool,
    },
    #[serde(rename = "plugin.remove")]
    PluginRemove { id: String },
    /// A key for a plugin, from the system's own safe. The core keeps it in memory only.
    #[serde(rename = "plugin.secret")]
    PluginSecret { id: String, name: String, value: String },
    #[serde(rename = "plugin.run")]
    PluginRun {
        id: String,
        button: String,
        thing: String,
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
