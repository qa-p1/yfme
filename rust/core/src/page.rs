//! A web page kept as clean text with its pictures, readable without a connection. Nothing of it is kept as
//! HTML: only blocks of words and pictures, so no script, form or tracker can come along.
use crate::engine::Engine;
use crate::image_tools;
use crate::thing::{host_of, FileRef};
use crate::{link, web, CoreError, Result};
use dom_smoothie::dom_query::{Document, NodeRef};
use dom_smoothie::{Config, Readability};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

/// A page larger than this is stopped.
pub const MOST: usize = 12 * 1024 * 1024;
const PICTURES: usize = 60;
const PICTURE: usize = 10 * 1024 * 1024;
const BLOCKS: usize = 5000;
const NAME: usize = 300;

/// One paragraph, picture and so on, as it is shown.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Block {
    /// `h`, `p`, `img`, `quote`, `list`, `code`, `table`, `line`.
    pub t: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub text: String,
    /// The size of a heading, 1 to 3.
    #[serde(skip_serializing_if = "is_zero")]
    pub level: u8,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub items: Vec<String>,
    /// A list with numbers.
    #[serde(skip_serializing_if = "is_false")]
    pub numbers: bool,
    /// Where parts of the text are bold (`b`), slanted (`i`), code (`c`) or a link (its address): from, to,
    /// counted in UTF-16 as Dart does.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub marks: Vec<(u32, u32, String)>,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub root: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub src: String,
    #[serde(skip_serializing_if = "is_no_size")]
    pub w: u32,
    #[serde(skip_serializing_if = "is_no_size")]
    pub h: u32,
}

fn is_zero(n: &u8) -> bool {
    *n == 0
}
fn is_no_size(n: &u32) -> bool {
    *n == 0
}
fn is_false(b: &bool) -> bool {
    !b
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Read {
    pub title: String,
    pub by: String,
    pub site: String,
    pub about: String,
    pub picture: String,
    /// `ltr`, or `rtl` for Arabic, Hebrew and the like.
    pub dir: String,
    pub blocks: Vec<Block>,
    pub words: usize,
}

/// Line breaks and control marks out, spaces made one, not longer than `most`.
fn tidy(s: &str, most: usize) -> String {
    let mut out = String::new();
    let mut gap = false;
    for c in s.chars() {
        if c.is_whitespace() {
            gap = !out.is_empty();
        } else if !c.is_control()
            && !matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}')
        {
            if gap {
                out.push(' ');
                gap = false;
            }
            out.push(c);
            if out.chars().count() >= most {
                break;
            }
        }
    }
    out
}

/// Only addresses of the web, whole ones.
fn address(base: &reqwest::Url, s: &str) -> Option<String> {
    let u = base.join(s.trim()).ok()?;
    matches!(u.scheme(), "http" | "https").then(|| u.to_string())
}

struct Words<'a> {
    base: &'a reqwest::Url,
    text: String,
    at: u32,
    marks: Vec<(u32, u32, String)>,
}

impl Words<'_> {
    fn push(&mut self, s: &str) {
        for c in s.chars() {
            let c = if c.is_whitespace() { ' ' } else { c };
            if c.is_control() || (c == ' ' && (self.text.is_empty() || self.text.ends_with([' ', '\n']))) {
                continue;
            }
            self.text.push(c);
            self.at += c.len_utf16() as u32;
        }
    }
    fn walk(&mut self, n: &NodeRef) {
        for c in n.children_it(false) {
            if c.is_text() {
                self.push(&c.text());
                continue;
            }
            let Some(name) = c.node_name() else { continue };
            let from = self.at;
            match &*name {
                "br" => {
                    if !self.text.is_empty() {
                        self.text.push('\n');
                        self.at += 1;
                    }
                    continue;
                }
                "script" | "style" | "form" | "button" | "input" | "select" | "textarea" | "iframe"
                | "object" | "svg" | "noscript" | "template" => continue,
                _ => self.walk(&c),
            }
            let mark = match &*name {
                "b" | "strong" => "b".to_string(),
                "i" | "em" | "cite" => "i".to_string(),
                "code" | "kbd" | "samp" => "c".to_string(),
                "a" => match c.attr("href").and_then(|h| address(self.base, &h)) {
                    Some(a) => a,
                    None => continue,
                },
                _ => continue,
            };
            if self.at > from {
                self.marks.push((from, self.at, mark));
            }
        }
    }
}

