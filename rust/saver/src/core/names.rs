//! File naming: turn titles and URLs into safe, unique file names.

use std::path::{Path, PathBuf};

const RESERVED: [&str; 22] = [
    "CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
    "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
];

/// A file stem that is valid on Windows, macOS, Linux, Android and iOS.
pub fn sanitize_stem(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut last_space = false;
    for ch in input.chars() {
        let c = match ch {
            '/' | '\\' | '|' => '-',
            ':' => '-',
            '*' | '?' | '"' | '<' | '>' => ' ',
            c if c.is_control() => ' ',
            c => c,
        };
        if c.is_whitespace() {
            if !last_space && !out.is_empty() {
                out.push(' ');
            }
            last_space = true;
        } else {
            out.push(c);
            last_space = false;
        }
    }
    let mut s = out
        .trim()
        .trim_end_matches(['.', ' '])
        .trim_start_matches('.')
        .to_string();
    // Keep names comfortably below the 255-byte limit once an extension and " (99)" are added.
    if s.len() > 150 {
        let mut cut = 150;
        while !s.is_char_boundary(cut) {
            cut -= 1;
        }
        s.truncate(cut);
        s = s.trim_end_matches(['.', ' ', '-']).to_string();
    }
    if s.is_empty() {
        return "download".to_string();
    }
    let upper = s.to_ascii_uppercase();
    let base = upper.split('.').next().unwrap_or("");
    if RESERVED.contains(&base) {
        s.insert(0, '_');
    }
    s
}

/// `dir/stem.ext`, or `dir/stem (2).ext` and so on when the name is taken.
pub fn unique_path(dir: &Path, stem: &str, ext: &str) -> PathBuf {
    let ext = ext.trim_start_matches('.');
    let make = |n: u32| {
        let name = if n <= 1 {
            stem.to_string()
        } else {
            format!("{stem} ({n})")
        };
        if ext.is_empty() {
            dir.join(name)
        } else {
            dir.join(format!("{name}.{ext}"))
        }
    };
    let mut n = 1;
    loop {
        let p = make(n);
        let part = PathBuf::from(format!("{}.part", p.display()));
        if !p.exists() && !part.exists() {
            return p;
        }
        n += 1;
    }
}

/// File name from a `Content-Disposition` header, if any.
pub fn filename_from_disposition(value: &str) -> Option<String> {
    // RFC 5987: filename*=UTF-8''name%20here.pdf
    for part in value.split(';') {
        let part = part.trim();
        if let Some(rest) = part.strip_prefix("filename*=") {
            let rest = rest.trim_matches('"');
            let encoded = rest.splitn(3, '\'').nth(2).unwrap_or(rest);
            let decoded = percent_encoding::percent_decode_str(encoded)
                .decode_utf8_lossy()
                .to_string();
            if !decoded.is_empty() {
                return Some(decoded);
            }
        }
    }
    for part in value.split(';') {
        let part = part.trim();
        if let Some(rest) = part.strip_prefix("filename=") {
            let name = rest.trim().trim_matches('"').to_string();
            if !name.is_empty() {
                return Some(name);
            }
        }
    }
    None
}

/// Last path segment of a URL, percent-decoded (`""` when there is none).
pub fn filename_from_url(u: &url::Url) -> String {
    let seg = u.path_segments().and_then(|mut s| s.next_back()).unwrap_or("");
    percent_encoding::percent_decode_str(seg)
        .decode_utf8_lossy()
        .to_string()
}

/// Split `name.ext` into `(name, ext)`; extension is lowercase and at most 8 chars.
pub fn split_ext(name: &str) -> (String, String) {
    if let Some(i) = name.rfind('.') {
        let ext = &name[i + 1..];
        if i > 0 && !ext.is_empty() && ext.len() <= 8 && ext.chars().all(|c| c.is_ascii_alphanumeric()) {
            return (name[..i].to_string(), ext.to_ascii_lowercase());
        }
    }
    (name.to_string(), String::new())
}

/// A sensible extension for a MIME type.
pub fn ext_for_mime(mime: &str) -> Option<&'static str> {
    let m = mime.split(';').next().unwrap_or("").trim().to_ascii_lowercase();
    Some(match m.as_str() {
        "video/mp4" => "mp4",
        "video/webm" => "webm",
        "video/quicktime" => "mov",
        "video/x-matroska" => "mkv",
        "video/mp2t" => "ts",
        "audio/mpeg" | "audio/mp3" => "mp3",
        "audio/mp4" | "audio/x-m4a" | "audio/aac" => "m4a",
        "audio/ogg" => "ogg",
        "audio/opus" => "opus",
        "audio/wav" | "audio/x-wav" => "wav",
        "audio/flac" | "audio/x-flac" => "flac",
        "image/jpeg" => "jpg",
        "image/png" => "png",
        "image/gif" => "gif",
        "image/webp" => "webp",
        "image/avif" => "avif",
        "image/svg+xml" => "svg",
        "application/pdf" => "pdf",
        "application/zip" => "zip",
        "application/epub+zip" => "epub",
        "application/vnd.android.package-archive" => "apk",
        "application/x-apple-diskimage" => "dmg",
        "application/json" => "json",
        "text/plain" => "txt",
        "text/html" => "html",
        "text/csv" => "csv",
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_illegal_characters() {
        assert_eq!(sanitize_stem("a/b\\c:d*e?f\"g<h>i|j"), "a-b-c-d e f g h i-j");
        assert_eq!(sanitize_stem("  ...hidden. "), "hidden");
        assert_eq!(sanitize_stem("line\nbreak\ttab"), "line break tab");
    }

    #[test]
    fn handles_reserved_and_empty() {
        assert_eq!(sanitize_stem("CON"), "_CON");
        assert_eq!(sanitize_stem("con.txt"), "_con.txt");
        assert_eq!(sanitize_stem("???"), "download");
    }

    #[test]
    fn truncates_on_char_boundary() {
        let long = "é".repeat(200);
        let s = sanitize_stem(&long);
        assert!(s.len() <= 150);
        assert!(s.chars().all(|c| c == 'é'));
    }

    #[test]
    fn unique_paths_count_up() {
        let d = tempfile::tempdir().unwrap();
        let p1 = unique_path(d.path(), "clip", "mp4");
        assert!(p1.ends_with("clip.mp4"));
        std::fs::write(&p1, b"x").unwrap();
        let p2 = unique_path(d.path(), "clip", "mp4");
        assert!(p2.ends_with("clip (2).mp4"));
    }

    #[test]
    fn disposition_parsing() {
        assert_eq!(
            filename_from_disposition("attachment; filename=\"a b.pdf\"").as_deref(),
            Some("a b.pdf")
        );
        assert_eq!(
            filename_from_disposition("attachment; filename=x.pdf; filename*=UTF-8''r%C3%A9sum%C3%A9.pdf")
                .as_deref(),
            Some("résumé.pdf")
        );
        assert_eq!(filename_from_disposition("inline"), None);
    }

    #[test]
    fn url_names_and_ext() {
        let u = url::Url::parse("https://x.org/files/My%20Song.MP3?x=1").unwrap();
        assert_eq!(filename_from_url(&u), "My Song.MP3");
        assert_eq!(split_ext("My Song.MP3"), ("My Song".into(), "mp3".into()));
        assert_eq!(split_ext("noext"), ("noext".into(), "".into()));
        assert_eq!(split_ext("v1.2 final"), ("v1.2 final".into(), "".into()));
        assert_eq!(ext_for_mime("video/mp4; codecs=avc1"), Some("mp4"));
    }
}
