//! PDFs: scans with their words, signing, another order, joining, and their text.
use crate::{CoreError, Result};
use image::DynamicImage;
use lopdf::content::{Content, Operation};
use lopdf::{dictionary, Dictionary, Document, Object, ObjectId, Stream};
use serde::{Deserialize, Serialize};
use std::path::Path;

/// Words found on a page, and where: x, y, width and height as parts of the page, from the top left.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Words {
    pub text: String,
    #[serde(rename = "box")]
    pub at: [f32; 4],
    /// It stands on the same line as the one before it, further right.
    #[serde(skip)]
    pub goes_on: bool,
}

fn bad(e: lopdf::Error) -> CoreError {
    match e {
        lopdf::Error::IO(e) => CoreError::Io(e),
        _ => CoreError::Damaged,
    }
}

/// Opens a PDF. One with a password says so.
pub fn open(path: &Path) -> Result<Document> {
    let d = Document::load(path).map_err(bad)?;
    if d.is_encrypted() && d.get_pages().is_empty() {
        return Err(CoreError::WrongPassword);
    }
    if d.was_encrypted() || d.is_encrypted() {
        return Err(CoreError::WrongPassword);
    }
    Ok(d)
}

fn out(mut d: Document) -> Result<Vec<u8>> {
    let mut b = vec![];
    d.compress();
    d.save_to(&mut b)?;
    Ok(b)
}

/// Pictures as pages, each with its words lying invisibly over it, so that they can be searched and copied.
pub fn from_pictures(pages: &[(DynamicImage, Vec<Words>)]) -> Result<Vec<u8>> {
    let mut d = Document::with_version("1.5");
    let tree = d.new_object_id();
    let font = d.add_object(dictionary! {
        "Type" => "Font", "Subtype" => "Type1", "BaseFont" => "Helvetica", "Encoding" => "WinAnsiEncoding",
    });
    let mut kids: Vec<Object> = vec![];
    for (i, words) in pages {
        // A4 if it has about that shape, else the picture's own.
        let (w, h) = (i.width() as f32, i.height() as f32);
        let (pw, ph) = if w > h {
            (842.0, 842.0 * h / w)
        } else {
            (595.0, 595.0 * h / w)
        };
        let jpeg = crate::image_tools::encode(i, crate::image_tools::Type::Jpeg, 80)?;
        let img = d.add_object(Stream::new(
            dictionary! {
                "Type" => "XObject", "Subtype" => "Image", "Width" => i.width() as i64, "Height" => i.height() as i64,
                "ColorSpace" => "DeviceRGB", "BitsPerComponent" => 8, "Filter" => "DCTDecode",
            },
            jpeg,
        )
        .with_compression(false));
        let mut ops = vec![
            Operation::new("q", vec![]),
            Operation::new(
                "cm",
                vec![pw.into(), 0.into(), 0.into(), ph.into(), 0.into(), 0.into()],
            ),
            Operation::new("Do", vec!["P".into()]),
            Operation::new("Q", vec![]),
        ];
        for t in words.iter().filter(|t| !t.text.trim().is_empty()) {
            let size = (t.at[3] * ph).max(1.0);
            let text = win(&t.text);
            // Stretched so that the words end where they end on the picture.
            let wide = (text.len() as f32 * size * 0.5).max(1.0);
            let stretch = (t.at[2] * pw / wide * 100.0).clamp(10.0, 500.0);
            ops.extend([
                Operation::new("BT", vec![]),
                Operation::new("Tr", vec![3.into()]),
                Operation::new("Tf", vec!["F".into(), size.into()]),
                Operation::new("Tz", vec![stretch.into()]),
                Operation::new(
                    "Td",
                    vec![
                        (t.at[0] * pw).into(),
                        (ph - (t.at[1] + t.at[3] * 0.8) * ph).into(),
                    ],
                ),
                Operation::new("Tj", vec![Object::string_literal(text)]),
                Operation::new("ET", vec![]),
            ]);
        }
        let content = d.add_object(Stream::new(
            dictionary! {},
            Content { operations: ops }.encode().map_err(bad)?,
        ));
        let page = d.add_object(dictionary! {
            "Type" => "Page", "Parent" => tree, "MediaBox" => vec![0.into(), 0.into(), pw.into(), ph.into()], "Contents" => content,
            "Resources" => dictionary! { "XObject" => dictionary! { "P" => img }, "Font" => dictionary! { "F" => font } },
        });
        kids.push(page.into());
    }
    let n = kids.len() as i64;
    d.objects.insert(
        tree,
        dictionary! { "Type" => "Pages", "Kids" => kids, "Count" => n }.into(),
    );
    let root = d.add_object(dictionary! { "Type" => "Catalog", "Pages" => tree });
    d.trailer.set("Root", root);
    out(d)
}

