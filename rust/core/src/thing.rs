//! What is in the chat, and the words both languages use for it. JSON names are in snake_case; the
//! fixtures in `test/fixtures` are read by Dart and Rust, so the two sides cannot drift apart.
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{BTreeMap, BTreeSet};

pub const KINDS: &[&str] = &[
    "text", "link", "reel", "video", "photo", "file", "folder", "voice", "sound", "note", "list", "drawing",
    "scan", "contact", "place", "event", "code", "sum", "clip",
];

/// A kind this version does not know, from a newer yfme, shows as a file.
pub fn known_kind(kind: &str) -> &str {
    if KINDS.contains(&kind) {
        kind
    } else {
        "file"
    }
}

fn yes(b: &bool) -> bool {
    !b
}

/// Something about to be put in the chat.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Drop {
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    /// A device, when it is only for that one.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub to: Option<String>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub files: Vec<DropFile>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub collections: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub remind: Option<Remind>,
    #[serde(skip_serializing_if = "yes")]
    pub hidden: bool,
    /// Milliseconds after which it goes by itself.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub until: Option<u64>,
    /// When it happened, for things brought in from elsewhere. Else now.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub at: Option<u64>,
    /// Other fields as they are: `link`, `facts`, `place` and so on.
    #[serde(skip_serializing_if = "Map::is_empty")]
    pub more: Map<String, Value>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct DropFile {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub path: Option<String>,
    /// An Android `content://` address. The app hands its bytes over in pieces.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub uri: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(skip_serializing_if = "yes")]
    pub folder: bool,
    /// The file may be moved instead of copied: it was made for yfme.
    #[serde(skip_serializing_if = "yes")]
    pub take: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub role: Option<String>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Remind {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub at: Option<u64>,
    /// `day`, `weekdays`, `week`, `month`, `year`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub every: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub place: Option<Place>,
    /// A device: waits until the person sits down at it.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub on: Option<String>,
    pub text: String,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Place {
    pub lat: f64,
    pub lon: f64,
    pub metres: u32,
    pub name: String,
    #[serde(skip_serializing_if = "yes")]
    pub leaving: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Rule {
    pub id: String,
    pub when: Map<String, Value>,
    pub then: Vec<Map<String, Value>>,
    pub on: bool,
}

/// One file of a thing.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct FileRef {
    /// `main`, `thumb`, `sound`, `page`, `part`.
    pub role: String,
    pub name: String,
    pub root: String,
    pub size: u64,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub mime: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub w: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub h: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ms: Option<u64>,
    #[serde(skip_serializing_if = "yes")]
    pub tree: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub count: Option<u64>,
    /// The size of everything in a folder. `size` is the size of its list.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub all: Option<u64>,
    /// Sealed under the chat's key: a hidden thing's file.
    #[serde(skip_serializing_if = "yes")]
    pub sealed: bool,
}

/// How much of a thing one device has. The field `on/<device>`.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct On {
    pub files: u64,
    pub bytes: u64,
    pub all: bool,
}

/// A thing as the screens get it.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Thing {
    pub id: String,
    pub kind: String,
    pub at: u64,
    pub by: String,
    pub f: BTreeMap<String, Value>,
    /// How many devices have all of it.
    pub devices: u32,
    /// How much of it is on this device, 0 to 1.
    pub here: f64,
}

impl Thing {
    pub fn text(&self, field: &str) -> &str {
        self.f.get(field).and_then(Value::as_str).unwrap_or("")
    }
    pub fn files(&self) -> Vec<FileRef> {
        files_of(self.f.get("files"))
    }
    pub fn main(&self) -> Option<FileRef> {
        self.files().into_iter().find(|f| f.role == "main")
    }
    pub fn yes(&self, field: &str) -> bool {
        truthy(self.f.get(field))
    }
    /// The name a person would call it by.
    pub fn name(&self) -> String {
        name_of(&self.f)
    }
    pub fn collections(&self) -> BTreeSet<String> {
        self.f
            .iter()
            .filter(|(k, v)| k.starts_with("in/") && truthy(Some(v)))
            .map(|(k, _)| k[3..].to_string())
            .collect()
    }
}

pub fn truthy(v: Option<&Value>) -> bool {
    match v {
        None | Some(Value::Null) | Some(Value::Bool(false)) => false,
        Some(Value::Number(n)) => n.as_f64() != Some(0.0),
        Some(Value::String(s)) => !s.is_empty(),
        _ => true,
    }
}

pub fn files_of(v: Option<&Value>) -> Vec<FileRef> {
    v.and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default()
}