fn words(n: &NodeRef, base: &reqwest::Url) -> (String, Vec<(u32, u32, String)>) {
    let mut w = Words {
        base,
        text: String::new(),
        at: 0,
        marks: vec![],
    };
    w.walk(n);
    let text = w.text.trim_end().to_string();
    let end = text.encode_utf16().count() as u32;
    let marks = w
        .marks
        .into_iter()
        .map(|(a, b, m)| (a.min(end), b.min(end), m))
        .filter(|(a, b, _)| b > a)
        .collect();
    (text, marks)
}

fn holds_blocks(n: &NodeRef) -> bool {
    n.descendants_it().any(|d| {
        d.node_name().is_some_and(|x| {
            matches!(
                &*x,
                "p" | "div"
                    | "h1"
                    | "h2"
                    | "h3"
                    | "h4"
                    | "h5"
                    | "h6"
                    | "ul"
                    | "ol"
                    | "pre"
                    | "blockquote"
                    | "img"
                    | "picture"
                    | "figure"
                    | "table"
                    | "hr"
                    | "section"
                    | "article"
            )
        })
    })
}

fn picture(n: &NodeRef, base: &reqwest::Url) -> Option<Block> {
    // Pages that load pictures late keep the address elsewhere.
    let from_set = |s: &str| -> Option<String> {
        s.split(", ")
            .filter_map(|p| {
                let mut w = p.split_whitespace();
                let u = w.next()?;
                let size = w
                    .next()
                    .and_then(|x| x.trim_end_matches(['w', 'x']).parse::<f32>().ok())
                    .unwrap_or(1.0);
                Some((u.to_string(), size))
            })
            .filter(|x| x.1 <= 2000.0)
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .map(|x| x.0)
    };
    let get = |k: &str| {
        n.attr(k)
            .filter(|v| !v.trim().is_empty() && !v.starts_with("data:"))
    };
    let src = get("srcset")
        .or_else(|| get("data-srcset"))
        .and_then(|s| from_set(&s))
        .or_else(|| {
            ["data-src", "data-original", "data-lazy-src", "src"]
                .iter()
                .find_map(|k| get(k))
                .map(|s| s.to_string())
        })?;
    let src = address(base, &src)?;
    let small = ["width", "height"].iter().any(|k| {
        n.attr(k)
            .and_then(|v| v.trim_end_matches("px").parse::<f32>().ok())
            .is_some_and(|x| x < 40.0)
    });
    (!small).then(|| Block {
        t: "img".into(),
        src,
        text: tidy(&n.attr_or("alt", ""), NAME),
        ..Default::default()
    })
}