/// Letters as the plain fonts of a PDF have them. Others become a question mark.
fn win(s: &str) -> Vec<u8> {
    s.chars()
        .map(|c| match c {
            '€' => 0x80,
            '‘' => 0x91,
            '’' => 0x92,
            '“' => 0x93,
            '”' => 0x94,
            '•' => 0x95,
            '–' => 0x96,
            '—' => 0x97,
            c if (c as u32) < 256 && !c.is_control() => c as u32 as u8,
            _ => b'?',
        })
        .collect()
}

pub fn count(path: &Path) -> Result<u32> {
    Ok(open(path)?.get_pages().len() as u32)
}

/// Keeps these pages in this order. Counted from 1; a page may come twice.
pub fn order(path: &Path, pages: &[u32]) -> Result<Vec<u8>> {
    let mut d = open(path)?;
    let all = d.get_pages();
    if pages.is_empty() || pages.iter().any(|p| !all.contains_key(p)) {
        return Err(CoreError::Refused("no such page"));
    }
    let mut used: Vec<ObjectId> = vec![];
    let mut kids = vec![];
    let tree = root_pages(&d)?;
    for p in pages {
        let id = all[p];
        let page = whole_page(&d, id)?;
        // Every page hangs right under the top now, with what it had from above written into it.
        let id = if used.contains(&id) { d.new_object_id() } else { id };
        used.push(id);
        let mut page = page;
        page.set("Parent", tree);
        d.objects.insert(id, page.into());
        kids.push(Object::from(id));
    }
    let n = kids.len() as i64;
    d.objects.insert(
        tree,
        dictionary! { "Type" => "Pages", "Kids" => kids, "Count" => n }.into(),
    );
    if let Ok(root) = d.trailer.get(b"Root").and_then(Object::as_reference) {
        if let Ok(c) = d.get_object_mut(root).and_then(Object::as_dict_mut) {
            c.remove(b"Outlines"); // they may point at pages that are gone
        }
    }
    d.prune_objects();
    d.renumber_objects();
    out(d)
}

fn root_pages(d: &Document) -> Result<ObjectId> {
    d.catalog()
        .and_then(|c| c.get(b"Pages"))
        .and_then(Object::as_reference)
        .map_err(bad)
}

/// A page with what it gets from the pages above it.
fn whole_page(d: &Document, id: ObjectId) -> Result<Dictionary> {
    let mut page = d.get_dictionary(id).map_err(bad)?.clone();
    let mut up = page.get(b"Parent").and_then(Object::as_reference).ok();
    let mut deep = 0;
    while let (Some(p), true) = (up, deep < 50) {
        let Ok(dict) = d.get_dictionary(p) else { break };
        for k in [b"Resources".as_slice(), b"MediaBox", b"CropBox", b"Rotate"] {
            if !page.has(k) {
                if let Ok(v) = dict.get(k) {
                    page.set(k.to_vec(), v.clone());
                }
            }
        }
        up = dict.get(b"Parent").and_then(Object::as_reference).ok();
        deep += 1;
    }
    Ok(page)
}

/// Several PDFs as one, in their order.
pub fn join(paths: &[&Path]) -> Result<Vec<u8>> {
    let mut to = Document::with_version("1.7");
    let tree = to.new_object_id();
    let mut kids: Vec<Object> = vec![];
    for p in paths {
        let mut d = open(p)?;
        d.renumber_objects_with(to.max_id + 1);
        to.max_id = d.max_id;
        for id in d.get_pages().into_values() {
            let mut page = whole_page(&d, id)?;
            page.set("Parent", tree);
            to.objects.insert(id, page.into());
            kids.push(id.into());
        }
        for (id, o) in d.objects {
            let top = o
                .as_dict()
                .is_ok_and(|x| x.has_type(b"Catalog") || x.has_type(b"Pages") || x.has_type(b"Page"));
            if !top {
                to.objects.insert(id, o);
            }
        }
    }
    let n = kids.len() as i64;
    to.objects.insert(
        tree,
        dictionary! { "Type" => "Pages", "Kids" => kids, "Count" => n }.into(),
    );
    let root = to.add_object(dictionary! { "Type" => "Catalog", "Pages" => tree });
    to.trailer.set("Root", root);
    to.prune_objects();
    out(to)
}

/// Something laid on a page: a signature, or a drawing over all of it.
pub struct Stamp {
    /// Counted from 1.
    pub page: u32,
    pub picture: DynamicImage,
    /// x, y and width as parts of the page as it is seen, from the top left.
    pub x: f32,
    pub y: f32,
    pub w: f32,
}

fn number(o: &Object) -> f32 {
    o.as_float()
        .or_else(|_| o.as_i64().map(|i| i as f32))
        .unwrap_or(0.0)
}

