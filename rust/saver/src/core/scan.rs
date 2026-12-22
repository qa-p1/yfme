//! First look at a link: is it a file, a stream, or a page? For pages, find
//! every video, audio track, image and file the page points to.

use super::names::{ext_for_mime, filename_from_disposition, filename_from_url, split_ext};
use super::net::page_client;
use anyhow::Result;
use futures::StreamExt;
use regex::Regex;
use scraper::{Html, Selector};
use std::collections::HashSet;
use std::sync::OnceLock;
use url::Url;

#[derive(Debug, Clone, PartialEq)]
pub enum LinkKind {
    /// A file served directly (video, song, document, archive...).
    File,
    /// An HLS playlist.
    Stream,
    /// An HTML page.
    Page,
}

#[derive(Debug, Clone, PartialEq)]
pub enum MediaKind {
    Video,
    Audio,
    Stream,
}

#[derive(Debug, Clone, PartialEq)]
pub struct FoundMedia {
    pub url: String,
    pub kind: MediaKind,
    pub mime: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct FoundFile {
    pub url: String,
    pub name: String,
    pub ext: String,
}

#[derive(Debug, Clone)]
pub struct Probe {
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
    pub video_page: bool,
    pub media: Vec<FoundMedia>,
    pub images: Vec<String>,
    pub files: Vec<FoundFile>,
}

const MEDIA_EXT: &[&str] = &[
    "mp4", "m4v", "webm", "mov", "mkv", "m3u8", "mp3", "m4a", "aac", "ogg", "oga", "opus", "wav", "flac",
];
const FILE_EXT: &[&str] = &[
    "pdf", "zip", "rar", "7z", "tar", "gz", "xz", "apk", "ipa", "dmg", "pkg", "exe", "msi", "deb", "rpm",
    "appimage", "epub", "mobi", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "txt", "iso", "torrent",
    "psd", "ai", "svg", "mp3", "flac", "wav", "m4a", "mp4", "mkv", "mov", "webm", "jpg", "jpeg", "png",
    "gif", "webp",
];

fn media_kind_for(url: &str, mime: Option<&str>) -> Option<MediaKind> {
    let m = mime.unwrap_or("").to_ascii_lowercase();
    if m.contains("mpegurl") {
        return Some(MediaKind::Stream);
    }
    if m.starts_with("video/") {
        return Some(MediaKind::Video);
    }
    if m.starts_with("audio/") {
        return Some(MediaKind::Audio);
    }
    let path = Url::parse(url)
        .ok()
        .map(|u| u.path().to_ascii_lowercase())
        .unwrap_or_default();
    let ext = path.rsplit('.').next().unwrap_or("");
    match ext {
        "m3u8" => Some(MediaKind::Stream),
        "mp4" | "m4v" | "webm" | "mov" | "mkv" => Some(MediaKind::Video),
        "mp3" | "m4a" | "aac" | "ogg" | "oga" | "opus" | "wav" | "flac" => Some(MediaKind::Audio),
        _ => None,
    }
}

fn is_html(mime: &str) -> bool {
    let m = mime.to_ascii_lowercase();
    m.starts_with("text/html") || m.starts_with("application/xhtml")
}

fn is_playlist_mime(mime: &str) -> bool {
    mime.to_ascii_lowercase().contains("mpegurl")
}

pub async fn probe(url: &str) -> Result<Probe> {
    let resp = page_client().get(url).send().await?;
    let status = resp.status().as_u16();
    let final_url = resp.url().to_string();
    let headers = resp.headers().clone();
    let mime = headers
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_string());
    let size = resp.content_length();
    let disposition = headers
        .get("content-disposition")
        .and_then(|v| v.to_str().ok())
        .and_then(filename_from_disposition);
    let attachment = headers
        .get("content-disposition")
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.trim_start().to_ascii_lowercase().starts_with("attachment"));

    let mime_s = mime.clone().unwrap_or_default();
    let path_is_m3u8 = Url::parse(&final_url)
        .map(|u| u.path().to_ascii_lowercase().ends_with(".m3u8"))
        .unwrap_or(false);
    let mut probe = Probe {
        final_url: final_url.clone(),
        kind: LinkKind::File,
        status,
        mime: mime.clone(),
        size,
        file_name: None,
        title: None,
        description: None,
        site_name: None,
        thumbnail: None,
        video_page: false,
        media: vec![],
        images: vec![],
        files: vec![],
    };

    if is_playlist_mime(&mime_s) || path_is_m3u8 {
        probe.kind = LinkKind::Stream;
        probe.size = None;
        return Ok(probe);
    }

    if is_html(&mime_s) && !attachment {
        probe.kind = LinkKind::Page;
        probe.size = None;
        let body = read_limited(resp, 4 << 20).await?;
        let html = String::from_utf8_lossy(&body).to_string();
        scan_html(&html, &final_url, &mut probe);
        return Ok(probe);
    }

    // A file. Name it from the header, the URL, or the MIME type.
    let base = Url::parse(&final_url)?;
    let mut name = disposition.unwrap_or_else(|| filename_from_url(&base));
    let (stem, ext) = split_ext(&name);
    if ext.is_empty() {
        if let Some(e) = ext_for_mime(&mime_s) {
            let stem = if stem.is_empty() {
                base.host_str().unwrap_or("download").to_string()
            } else {
                stem
            };
            name = format!("{stem}.{e}");
        }
    }
    if name.is_empty() {
        name = base.host_str().unwrap_or("download").to_string();
    }
    probe.file_name = Some(name);
    drop(resp);
    Ok(probe)
}