fn blocks(n: &NodeRef, base: &reqwest::Url, out: &mut Vec<Block>) {
    // Words that stand loose between blocks are gathered into a paragraph.
    let mut loose = Words {
        base,
        text: String::new(),
        at: 0,
        marks: vec![],
    };
    let flush = |w: &mut Words, out: &mut Vec<Block>| {
        let text = w.text.trim_end().to_string();
        if !text.is_empty() {
            out.push(Block {
                t: "p".into(),
                text,
                marks: std::mem::take(&mut w.marks),
                ..Default::default()
            });
        }
        (w.text, w.at) = (String::new(), 0);
        w.marks.clear();
    };
    for c in n.children_it(false) {
        if out.len() > BLOCKS {
            return;
        }
        if c.is_text() {
            loose.push(&c.text());
            continue;
        }
        let Some(name) = c.node_name() else { continue };
        let name = &*name;
        match name {
            "script" | "style" | "form" | "button" | "input" | "select" | "textarea" | "iframe"
            | "object" | "svg" | "noscript" | "template" | "nav" => {}
            "h1" | "h2" | "h3" | "h4" | "h5" | "h6" => {
                flush(&mut loose, out);
                let (text, marks) = words(&c, base);
                let level = (name.as_bytes()[1] - b'0').clamp(1, 3);
                if !text.is_empty() {
                    out.push(Block {
                        t: "h".into(),
                        text,
                        level,
                        marks,
                        ..Default::default()
                    });
                }
            }
            "p" | "summary" | "figcaption" | "dt" | "dd" if !holds_blocks(&c) => {
                flush(&mut loose, out);
                let (text, marks) = words(&c, base);
                if !text.is_empty() {
                    out.push(Block {
                        t: "p".into(),
                        text,
                        marks,
                        ..Default::default()
                    });
                }
            }
            "pre" => {
                flush(&mut loose, out);
                let text = c.text().trim_end().to_string();
                if !text.is_empty() {
                    out.push(Block {
                        t: "code".into(),
                        text,
                        ..Default::default()
                    });
                }
            }
            "blockquote" => {
                flush(&mut loose, out);
                let mut inner = vec![];
                blocks(&c, base, &mut inner);
                for mut b in inner {
                    if b.t == "p" {
                        b.t = "quote".into();
                    }
                    out.push(b);
                }
            }
            "ul" | "ol" => {
                flush(&mut loose, out);
                let (mut items, mut pics) = (vec![], vec![]);
                for li in c.children_it(false).filter(|x| x.has_name("li")) {
                    let (t, _) = words(&li, base);
                    if !t.is_empty() {
                        items.push(t);
                    }
                    pics.extend(
                        li.descendants_it()
                            .filter(|d| d.has_name("img"))
                            .filter_map(|i| picture(&i, base)),
                    );
                }
                if !items.is_empty() {
                    out.push(Block {
                        t: "list".into(),
                        items,
                        numbers: name == "ol",
                        ..Default::default()
                    });
                }
                out.extend(pics);
            }
            "table" => {
                flush(&mut loose, out);
                let rows: Vec<String> = c
                    .descendants_it()
                    .filter(|x| x.has_name("tr"))
                    .map(|r| {
                        r.children_it(false)
                            .filter(|x| x.has_name("td") || x.has_name("th"))
                            .map(|x| words(&x, base).0.replace(['\n', '\t'], " "))
                            .collect::<Vec<_>>()
                            .join("\t")
                    })
                    .filter(|r| !r.trim().is_empty())
                    .collect();
                if !rows.is_empty() {
                    out.push(Block {
                        t: "table".into(),
                        items: rows,
                        ..Default::default()
                    });
                }
            }
            "img" => {
                flush(&mut loose, out);
                out.extend(picture(&c, base));
            }
            "hr" => {
                flush(&mut loose, out);
                out.push(Block {
                    t: "line".into(),
                    ..Default::default()
                });
            }
            _ if holds_blocks(&c) => {
                flush(&mut loose, out);
                blocks(&c, base, out);
            }
            "p" | "div" | "section" | "article" | "li" | "figure" => {
                flush(&mut loose, out);
                let (text, marks) = words(&c, base);
                if !text.is_empty() {
                    out.push(Block {
                        t: "p".into(),
                        text,
                        marks,
                        ..Default::default()
                    });
                }
            }
            _ => {
                // A bold word or a link in the middle of a sentence.
                let from = loose.at;
                let mut w = Words {
                    base,
                    text: String::new(),
                    at: 0,
                    marks: vec![],
                };
                w.walk(&c);
                let gap = loose.text.ends_with(' ') || loose.text.is_empty();
                let lead = !gap && c.text().starts_with(char::is_whitespace);
                if lead {
                    loose.push(" ");
                }
                let from = from + lead as u32;
                for (a, b, m) in w.marks {
                    loose.marks.push((from + a, from + b, m));
                }
                let end = w.at;
                loose.text.push_str(&w.text);
                loose.at += end;
                let own = match name {
                    "b" | "strong" => Some("b".to_string()),
                    "i" | "em" | "cite" => Some("i".to_string()),
                    "code" | "kbd" => Some("c".to_string()),
                    "a" => c.attr("href").and_then(|h| address(base, &h)),
                    "br" => {
                        flush(&mut loose, out);
                        None
                    }
                    _ => None,
                };
                if let Some(m) = own.filter(|_| end > 0) {
                    loose.marks.push((from, from + end, m));
                }
            }
        }
    }
    flush(&mut loose, out);
}