pub fn stamp(path: &Path, stamps: &[Stamp]) -> Result<Vec<u8>> {
    let mut d = open(path)?;
    let pages = d.get_pages();
    for (n, s) in stamps.iter().enumerate() {
        let id = *pages.get(&s.page).ok_or(CoreError::Refused("no such page"))?;
        let page = whole_page(&d, id)?;
        let area = page
            .get(b"CropBox")
            .or_else(|_| page.get(b"MediaBox"))
            .ok()
            .and_then(|b| d.dereference(b).ok())
            .and_then(|(_, o)| o.as_array().ok().cloned());
        let area: Vec<f32> = area
            .unwrap_or_default()
            .iter()
            .map(|o| d.dereference(o).map(|(_, o)| number(o)).unwrap_or(0.0))
            .collect();
        let [x0, y0, x1, y1] = area[..] else {
            return Err(CoreError::Damaged);
        };
        let turn = page
            .get(b"Rotate")
            .ok()
            .and_then(|r| d.dereference(r).ok())
            .map(|(_, o)| number(o) as i32)
            .unwrap_or(0)
            .rem_euclid(360);
        let (pw, ph) = (x1 - x0, y1 - y0);
        // The page as it is seen may lie on its side.
        let (sw, sh) = if turn % 180 == 0 { (pw, ph) } else { (ph, pw) };
        let (w, h) = (
            s.w * sw,
            s.w * sw * s.picture.height() as f32 / s.picture.width().max(1) as f32,
        );
        let (l, b) = (s.x * sw, sh - s.y * sh - h);
        let m = match turn {
            90 => [0.0, w, -h, 0.0, pw - b, l],
            180 => [-w, 0.0, 0.0, -h, pw - l, ph - b],
            270 => [0.0, -w, h, 0.0, b, ph - l],
            _ => [w, 0.0, 0.0, h, l, b],
        };
        let rgba = s.picture.to_rgba8();
        let (iw, ih) = rgba.dimensions();
        let mask: Vec<u8> = rgba.pixels().map(|p| p.0[3]).collect();
        let rgb: Vec<u8> = rgba.pixels().flat_map(|p| [p.0[0], p.0[1], p.0[2]]).collect();
        let soft = d.add_object(Stream::new(
            dictionary! { "Type" => "XObject", "Subtype" => "Image", "Width" => iw as i64, "Height" => ih as i64, "ColorSpace" => "DeviceGray", "BitsPerComponent" => 8 },
            mask,
        ));
        let img = d.add_object(Stream::new(
            dictionary! {
                "Type" => "XObject", "Subtype" => "Image", "Width" => iw as i64, "Height" => ih as i64, "ColorSpace" => "DeviceRGB", "BitsPerComponent" => 8, "SMask" => soft,
            },
            rgb,
        ));
        let name = format!("Yf{n}");
        let ops = vec![
            Operation::new("Q", vec![]),
            Operation::new("q", vec![]),
            Operation::new(
                "cm",
                vec![
                    m[0].into(),
                    m[1].into(),
                    m[2].into(),
                    m[3].into(),
                    (m[4] + x0).into(),
                    (m[5] + y0).into(),
                ],
            ),
            Operation::new("Do", vec![Object::Name(name.clone().into_bytes())]),
            Operation::new("Q", vec![]),
        ];
        let before = d.add_object(Stream::new(dictionary! {}, b"q\n".to_vec()));
        let after = d.add_object(Stream::new(
            dictionary! {},
            Content { operations: ops }.encode().map_err(bad)?,
        ));
        let mut list: Vec<Object> = vec![before.into()];
        match page.get(b"Contents") {
            Ok(Object::Array(a)) => list.extend(a.clone()),
            Ok(Object::Reference(r)) => match d.get_object(*r) {
                Ok(Object::Array(a)) => list.extend(a.clone()),
                _ => list.push((*r).into()),
            },
            _ => {}
        }
        list.push(after.into());
        let mut res = match page.get(b"Resources").ok().and_then(|r| d.dereference(r).ok()) {
            Some((_, o)) => o.as_dict().cloned().unwrap_or_default(),
            None => Dictionary::new(),
        };
        let mut x = match res.get(b"XObject").ok().and_then(|r| d.dereference(r).ok()) {
            Some((_, o)) => o.as_dict().cloned().unwrap_or_default(),
            None => Dictionary::new(),
        };
        x.set(name, img);
        res.set("XObject", x);
        let mut page = page;
        page.set("Contents", list);
        page.set("Resources", res);
        d.objects.insert(id, page.into());
    }
    out(d)
}

