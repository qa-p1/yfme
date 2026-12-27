//! The core of yfme, one per device: the log that every device shares, pairing, syncing, files of any
//! size, search and everything the screens ask for.
pub mod api;
pub mod backup;
pub mod bring;
pub mod clip;
pub mod commands;
pub mod copy;
pub mod engine;
pub mod facts;
pub mod files;
pub mod folder;
pub mod gift;
pub mod hidden;
pub mod image_tools;
pub mod jobs;
pub mod keep;
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub mod local;
pub mod lock;
pub mod log;
pub mod mend;
pub mod moves;
pub mod near;
pub mod node;
pub mod page;
pub mod pair;
pub mod pdf_tools;
pub mod place;
pub mod plugins;
pub mod query;
pub mod remind;
pub mod rules;
pub mod seal;
pub mod serve;
pub mod settings;
pub mod sums;
pub mod take_out;
pub mod thing;
pub mod time;
pub mod tools;
pub mod versions;
pub mod watch;
pub mod web;

/// The version of what devices say to each other. A device with another one says "Update yfme".
pub const PROTOCOL: u32 = 1;
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, thiserror::Error)]
pub enum CoreError {
    #[error("not allowed: {0}")]
    Refused(&'static str),
    #[error("wrong code")]
    WrongCode,
    #[error("the code is too old")]
    OldCode,
    #[error("that code is not from yfme")]
    NotOurs,
    #[error("a piece arrived damaged")]
    Damaged,
    #[error("the file was moved or changed")]
    Changed,
    #[error("no device here has it")]
    Missing,
    #[error("no other device has a copy")]
    NoCopy,
    #[error("this device was removed")]
    Gone,
    #[error("hidden things are locked")]
    Locked,
    #[error("wrong password")]
    WrongPassword,
    #[error("the model is not here yet")]
    NoModel,
    #[error("not possible here: {0}")]
    NotSupported(&'static str),
    #[error("link: {0}")]
    Link(String),
    #[error(transparent)]
    Db(#[from] rusqlite::Error),
    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error(transparent)]
    Json(#[from] serde_json::Error),
}

pub type Result<T> = std::result::Result<T, CoreError>;

impl CoreError {
    /// The code the screens know. Their words are in `lib/core/failure.dart`.
    pub fn code(&self) -> &'static str {
        use std::io::ErrorKind as K;
        match self {
            CoreError::Refused(_) => "refused",
            CoreError::WrongCode => "wrong_code",
            CoreError::OldCode => "old_code",
            CoreError::NotOurs => "not_ours",
            CoreError::Damaged => "damaged",
            CoreError::Changed => "changed",
            CoreError::Missing => "not_found",
            CoreError::NoCopy => "no_copy",
            CoreError::Gone => "gone",
            CoreError::Locked => "locked",
            CoreError::WrongPassword => "wrong_password",
            CoreError::NoModel => "no_model",
            CoreError::NotSupported(_) => "not_supported",
            CoreError::Link(_) => "no_link",
            CoreError::Io(e) => match e.kind() {
                K::StorageFull | K::QuotaExceeded | K::FileTooLarge => "disk_full",
                K::PermissionDenied | K::ReadOnlyFilesystem => "no_permission",
                K::NotFound => "not_found",
                K::NotConnected => "no_disk",
                _ => "unknown",
            },
            CoreError::Db(rusqlite::Error::SqliteFailure(e, _))
                if e.code == rusqlite::ErrorCode::DiskFull =>
            {
                "disk_full"
            }
            CoreError::Db(_) | CoreError::Json(_) => "unknown",
        }
    }
    /// A short word that says more than the code, never a name or a path.
    pub fn why(&self) -> &str {
        match self {
            CoreError::Refused(w) | CoreError::NotSupported(w) => w,
            _ => "",
        }
    }
}

pub(crate) fn link<E: std::fmt::Display>(e: E) -> CoreError {
    CoreError::Link(e.to_string())
}

/// A lock that a panic elsewhere cannot poison for good.
pub(crate) fn held<T>(m: &std::sync::Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

pub fn unhex(s: &str) -> Option<Vec<u8>> {
    if !s.len().is_multiple_of(2) || !s.is_ascii() {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).ok())
        .collect()
}