async fn read_limited(resp: reqwest::Response, limit: usize) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    let mut s = resp.bytes_stream();
    while let Some(chunk) = s.next().await {
        let chunk = chunk?;
        out.extend_from_slice(&chunk);
        if out.len() >= limit {
            break;
        }
    }
    Ok(out)
}

/// The elements that match. A selector that does not parse matches nothing.
fn all<'a>(doc: &'a Html, s: &str) -> Vec<scraper::ElementRef<'a>> {
    Selector::parse(s)
        .map(|s| doc.select(&s).collect())
        .unwrap_or_default()
}

fn abs(base: &Url, s: &str) -> Option<String> {
    let s = s.trim();
    if s.is_empty() || s.starts_with("data:") || s.starts_with("blob:") || s.starts_with("javascript:") {
        return None;
    }
    let u = base.join(&s.replace("&amp;", "&")).ok()?;
    matches!(u.scheme(), "http" | "https").then(|| u.to_string())
}

fn url_regex() -> Option<&'static Regex> {
    static R: OnceLock<Option<Regex>> = OnceLock::new();
    R.get_or_init(|| {
        Regex::new(r#"https?://[^\s"'<>()\\]*?\.(?:mp4|m4v|webm|mov|m3u8|mp3|m4a|aac|ogg|opus|flac|wav)(?:\?[^\s"'<>\\]*)?"#).ok()
    })
    .as_ref()
}