/// Reads an article out of a page.
pub fn read(html: &str, url: &str) -> Result<Read> {
    let base = reqwest::Url::parse(url).map_err(|_| CoreError::Refused("address"))?;
    let doc = Document::from(html);
    let meta = |names: &[&str]| -> String {
        names
            .iter()
            .find_map(|n| {
                let s = doc.select(&format!("meta[property='{n}'],meta[name='{n}']"));
                s.attr("content")
                    .map(|v| tidy(&v, 1000))
                    .filter(|v| !v.is_empty())
            })
            .unwrap_or_default()
    };
    let mut out = Read {
        title: tidy(&meta(&["og:title", "twitter:title"]), NAME),
        by: tidy(&meta(&["author", "article:author"]), 100),
        site: tidy(&meta(&["og:site_name", "application-name"]), 100),
        about: meta(&["og:description", "description", "twitter:description"]),
        picture: address(&base, &meta(&["og:image", "og:image:url", "twitter:image"]))
            .filter(|p| p.trim_end_matches('/') != base.origin().ascii_serialization())
            .unwrap_or_default(),
        dir: doc
            .select("html")
            .attr("dir")
            .map(|d| d.to_lowercase())
            .filter(|d| d == "rtl")
            .unwrap_or_else(|| "ltr".into()),
        ..Default::default()
    };
    if out.title.is_empty() {
        out.title = tidy(&doc.select("title").text(), NAME);
    }
    if out.title.is_empty() {
        out.title = tidy(&doc.select("h1").text(), NAME);
    }
    if out.by.starts_with("http") {
        out.by.clear();
    }
    let cfg = Config {
        max_elements_to_parse: 60_000,
        ..Default::default()
    };
    if let Ok(x) = Readability::new(html, Some(url), Some(cfg)).and_then(|r| r.extract()) {
        if out.title.is_empty() {
            out.title = tidy(&x.metadata.title, NAME);
        }
        let mut b = vec![];
        blocks(&x.root(), &base, &mut b);
        let n: usize = b.iter().map(count).sum();
        // A few words are a menu, not an article.
        if n >= 60 {
            out.blocks = b;
        }
    }
    // The page's own name again on top says nothing new.
    if out
        .blocks
        .first()
        .is_some_and(|b| b.t == "h" && b.text == out.title)
    {
        out.blocks.remove(0);
    }
    let mut seen = std::collections::HashSet::new();
    out.blocks.retain(|b| b.t != "img" || seen.insert(b.src.clone()));
    out.words = out.blocks.iter().map(count).sum();
    if rtl(&out.title) {
        out.dir = "rtl".into();
    }
    Ok(out)
}

fn rtl(s: &str) -> bool {
    s.chars()
        .find(|c| c.is_alphabetic())
        .is_some_and(|c| matches!(c as u32, 0x590..=0x8ff | 0xfb1d..=0xfdff | 0xfe70..=0xfeff))
}

fn count(b: &Block) -> usize {
    let n = |s: &str| {
        // Chinese and Japanese have no spaces: two signs read like one word.
        let signs = s
            .chars()
            .filter(|c| matches!(*c as u32, 0x3040..=0x30ff | 0x3400..=0x9fff))
            .count();
        s.split_whitespace().count() + signs / 2
    };
    if matches!(b.t.as_str(), "img" | "code") {
        return 0;
    }
    n(&b.text) + b.items.iter().map(|i| n(i)).sum::<usize>()
}

/// Minutes to read it.
pub fn minutes(words: usize) -> usize {
    words.div_ceil(220).max(1)
}

/// All words, for search.
pub fn text_of(blocks: &[Block]) -> String {
    let mut out = String::new();
    for b in blocks.iter().filter(|b| b.t != "img") {
        for s in std::iter::once(&b.text).chain(&b.items) {
            if !s.is_empty() {
                out.push_str(s);
                out.push('\n');
            }
        }
    }
    out.trim_end().replace('\t', " ")
}