/// The text of each page. Empty for a scan.
pub fn text(path: &Path, most: usize) -> Result<Vec<String>> {
    let d = open(path)?;
    let mut out = vec![];
    for n in d.get_pages().into_keys().take(most) {
        // Some PDFs hold fonts that cannot be read back. A page of them is a page without text.
        let t = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            d.extract_text(&[n]).unwrap_or_default()
        }))
        .unwrap_or_default();
        let good = t.chars().filter(|c| c.is_alphanumeric()).count();
        out.push(
            if good * 2 < t.chars().filter(|c| !c.is_whitespace()).count()
                || t.contains("?Identity-H Unimplemented?")
            {
                String::new()
            } else {
                t.trim().to_string()
            },
        );
    }
    Ok(out)
}

/// The largest picture on each page of a scan, to read its words.
pub fn pictures(path: &Path, most: usize) -> Result<Vec<Option<DynamicImage>>> {
    let d = open(path)?;
    let mut out = vec![];
    for id in d.get_pages().into_values().take(most) {
        let best = d
            .get_page_images(id)
            .unwrap_or_default()
            .into_iter()
            .max_by_key(|i| i.width * i.height);
        out.push(best.and_then(|i| {
            let f = i.filters.clone().unwrap_or_default();
            if f.iter().any(|f| f == "DCTDecode") {
                return crate::image_tools::load_bytes(i.content).ok();
            }
            let s = d.get_object(i.id).ok()?.as_stream().ok()?;
            let b = s.decompressed_content().ok()?;
            let (w, h) = (i.width as u32, i.height as u32);
            match b.len() / (w as usize * h as usize).max(1) {
                3 => image::RgbImage::from_raw(w, h, b).map(DynamicImage::ImageRgb8),
                1 => image::GrayImage::from_raw(w, h, b).map(DynamicImage::ImageLuma8),
                _ => None,
            }
        }));
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Rgba, RgbaImage};

    fn page(n: u8) -> (DynamicImage, Vec<Words>) {
        let i = DynamicImage::ImageRgb8(image::RgbImage::from_pixel(
            300,
            400,
            image::Rgb([n * 40, 200, 200]),
        ));
        (
            i,
            vec![Words {
                text: format!("Page number {n}, Größe 10 €"),
                at: [0.1, 0.1, 0.6, 0.04],
                goes_on: false,
            }],
        )
    }

    #[test]
    fn pages_come_go_and_join() {
        let dir = tempfile::tempdir().unwrap();
        let p = |n: &str| dir.path().join(n);
        std::fs::write(p("a.pdf"), from_pictures(&[page(1), page(2), page(3)]).unwrap()).unwrap();
        std::fs::write(p("b.pdf"), from_pictures(&[page(4)]).unwrap()).unwrap();
        assert_eq!(count(&p("a.pdf")).unwrap(), 3);
        let t = text(&p("a.pdf"), 10).unwrap();
        assert!(t[1].contains("Page number 2") && t[1].contains("Größe"), "{t:?}");
        std::fs::write(p("c.pdf"), order(&p("a.pdf"), &[3, 1]).unwrap()).unwrap();
        let t = text(&p("c.pdf"), 10).unwrap();
        assert!(
            t.len() == 2 && t[0].contains("number 3") && t[1].contains("number 1"),
            "{t:?}"
        );
        std::fs::write(p("d.pdf"), join(&[&p("c.pdf"), &p("b.pdf")]).unwrap()).unwrap();
        let t = text(&p("d.pdf"), 10).unwrap();
        assert!(t.len() == 3 && t[2].contains("number 4"), "{t:?}");
        assert_eq!(pictures(&p("d.pdf"), 10).unwrap().iter().flatten().count(), 3);
        assert!(order(&p("a.pdf"), &[9]).is_err());
        std::fs::write(p("x.pdf"), "no pdf").unwrap();
        assert_eq!(count(&p("x.pdf")).unwrap_err().code(), "damaged");
    }

    #[test]
    fn a_signature_keeps_the_pages() {
        let dir = tempfile::tempdir().unwrap();
        let f = dir.path().join("a.pdf");
        std::fs::write(&f, from_pictures(&[page(1), page(2)]).unwrap()).unwrap();
        let sign = DynamicImage::ImageRgba8(RgbaImage::from_pixel(60, 20, Rgba([0, 0, 90, 200])));
        let b = stamp(
            &f,
            &[Stamp {
                page: 2,
                picture: sign,
                x: 0.5,
                y: 0.8,
                w: 0.3,
            }],
        )
        .unwrap();
        std::fs::write(&f, b).unwrap();
        let d = open(&f).unwrap();
        assert_eq!(d.get_pages().len(), 2);
        assert_eq!(d.get_page_images(d.get_pages()[&2]).unwrap().len(), 2);
        assert!(text(&f, 5).unwrap()[1].contains("number 2"));
    }
}
