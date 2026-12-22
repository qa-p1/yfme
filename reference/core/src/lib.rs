//! Proof of the core of yfme, tested: the log that every device shares, pairing, syncing, and moving
//! files of any size. The app's `core` crate starts from this code.
pub mod files;
pub mod log;
pub mod node;
pub mod pair;

#[derive(Debug, thiserror::Error)]
pub enum CoreError {
    #[error("not allowed: {0}")]
    Refused(&'static str),
    #[error("wrong code")]
    WrongCode,
    #[error("a piece arrived damaged")]
    Damaged,
    #[error("no device here has it")]
    Missing,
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

pub(crate) fn link<E: std::fmt::Display>(e: E) -> CoreError {
    CoreError::Link(e.to_string())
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