fn charset(kind: &str, b: &[u8]) -> String {
    let name = |s: &str| {
        s.to_lowercase().split("charset=").nth(1).map(|x| {
            x.trim_start_matches(['"', '\''])
                .split(['"', '\'', ';', ' ', '>', '/'])
                .next()
                .unwrap_or("")
                .to_string()
        })
    };
    let head = String::from_utf8_lossy(&b[..b.len().min(2048)]).to_string();
    let label = name(kind).or_else(|| name(&head)).unwrap_or_default();
    let enc = encoding_rs::Encoding::for_label(label.as_bytes()).unwrap_or(encoding_rs::UTF_8);
    enc.decode(b).0.into_owned()
}

/// A name for a file out of its address.
fn file_name(url: &str, kind: &str) -> String {
    let u = reqwest::Url::parse(url).ok();
    let last = u
        .as_ref()
        .and_then(|u| u.path_segments()?.next_back().map(str::to_string))
        .unwrap_or_default();
    let last = unescape(&last);
    let ext = match kind.split(';').next().unwrap_or("").trim() {
        "application/pdf" => "pdf",
        "image/jpeg" => "jpg",
        "image/png" => "png",
        "image/webp" => "webp",
        "image/gif" => "gif",
        "video/mp4" => "mp4",
        "audio/mpeg" => "mp3",
        "text/plain" => "txt",
        "application/zip" => "zip",
        _ => "",
    };
    let has = last
        .rsplit_once('.')
        .is_some_and(|(a, b)| !a.is_empty() && (1..=5).contains(&b.len()));
    match (last.is_empty(), has, ext) {
        (true, _, e) => format!(
            "{}.{}",
            u.and_then(|u| u.host_str().map(str::to_string))
                .unwrap_or_else(|| "file".into()),
            if e.is_empty() { "bin" } else { e }
        ),
        (_, false, e) if !e.is_empty() => format!("{last}.{e}"),
        _ => last,
    }
}