/// Fill `probe` with what the page links to.
pub fn scan_html(html: &str, page_url: &str, probe: &mut Probe) {
    let Ok(base) = Url::parse(page_url) else { return };
    let doc = Html::parse_document(html);
    let meta = |names: &[&str]| -> Option<String> {
        for n in names {
            for attr in ["property", "name", "itemprop"] {
                let s = format!("meta[{attr}=\"{n}\"]");
                if let Some(el) = all(&doc, &s).into_iter().next() {
                    if let Some(c) = el.value().attr("content") {
                        if !c.trim().is_empty() {
                            return Some(c.trim().to_string());
                        }
                    }
                }
            }
        }
        None
    };
    probe.title = meta(&["og:title", "twitter:title"]).or_else(|| {
        all(&doc, "title")
            .first()
            .map(|t| t.text().collect::<String>().trim().to_string())
            .filter(|t| !t.is_empty())
    });
    probe.description = meta(&["og:description", "description", "twitter:description"]);
    probe.site_name = meta(&["og:site_name", "application-name"]);
    probe.thumbnail = meta(&[
        "og:image:secure_url",
        "og:image",
        "twitter:image",
        "twitter:image:src",
    ])
    .and_then(|u| abs(&base, &u));

    probe.video_page = meta(&["og:type"]).is_some_and(|t| t.to_ascii_lowercase().starts_with("video"))
        || meta(&["og:video:secure_url", "og:video:url", "og:video"]).is_some()
        || meta(&["twitter:card"]).is_some_and(|t| t.eq_ignore_ascii_case("player"));

    let mut seen = HashSet::new();
    let mut push_media = |probe: &mut Probe, url: String, mime: Option<String>| {
        let Some(kind) = media_kind_for(&url, mime.as_deref()) else {
            return;
        };
        if seen.insert(url.clone()) {
            probe.media.push(FoundMedia { url, kind, mime });
        }
    };

    for key in [
        "og:video:secure_url",
        "og:video:url",
        "og:video",
        "twitter:player:stream",
        "og:audio:secure_url",
        "og:audio",
        "contentUrl",
    ] {
        let s = format!("meta[property=\"{key}\"], meta[name=\"{key}\"], meta[itemprop=\"{key}\"]");
        for el in all(&doc, &s) {
            if let Some(u) = el.value().attr("content").and_then(|c| abs(&base, c)) {
                let ty = meta(&[&format!("{key}:type"), "og:video:type"]);
                push_media(probe, u, ty);
            }
        }
    }
    for el in all(
        &doc,
        "video[src], audio[src], source[src], video source, audio source",
    ) {
        if let Some(u) = el.value().attr("src").and_then(|s| abs(&base, s)) {
            let ty = el
                .value()
                .attr("type")
                .map(str::to_string)
                .or_else(|| match el.value().name() {
                    "audio" => Some("audio/*".to_string()),
                    "video" => Some("video/*".to_string()),
                    _ => None,
                });
            push_media(probe, u, ty);
        }
    }
    for el in all(&doc, "a[href]") {
        let Some(u) = el.value().attr("href").and_then(|s| abs(&base, s)) else {
            continue;
        };
        if media_kind_for(&u, None).is_some() {
            push_media(probe, u, None);
        }
    }
    // URLs buried in scripts and JSON (often with escaped slashes).
    let unescaped = html
        .replace("\\/", "/")
        .replace("\\u0026", "&")
        .replace("\\u002F", "/");
    for m in url_regex()
        .into_iter()
        .flat_map(|r| r.find_iter(&unescaped))
        .take(200)
    {
        let u = m.as_str().replace("&amp;", "&");
        if let Some(u) = abs(&base, &u) {
            push_media(probe, u, None);
        }
    }

    // Images worth saving: the share image, then large-looking <img>s.
    let mut seen_img = HashSet::new();
    if let Some(t) = &probe.thumbnail {
        seen_img.insert(t.clone());
        probe.images.push(t.clone());
    }
    for el in all(&doc, "img") {
        let v = el.value();
        let src = v.attr("src").or_else(|| v.attr("data-src")).or_else(|| {
            v.attr("srcset")
                .and_then(|s| s.split(',').next_back())
                .map(|s| s.trim().split(' ').next().unwrap_or(""))
        });
        let Some(u) = src.and_then(|s| abs(&base, s)) else {
            continue;
        };
        let low = u.to_ascii_lowercase();
        if low.ends_with(".svg")
            || low.contains("sprite")
            || low.contains("icon")
            || low.contains("logo")
            || low.contains("pixel")
            || low.contains("avatar")
        {
            continue;
        }
        let small = |a: Option<&str>| {
            a.and_then(|w| w.trim_end_matches("px").parse::<u32>().ok())
                .is_some_and(|w| w < 120)
        };
        if small(v.attr("width")) || small(v.attr("height")) {
            continue;
        }
        if seen_img.insert(u.clone()) {
            probe.images.push(u);
        }
        if probe.images.len() >= 80 {
            break;
        }
    }

    // Downloadable files the page links to.
    let mut seen_files = HashSet::new();
    for el in all(&doc, "a[href]") {
        let Some(u) = el.value().attr("href").and_then(|s| abs(&base, s)) else {
            continue;
        };
        let Ok(parsed) = Url::parse(&u) else { continue };
        let name = filename_from_url(&parsed);
        let (_, ext) = split_ext(&name);
        let has_download_attr = el.value().attr("download").is_some();
        if (FILE_EXT.contains(&ext.as_str()) || has_download_attr)
            && !MEDIA_EXT.contains(&ext.as_str())
            && seen_files.insert(u.clone())
        {
            let label = el
                .text()
                .collect::<String>()
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ");
            let name = if name.is_empty() { label } else { name };
            probe.files.push(FoundFile { url: u, name, ext });
            if probe.files.len() >= 60 {
                break;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::testserver::{serve_routes, Behavior};
    use std::collections::HashMap;

    fn empty(url: &str) -> Probe {
        Probe {
            final_url: url.into(),
            kind: LinkKind::Page,
            status: 200,
            mime: None,
            size: None,
            file_name: None,
            title: None,
            description: None,
            site_name: None,
            thumbnail: None,
            video_page: false,
            media: vec![],
            images: vec![],
            files: vec![],
        }
    }

    #[test]
    fn finds_everything_on_a_page() {
        let html = r#"<html><head><title> Plain title </title>
<meta property="og:title" content="Harbour at dawn">
<meta property="og:site_name" content="Tidewater">
<meta property="og:image" content="/img/cover.jpg">
<meta property="og:video" content="https://cdn.example/v/clip.mp4"><meta property="og:video:type" content="video/mp4">
</head><body>
<video><source src="/media/alt.webm" type="video/webm"></video>
<audio src="song.mp3"></audio>
<img src="/img/photo1.jpg" width="800"><img src="/img/icon-share.png"><img src="/img/tiny.png" width="16">
<a href="/docs/guide.pdf">Field guide</a><a href="https://x.example/pack.zip">Pack</a>
<script>var cfg = {"hls":"https:\/\/cdn.example\/live\/master.m3u8?t=1\u0026s=2"};</script>
</body></html>"#;
        let mut p = empty("https://site.example/watch/9");
        scan_html(html, "https://site.example/watch/9", &mut p);
        assert_eq!(p.title.as_deref(), Some("Harbour at dawn"));
        assert_eq!(p.site_name.as_deref(), Some("Tidewater"));
        assert!(p.video_page);
        let mut article = empty("https://site.example/news");
        scan_html(
            "<meta property='og:type' content='article'><p>Words</p><video src='/ad.mp4'></video>",
            "https://site.example/news",
            &mut article,
        );
        assert!(
            !article.video_page,
            "a video inside an article is not what the page is about"
        );
        assert_eq!(p.thumbnail.as_deref(), Some("https://site.example/img/cover.jpg"));
        let urls: Vec<_> = p.media.iter().map(|m| m.url.as_str()).collect();
        assert!(urls.contains(&"https://cdn.example/v/clip.mp4"));
        assert!(urls.contains(&"https://site.example/media/alt.webm"));
        assert!(urls.contains(&"https://site.example/watch/song.mp3"));
        assert!(
            urls.contains(&"https://cdn.example/live/master.m3u8?t=1&s=2"),
            "{urls:?}"
        );
        assert!(p.media.iter().any(|m| m.kind == MediaKind::Stream));
        assert!(p.media.iter().any(|m| m.kind == MediaKind::Audio));
        assert_eq!(
            p.images,
            vec![
                "https://site.example/img/cover.jpg",
                "https://site.example/img/photo1.jpg"
            ]
        );
        let files: Vec<_> = p.files.iter().map(|f| f.name.as_str()).collect();
        assert_eq!(files, vec!["guide.pdf", "pack.zip"]);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn probes_files_streams_and_pages() {
        let mut r = HashMap::new();
        r.insert(
            "/a/report".to_string(),
            (b"%PDF-1.7".to_vec(), "application/pdf".to_string()),
        );
        r.insert(
            "/s/index.m3u8".to_string(),
            (b"#EXTM3U\n".to_vec(), "application/vnd.apple.mpegurl".to_string()),
        );
        r.insert(
            "/p".to_string(),
            (
                b"<title>Hi</title><video src='/v.mp4'></video>".to_vec(),
                "text/html; charset=utf-8".to_string(),
            ),
        );
        let srv = serve_routes(r, Behavior::default()).await;

        let f = probe(&srv.url("/a/report")).await.unwrap();
        assert_eq!(f.kind, LinkKind::File);
        assert_eq!(f.file_name.as_deref(), Some("report.pdf"));
        assert_eq!(f.size, Some(8));

        let s = probe(&srv.url("/s/index.m3u8")).await.unwrap();
        assert_eq!(s.kind, LinkKind::Stream);

        let p = probe(&srv.url("/p")).await.unwrap();
        assert_eq!(p.kind, LinkKind::Page);
        assert_eq!(p.title.as_deref(), Some("Hi"));
        assert_eq!(p.media.len(), 1);
    }
}
