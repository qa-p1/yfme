//! Words in pictures, screenshots, scans and PDFs. The two small models are in the app. They read Latin
//! letters; Apple's and Windows' own readers, which the app asks too, read more.
use crate::pdf_tools::Words;
use crate::{CoreError, Result};
use image::DynamicImage;
use ocrs::{ImageSource, OcrEngine, OcrEngineParams, TextItem};
use std::sync::{Arc, Mutex};

static FIND: &[u8] = include_bytes!("../../../../assets/models/text-detection.onnx");
static READ: &[u8] = include_bytes!("../../../../assets/models/text-recognition.onnx");

fn odd<E: std::fmt::Display>(e: E) -> CoreError {
    log::warn!("words: {e}");
    CoreError::NotSupported("words")
}

/// The reader, kept between pictures and let go when nothing was read for a while.
static ENGINE: Mutex<Option<Arc<OcrEngine>>> = Mutex::new(None);

fn engine() -> Result<Arc<OcrEngine>> {
    let mut e = crate::held(&ENGINE);
    if let Some(e) = e.as_ref() {
        return Ok(e.clone());
    }
    let new = OcrEngine::new(OcrEngineParams {
        detection_model: Some(rten::Model::load_static_slice(FIND).map_err(odd)?),
        recognition_model: Some(rten::Model::load_static_slice(READ).map_err(odd)?),
        ..Default::default()
    })
    .map_err(odd)?;
    let new = Arc::new(new);
    *e = Some(new.clone());
    Ok(new)
}

pub fn forget() {
    *crate::held(&ENGINE) = None;
}

fn once(i: &DynamicImage) -> Result<Vec<Words>> {
    let e = engine()?;
    let rgb = i.to_rgb8();
    let (w, h) = (rgb.width() as f32, rgb.height() as f32);
    let input = e
        .prepare_input(ImageSource::from_bytes(rgb.as_raw(), rgb.dimensions()).map_err(odd)?)
        .map_err(odd)?;
    let found = e.detect_words(&input).map_err(odd)?;
    let lines = e.find_text_lines(&input, &found);
    let mut out = vec![];
    for l in e
        .recognize_text(&input, &lines)
        .map_err(odd)?
        .into_iter()
        .flatten()
    {
        let text = l.to_string();
        let text = text.trim();
        if !sense(text) {
            continue;
        }
        let r = l.bounding_rect();
        let (x, y) = (r.left() as f32 / w, r.top() as f32 / h);
        out.push(Words {
            text: text.to_string(),
            at: [
                x.max(0.0),
                y.max(0.0),
                (r.width() as f32 / w).min(1.0),
                (r.height() as f32 / h).min(1.0),
            ],
        });
    }
    Ok(out)
}

/// Specks and grain read as single signs. They are no words.
fn sense(t: &str) -> bool {
    let good = t.chars().filter(|c| c.is_alphanumeric()).count();
    good >= 2 && good * 2 >= t.chars().filter(|c| !c.is_whitespace()).count()
}

fn worth(w: &[Words]) -> usize {
    // Letters in words of three or more: a page on its side gives many short bits.
    w.iter()
        .flat_map(|w| w.text.split_whitespace())
        .map(|t| t.chars().filter(|c| c.is_alphanumeric()).count())
        .filter(|n| *n >= 3)
        .sum()
}

/// Reads a picture. If there is little on it, it may lie on its side: then it is turned and read again, and
/// the places are turned back.
pub fn read(i: &DynamicImage) -> Result<Vec<Words>> {
    let small;
    let i = if i.width().max(i.height()) > 2600 {
        small = i.resize(2600, 2600, image::imageops::FilterType::Triangle);
        &small
    } else {
        i
    };
    let upright = once(i)?;
    let n = worth(&upright);
    if n >= 24 || upright.is_empty() && dull(i) {
        return Ok(upright);
    }
    let mut best = (n, upright);
    for q in [1u32, 3] {
        let turned = if q == 1 { i.rotate90() } else { i.rotate270() };
        let mut w = once(&turned)?;
        let n = worth(&w);
        // Clearly better, not by chance.
        if n > best.0 * 2 + 6 {
            for x in w.iter_mut() {
                let [a, b, c, d] = x.at;
                x.at = if q == 1 {
                    [b, 1.0 - a - c, d, c]
                } else {
                    [1.0 - b - d, a, d, c]
                };
            }
            best = (n, w);
        }
    }
    Ok(best.1)
}

/// Nearly one colour: nothing to turn it for.
fn dull(i: &DynamicImage) -> bool {
    let t = i.thumbnail(64, 64).to_luma8();
    let (min, max) = t
        .pixels()
        .fold((255u8, 0u8), |(a, b), p| (a.min(p.0[0]), b.max(p.0[0])));
    max - min < 40
}

pub fn text_of(w: &[Words]) -> String {
    w.iter().map(|w| w.text.as_str()).collect::<Vec<_>>().join("\n")
}