fn unescape(s: &str) -> String {
    let b = s.as_bytes();
    let (mut out, mut i) = (vec![], 0);
    while i < b.len() {
        if b[i] == b'%' {
            if let Some(x) = s.get(i + 1..i + 3).and_then(|h| u8::from_str_radix(h, 16).ok()) {
                out.push(x);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

impl Engine {
    /// Saves what is behind a link when it is no video: an article, a picture or a file.
    pub async fn save_page(&self, id: &str, url: &str) -> Result<()> {
        use tokio::io::AsyncWriteExt;
        if !matches!(
            reqwest::Url::parse(url)
                .map(|u| u.scheme().to_string())
                .as_deref(),
            Ok("http" | "https")
        ) {
            return Err(CoreError::Refused("address"));
        }
        let mut r = web::client()?
            .get(url)
            .header("accept", "text/html,*/*;q=0.8")
            .header("accept-language", "en,*;q=0.5")
            .send()
            .await
            .map_err(link)?;
        if !r.status().is_success() {
            return Err(CoreError::Link(format!("answer {}", r.status().as_u16())));
        }
        let kind = r
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("text/html")
            .to_lowercase();
        let last = r.url().to_string();
        if !kind.contains("html") && !kind.starts_with("application/xhtml") {
            // A picture, a PDF, anything else: the file itself.
            let name = r
                .headers()
                .get("content-disposition")
                .and_then(|v| v.to_str().ok())
                .and_then(|v| v.split("filename=").nth(1))
                .map(|n| n.trim_matches(['"', ' ', ';']).to_string())
                .filter(|n| !n.is_empty())
                .unwrap_or_else(|| file_name(&last, &kind));
            let tmp = self.files.scratch();
            let mut f = tokio::fs::File::create(&tmp).await?;
            let got: Result<()> = async {
                while let Some(b) = r.chunk().await.map_err(link)? {
                    f.write_all(&b).await?;
                }
                f.flush().await?;
                Ok(())
            }
            .await;
            if let Err(e) = got {
                let _ = std::fs::remove_file(&tmp);
                return Err(e);
            }
            let k = crate::thing::kind_of_file(&name);
            let v = json!({ "state": "done", "kind": k, "files": [{ "role": "main", "path": tmp, "name": crate::files::safe_name(&name) }] });
            return self.saved_now(id, v).await;
        }
        let mut b = vec![];
        while let Some(x) = r.chunk().await.map_err(link)? {
            b.extend_from_slice(&x);
            if b.len() > MOST {
                return Err(CoreError::Refused("too large"));
            }
        }
        let html = charset(&kind, &b);
        drop(b);
        let l2 = last.clone();
        let mut page = tokio::task::spawn_blocking(move || read(&html, &l2))
            .await
            .map_err(link)??;
        let mut files: Vec<Value> = vec![];
        let mut n = 0;
        let mut kept: Vec<Block> = vec![];
        for mut b in std::mem::take(&mut page.blocks) {
            if b.t == "img" {
                if n >= PICTURES {
                    continue;
                }
                // A picture that does not come is left out; the words stay.
                let Some((bytes, w, h)) = self.page_picture(&b.src, 1600).await else {
                    continue;
                };
                n += 1;
                let name = format!("{n:02}.jpg");
                let got = self.files.keep_bytes(&bytes, &format!("pages/{name}"))?;
                (b.root, b.w, b.h) = (got.root.clone(), w, h);
                files.push(serde_json::to_value(FileRef {
                    role: "part".into(),
                    name,
                    root: got.root,
                    size: got.size,
                    mime: "image/jpeg".into(),
                    w: Some(w),
                    h: Some(h),
                    ..Default::default()
                })?);
            }
            kept.push(b);
        }
        let first = if page.picture.is_empty() {
            kept.iter().find(|b| b.t == "img").map(|b| b.src.clone())
        } else {
            Some(page.picture.clone())
        };
        if let Some((bytes, w, h)) = match first {
            Some(p) => self.page_picture(&p, 800).await,
            None => None,
        } {
            let got = self.files.keep_bytes(&bytes, "small/page.jpg")?;
            files.push(serde_json::to_value(FileRef {
                role: "thumb".into(),
                name: "page.jpg".into(),
                root: got.root,
                size: got.size,
                mime: "image/jpeg".into(),
                w: Some(w),
                h: Some(h),
                ..Default::default()
            })?);
        }
        let mut more = Map::new();
        if !kept.is_empty() {
            let got = self
                .files
                .keep_bytes(&serde_json::to_vec(&kept)?, "pages/page.json")?;
            files.push(serde_json::to_value(FileRef {
                role: "page".into(),
                name: "page.json".into(),
                root: got.root,
                size: got.size,
                mime: "application/json".into(),
                ..Default::default()
            })?);
            let mut text = text_of(&kept);
            let mut end = text.len().min(crate::log::VALUE_MAX - 1000);
            while !text.is_char_boundary(end) {
                end -= 1;
            }
            text.truncate(end);
            more.insert("read".into(), json!(text));
        }
        let more = json!({
            "state": "done", "title": page.title, "refs": files, "read": more.get("read"),
            "page": { "site": page.site, "by": page.by, "about": page.about, "minutes": if page.words > 0 { Some(minutes(page.words)) } else { None }, "dir": page.dir, "host": host_of(&last) },
        });
        self.saved_now(id, more).await
    }

    async fn page_picture(&self, src: &str, most: u32) -> Option<(Vec<u8>, u32, u32)> {
        let (b, ..) = web::get(src, PICTURE).await.ok()?;
        tokio::task::spawn_blocking(move || {
            let i = image_tools::load_bytes(&b).ok()?;
            if i.width() < 80 || i.height() < 60 {
                return None;
            }
            image_tools::thumb(&i, most).ok()
        })
        .await
        .ok()?
    }

    async fn saved_now(&self, id: &str, v: Value) -> Result<()> {
        let (me, id) = (self.clone(), id.to_string());
        tokio::task::spawn_blocking(move || me.saved(&id, v))
            .await
            .map_err(link)?
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn article(body: &str) -> String {
        format!("<html><head><title>T - Site</title><meta property='og:title' content='A good stove'><meta property='og:image' content='/p.jpg'></head><body><nav><a href='/'>Home</a></nav><article><h1>A good stove</h1>{body}</article><footer>c</footer></body></html>")
    }
    fn long(s: &str) -> String {
        format!("<p>{}</p>", vec![s; 20].join(" "))
    }

    #[test]
    fn an_article_becomes_blocks() {
        let html = article(&format!(
            "{}<h2>Wood</h2><p>Dry wood is <b>best</b>, see <a href='/wood'>the list</a> or <a href='javascript:alert(1)'>this</a>.</p><ul><li>Oak</li><li>Beech <em>too</em></li></ul>\
             <img data-src='img/a.jpg' src='data:image/gif;base64,R0' alt='The  stove'><blockquote><p>Buy once.</p></blockquote><pre>a\n  b</pre><script>bad()</script><form><input></form>\
             <table><tr><th>Wood</th><th>kWh</th></tr><tr><td>Oak</td><td>4.2</td></tr></table>{}",
            long("The fire burns slowly and well, and the room stays warm through the night."),
            long("In the morning a little ash is left, which goes to the roses in the garden.")
        ));
        let r = read(&html, "https://example.org/stoves/1").unwrap();
        assert_eq!(
            (r.title.as_str(), r.picture.as_str(), r.dir.as_str()),
            ("A good stove", "https://example.org/p.jpg", "ltr")
        );
        let kinds: Vec<&str> = r.blocks.iter().map(|b| b.t.as_str()).collect();
        assert_eq!(
            kinds,
            ["p", "h", "p", "list", "img", "quote", "code", "table", "p"]
        );
        let p = &r.blocks[2];
        assert_eq!(p.text, "Dry wood is best, see the list or this.");
        assert_eq!(
            p.marks,
            [
                (12, 16, "b".to_string()),
                (22, 30, "https://example.org/wood".to_string())
            ]
        );
        assert_eq!(r.blocks[3].items, ["Oak", "Beech too"]);
        assert_eq!(
            (r.blocks[4].src.as_str(), r.blocks[4].text.as_str()),
            ("https://example.org/stoves/img/a.jpg", "The stove")
        );
        assert_eq!(r.blocks[6].text, "a\n  b");
        assert_eq!(r.blocks[7].items, ["Wood\tkWh", "Oak\t4.2"]);
        let all = serde_json::to_string(&r.blocks).unwrap();
        assert!(!all.contains("bad()") && !all.contains("javascript"), "{all}");
        assert!(minutes(r.words) == 3 && text_of(&r.blocks).contains("Oak 4.2"));
    }

    #[test]
    fn strange_titles_and_pages_without_an_article() {
        let t = format!(
            "<title>../../etc/pass\u{0}wd\u{202e}gpj.\n{}</title><body><a href=x>Sign in</a>",
            "x".repeat(5000)
        );
        let r = read(&t, "https://example.org").unwrap();
        assert!(
            r.title.starts_with("../../etc/pass")
                && r.title.chars().count() <= NAME
                && !r.title.contains(['\u{202e}', '\n']),
            "{}",
            r.title
        );
        assert!(r.blocks.is_empty());
        let r = read("", "https://example.org").unwrap();
        assert_eq!((r.title.as_str(), r.blocks.len()), ("", 0));
        assert!(read("<p>", "file:///etc/passwd")
            .map(|r| r.blocks.is_empty())
            .unwrap_or(true));
        // Right to left, and signs without spaces.
        let ar = "<html dir='rtl'><head><title>موقد جيد</title></head><body><article>".to_string()
            + &long("النار تحترق ببطء وتبقى الغرفة دافئة طوال الليل في البيت")
            + "</article></body></html>";
        let r = read(&ar, "https://example.org").unwrap();
        assert_eq!(
            (r.dir.as_str(), r.title.as_str(), r.blocks.len()),
            ("rtl", "موقد جيد", 1)
        );
        let ja = article(&long("薪ストーブはゆっくりと燃え、部屋は一晩中暖かいままです。"));
        assert!(read(&ja, "https://example.jp").unwrap().words > 100);
    }

    #[test]
    fn names_and_letters() {
        assert_eq!(
            file_name("https://e.org/a/Rent%20contract.pdf?x=1", ""),
            "Rent contract.pdf"
        );
        assert_eq!(file_name("https://e.org/d/12", "application/pdf"), "12.pdf");
        assert_eq!(file_name("https://e.org/", "image/png; q"), "e.org.png");
        assert_eq!(charset("text/html; charset=iso-8859-1", b"caf\xe9"), "café");
        assert_eq!(
            charset("text/html", "<meta charset=\"utf-8\">é".as_bytes()),
            "<meta charset=\"utf-8\">é"
        );
    }
}
