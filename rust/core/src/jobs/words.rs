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
    let mut leaning = vec![];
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
        let c = l.chars();
        if let (Some(a), Some(b), true) = (c.first(), c.last(), c.len() >= 6) {
            let wide = (b.rect.left() - a.rect.left()) as f32;
            if wide > 0.0 {
                let down = (b.rect.top() + b.rect.bottom() - a.rect.top() - a.rect.bottom()) as f32 / 2.0;
                leaning.push(down / wide);
            }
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
            goes_on: false,
        });
    }
    leaning.sort_by(f32::total_cmp);
    let lean = leaning.get(leaning.len() / 2).copied().unwrap_or(0.0);
    Ok(in_rows(out, lean * w / h))
}

/// An amount at the right edge of a receipt is a piece of its own for the reader, far from the word it belongs to.
fn amount(t: &str) -> bool {
    t.chars().any(|c| c.is_ascii_digit())
        && t.chars().count() <= 16
        && t.chars().filter(|c| c.is_alphabetic()).count() <= 3
}

/// Puts amounts right after what stands left of them on the same line. Everything else keeps its order: in a text in
/// columns the lines beside each other have nothing to do with each other. `lean` is how much a line falls from the left
/// edge of the picture to the right one, as a part of its height.
pub fn in_rows(all: Vec<Words>, lean: f32) -> Vec<Words> {
    let line = |w: &Words| w.at[1] + w.at[3] / 2.0 - lean * (w.at[0] + w.at[2] / 2.0);
    let high = |w: &Words| (w.at[3] - (lean * w.at[2]).abs()).max(w.at[3] / 3.0);
    let mut after: Vec<Option<usize>> = vec![None; all.len()];
    for (i, a) in all.iter().enumerate().filter(|(_, a)| amount(&a.text)) {
        after[i] = all
            .iter()
            .enumerate()
            .filter(|(j, b)| {
                *j != i
                    && b.at[0] + b.at[2] <= a.at[0] + 0.01
                    && (line(a) - line(b)).abs() < 0.6 * high(a).min(high(b))
            })
            .max_by(|x, y| (x.1.at[0] + x.1.at[2]).total_cmp(&(y.1.at[0] + y.1.at[2])))
            .map(|x| x.0);
    }
    fn put(i: usize, after: &[Option<usize>], goes_on: bool, out: &mut Vec<(usize, bool)>) {
        out.push((i, goes_on));
        for (n, _) in after.iter().enumerate().filter(|(_, a)| **a == Some(i)) {
            put(n, after, true, out);
        }
    }
    let mut order = vec![];
    for i in 0..all.len() {
        if after[i].is_none() {
            put(i, &after, false, &mut order);
        }
    }
    let mut all: Vec<Option<Words>> = all.into_iter().map(Some).collect();
    order
        .into_iter()
        .filter_map(|(i, goes_on)| {
            Some(Words {
                goes_on,
                ..all[i].take()?
            })
        })
        .collect()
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
    // One of the two ways stands on its head then, and gives nonsense: the better one counts.
    let mut best: Option<(usize, u32, Vec<Words>)> = None;
    for q in [1u32, 3] {
        let turned = if q == 1 { i.rotate90() } else { i.rotate270() };
        let w = once(&turned)?;
        let n = worth(&w);
        if best.as_ref().is_none_or(|b| n > b.0) {
            best = Some((n, q, w));
        }
    }
    match best {
        // Clearly better, not by chance.
        Some((m, q, mut w)) if m > n * 2 + 6 => {
            for x in w.iter_mut() {
                let [a, b, c, d] = x.at;
                x.at = if q == 1 {
                    [b, 1.0 - a - c, d, c]
                } else {
                    [1.0 - b - d, a, d, c]
                };
            }
            Ok(w)
        }
        _ => Ok(upright),
    }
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
    let mut out = String::new();
    for (i, w) in w.iter().enumerate() {
        if i > 0 {
            out.push(if w.goes_on { ' ' } else { '\n' });
        }
        out += &w.text;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(text: &str, at: [f32; 4]) -> Words {
        Words {
            text: text.into(),
            at,
            goes_on: false,
        }
    }

    #[test]
    fn amounts_stand_beside_their_words() {
        // As a photo gives it that is held a little crooked: the right side stands lower by more than half a line.
        let all = vec![
            w("Hardware Store", [0.2, 0.10, 0.3, 0.030]),
            w("119.00", [0.7, 0.268, 0.1, 0.020]),
            w("10.00", [0.7, 0.298, 0.1, 0.020]),
            w("129.00", [0.7, 0.348, 0.1, 0.020]),
            w("Cordless drill", [0.2, 0.250, 0.3, 0.026]),
            w("Drill bits set", [0.2, 0.280, 0.3, 0.026]),
            w("TOTAL", [0.2, 0.329, 0.1, 0.022]),
            w(
                "Card ending in 1234 stands on a line of its own",
                [0.2, 0.40, 0.6, 0.04],
            ),
        ];
        assert_eq!(
            text_of(&in_rows(all, 0.04)),
            "Hardware Store\nCordless drill 119.00\nDrill bits set 10.00\nTOTAL 129.00\n\
             Card ending in 1234 stands on a line of its own"
        );
        // Two columns of a page stay as they are.
        let page = vec![
            w("It was a dark night", [0.1, 0.1, 0.3, 0.02]),
            w("and nobody was there", [0.6, 0.1, 0.3, 0.02]),
        ];
        assert_eq!(
            text_of(&in_rows(page, 0.0)),
            "It was a dark night\nand nobody was there"
        );
    }
}
