//! Data shared with the Flutter side, as JSON in snake_case.
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PartKind {
    /// One URL, fetched with several connections.
    Http,
    /// An HLS playlist URL.
    Hls,
    /// A list of fragment URLs, concatenated in order.
    Segments,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PartSpec {
    pub kind: PartKind,
    pub url: String,
    #[serde(default)]
    pub headers: Vec<(String, String)>,
    pub size_hint: Option<u64>,
    pub ext: String,
    pub init_url: Option<String>,
    #[serde(default)]
    pub segment_urls: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct JobSpec {
    pub id: String,
    pub dir: String,
    pub stem: String,
    pub ext: String,
    pub parts: Vec<PartSpec>,
    #[serde(default)]
    /// Join the parts (video + audio) into one file.
    pub mux: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JobState {
    Queued,
    Running,
    Paused,
    Merging,
    Done,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct JobEvent {
    pub id: String,
    pub state: JobState,
    pub done: u64,
    pub total: u64,
    pub speed: u64,
    pub path: Option<String>,
    /// The sound beside `path`, when the two could not be joined without re-encoding.
    pub sound: Option<String>,
    pub error: Option<String>,
    pub error_kind: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LinkKind {
    File,
    Stream,
    Page,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FoundMedia {
    pub url: String,
    /// "video", "audio" or "stream"
    pub kind: String,
    pub mime: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FoundFile {
    pub url: String,
    pub name: String,
    pub ext: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LinkProbe {
    pub final_url: String,
    pub kind: LinkKind,
    pub status: u16,
    pub mime: Option<String>,
    pub size: Option<u64>,
    pub file_name: Option<String>,
    pub title: Option<String>,
    pub description: Option<String>,
    pub site_name: Option<String>,
    pub thumbnail: Option<String>,
    /// The page says of itself that it is about one video.
    pub video_page: bool,
    pub media: Vec<FoundMedia>,
    pub images: Vec<String>,
    pub files: Vec<FoundFile>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StreamVariant {
    pub url: String,
    pub bandwidth: u64,
    pub width: Option<u64>,
    pub height: Option<u64>,
    pub codecs: Option<String>,
    pub audio_url: Option<String>,
}