pub fn name_of(f: &BTreeMap<String, Value>) -> String {
    let s = |k: &str| f.get(k).and_then(Value::as_str).unwrap_or("").trim();
    if !s("title").is_empty() {
        return s("title").to_string();
    }
    if let Some(x) = files_of(f.get("files")).into_iter().find(|x| x.role == "main") {
        if !x.name.is_empty() {
            return x.name;
        }
    }
    let t = if s("text").is_empty() {
        s("note")
    } else {
        s("text")
    };
    if !t.is_empty() {
        let first = t.lines().next().unwrap_or("");
        return first.chars().take(120).collect();
    }
    f.get("link")
        .and_then(|l| l.get("host"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string()
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Page {
    pub things: Vec<Thing>,
    /// Hand this back to get what is older. `null` at the end.
    pub before: Option<String>,
}

/// What to show, in lists and in search.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Query {
    #[serde(skip_serializing_if = "BTreeSet::is_empty")]
    pub kinds: BTreeSet<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub collection: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tag: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub from: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub since: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub until: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pinned: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub opened: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub host: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ext: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fact: Option<String>,
    /// Only things with words that were read or heard.
    #[serde(skip_serializing_if = "yes")]
    pub words: bool,
    #[serde(skip_serializing_if = "yes")]
    pub hidden: bool,
    #[serde(skip_serializing_if = "yes")]
    pub removed: bool,
    /// Copies are not things in the library. The chat asks for them with this.
    #[serde(skip_serializing_if = "yes")]
    pub clips: bool,
    /// `new` (or empty), `old`, `size`, `name`.
    #[serde(skip_serializing_if = "String::is_empty")]
    pub sort: String,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Found {
    pub words: Vec<Hit>,
    pub meaning: Vec<Hit>,
    pub understood: Query,
    /// The words that were looked for, without what became a filter.
    pub text: String,
    pub ms: u64,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Hit {
    pub thing: Thing,
    pub field: String,
    pub before: String,
    #[serde(rename = "match")]
    pub matched: String,
    pub after: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ms: Option<u64>,
}

/// The type of a file from its name. What the bytes say is asked only for what is played or shown.
pub fn mime_of(name: &str) -> &'static str {
    match ext_of(name).as_str() {
        "jpg" | "jpeg" => "image/jpeg",
        "png" => "image/png",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "heic" | "heif" => "image/heic",
        "avif" => "image/avif",
        "bmp" => "image/bmp",
        "tif" | "tiff" => "image/tiff",
        "svg" => "image/svg+xml",
        "mp4" | "m4v" => "video/mp4",
        "mov" => "video/quicktime",
        "webm" => "video/webm",
        "mkv" => "video/x-matroska",
        "avi" => "video/x-msvideo",
        "3gp" => "video/3gpp",
        "ts" | "mts" => "video/mp2t",
        "mp3" => "audio/mpeg",
        "m4a" | "aac" => "audio/mp4",
        "wav" => "audio/wav",
        "flac" => "audio/flac",
        "ogg" | "oga" | "opus" => "audio/ogg",
        "pdf" => "application/pdf",
        "txt" | "md" | "log" => "text/plain",
        "csv" => "text/csv",
        "html" | "htm" => "text/html",
        "json" => "application/json",
        "zip" => "application/zip",
        "doc" | "docx" => "application/msword",
        "xls" | "xlsx" => "application/vnd.ms-excel",
        "ppt" | "pptx" => "application/vnd.ms-powerpoint",
        "vcf" => "text/vcard",
        "ics" => "text/calendar",
        "apk" => "application/vnd.android.package-archive",
        _ => "application/octet-stream",
    }
}

pub fn ext_of(name: &str) -> String {
    match name.rsplit_once('.') {
        Some((stem, e)) if !stem.is_empty() && e.len() <= 8 => e.to_lowercase(),
        _ => String::new(),
    }
}

/// The kind of thing one file becomes.
pub fn kind_of_file(name: &str) -> &'static str {
    let m = mime_of(name);
    match m.split('/').next().unwrap_or("") {
        "image" if m != "image/svg+xml" => "photo",
        "video" => "video",
        "audio" => "sound",
        _ if m == "text/vcard" => "contact",
        _ => "file",
    }
}

/// A line that is only a link.
pub fn only_link(text: &str) -> Option<String> {
    let t = text.trim();
    if t.contains(char::is_whitespace) || t.len() > 4096 {
        return None;
    }
    let l = t.to_lowercase();
    let host = |s: &str| {
        let h = s.split(['/', '?', '#']).next().unwrap_or("");
        let h = h.rsplit('@').next().unwrap_or("").split(':').next().unwrap_or("");
        h.contains('.') && !h.starts_with('.') && !h.ends_with('.') && h.len() > 3
    };
    if let Some(rest) = l.strip_prefix("https://").or_else(|| l.strip_prefix("http://")) {
        return host(rest).then(|| t.to_string());
    }
    if l.starts_with("www.") && host(&l) {
        return Some(format!("https://{t}"));
    }
    None
}

/// The first link in a text, as when an app shares "Look at this https://…".
pub fn first_link(text: &str) -> Option<String> {
    text.split(|c: char| c.is_whitespace() || "<>\"'".contains(c))
        .filter(|w| w.contains("://"))
        .map(|w| {
            w.trim_start_matches(['(', '[', '{'])
                .trim_end_matches(['.', ',', ';', ':', '!', '?', ')', ']', '}'])
        })
        .find_map(only_link)
}

/// The site of a link, without `www.`.
pub fn host_of(url: &str) -> String {
    let rest = url.split_once("://").map(|x| x.1).unwrap_or(url);
    let h = rest.split(['/', '?', '#']).next().unwrap_or("");
    let h = h.rsplit('@').next().unwrap_or("").split(':').next().unwrap_or("");
    let h = h.to_lowercase();
    h.strip_prefix("www.").map(str::to_string).unwrap_or(h)
}

/// Where short videos come from. Their links show as a reel before they are saved.
pub fn is_reel(url: &str) -> bool {
    let u = url.to_lowercase();
    let h = host_of(&u);
    let on = |s: &str| h == s || h.ends_with(&format!(".{s}"));
    (on("instagram.com") && ["/reel/", "/reels/", "/p/", "/tv/"].iter().any(|p| u.contains(p)))
        || (on("tiktok.com") && (u.contains("/video/") || h.starts_with("v") || u.contains("/t/")))
        || (on("youtube.com") && u.contains("/shorts/"))
        || (on("facebook.com") && u.contains("/reel"))
        || on("fb.watch")
}

/// Looks like code: worth a fixed-width face and a copy button.
pub fn looks_like_code(text: &str) -> bool {
    let t = text.trim();
    if t.is_empty() || t.len() > 20_000 {
        return false;
    }
    let first = t.split_whitespace().next().unwrap_or("");
    let shell = [
        "git",
        "npm",
        "npx",
        "yarn",
        "pnpm",
        "cargo",
        "docker",
        "kubectl",
        "sudo",
        "apt",
        "brew",
        "pip",
        "pip3",
        "curl",
        "wget",
        "ssh",
        "scp",
        "adb",
        "flutter",
        "dart",
        "systemctl",
        "chmod",
        "chown",
        "mkdir",
        "rm",
        "pacman",
        "yay",
        "winget",
        "choco",
    ];
    if !t.contains('\n') && shell.contains(&first) && t.contains(' ') && !t.ends_with('.') {
        return true;
    }
    if !t.contains('\n') {
        return false;
    }
    let marks = t
        .lines()
        .filter(|l| {
            let l = l.trim_end();
            l.ends_with('{')
                || l.ends_with(';')
                || l.ends_with("};")
                || l.trim_start().starts_with("def ")
                || l.trim_start().starts_with("import ")
                || l.trim_start().starts_with("fn ")
                || l.trim_start().starts_with("</")
                || l.contains(" => ")
        })
        .count();
    marks * 3 >= t.lines().filter(|l| !l.trim().is_empty()).count()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn links_and_kinds_are_recognised() {
        assert_eq!(
            only_link(" https://walks.example/cabin ").unwrap(),
            "https://walks.example/cabin"
        );
        assert_eq!(
            only_link("www.walks.example").unwrap(),
            "https://www.walks.example"
        );
        for no in [
            "hello",
            "see https://a.example/x now",
            "https://localhost",
            "javascript:alert(1)",
            "https://",
        ] {
            assert_eq!(only_link(no), None, "{no}");
        }
        assert_eq!(
            first_link("Look at this (https://a.example/x?y=1).").unwrap(),
            "https://a.example/x?y=1"
        );
        assert_eq!(host_of("https://user@www.Walks.example:8080/x"), "walks.example");
        assert!(is_reel("https://www.instagram.com/reel/abc/"));
        assert!(is_reel("https://youtube.com/shorts/abc"));
        assert!(!is_reel("https://notinstagram.com/reel/abc/"));
        assert_eq!(kind_of_file("IMG_1.HEIC"), "photo");
        assert_eq!(kind_of_file("Final cut v7.mov"), "video");
        assert_eq!(kind_of_file(".hidden"), "file");
        assert_eq!(known_kind("hologram"), "file");
    }

    #[test]
    fn code_is_code_and_talk_is_not() {
        assert!(looks_like_code("git stash pop"));
        assert!(looks_like_code("fn main() {\n    println!(\"hi\");\n}"));
        assert!(!looks_like_code("Git is hard."));
        assert!(!looks_like_code("Buy milk\nCall Sam; he has the keys"));
    }
}
