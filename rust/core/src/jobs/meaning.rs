//! Finding by what is meant, and by what is in a picture. Each is a list of numbers; things that are close
//! in meaning have lists that point the same way. 8 bits a number.
use super::common::COMMON;
use super::models::Models;
use crate::{CoreError, Result};
use image::DynamicImage;
use rten::{Model, NodeId, ValueOrView};
use rten_tensor::prelude::*;
use rten_tensor::NdTensor;
use tokenizers::Tokenizer;

fn odd<E: std::fmt::Display>(e: E) -> CoreError {
    log::warn!("meaning: {e}");
    CoreError::NoModel
}

fn norm(v: Vec<f32>) -> Vec<f32> {
    let n = v.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-9);
    v.into_iter().map(|x| x / n).collect()
}

/// A meaning without what all of them have in common, so that what differs counts.
pub fn own(v: &[f32]) -> Vec<f32> {
    if v.len() != COMMON.len() {
        return v.to_vec();
    }
    norm(v.iter().zip(COMMON).map(|(x, c)| x - c as f32 / 2000.0).collect())
}

/// To 8 bits: a list of length 1 keeps its direction well enough.
pub fn pack(v: &[f32]) -> Vec<u8> {
    let most = v.iter().fold(1e-9f32, |m, x| m.max(x.abs()));
    let mut out = most.to_le_bytes().to_vec();
    out.extend(v.iter().map(|x| ((x / most * 127.0).round() as i8) as u8));
    out
}

pub fn unpack(b: &[u8]) -> Vec<f32> {
    if b.len() < 5 {
        return vec![];
    }
    let most = f32::from_le_bytes([b[0], b[1], b[2], b[3]]);
    b[4..].iter().map(|x| *x as i8 as f32 / 127.0 * most).collect()
}

fn ids(t: &Tokenizer, s: &str, most: usize) -> Result<(NdTensor<i32, 2>, NdTensor<i32, 2>)> {
    let e = t.encode(s, true).map_err(odd)?;
    let mut v: Vec<i32> = e.get_ids().iter().map(|x| *x as i32).collect();
    if v.len() > most {
        let end = v[v.len() - 1];
        v.truncate(most);
        v[most - 1] = end;
    }
    let n = v.len();
    Ok((
        NdTensor::from_data([1, n], v),
        NdTensor::from_data([1, n], vec![1i32; n]),
    ))
}

pub struct Meaning {
    m: Model,
    t: Tokenizer,
}

impl Meaning {
    pub fn open(models: &Models) -> Result<Meaning> {
        Ok(Meaning {
            m: Model::load_file(models.path("meaning.onnx")?).map_err(odd)?,
            t: Tokenizer::from_file(models.path("meaning.json")?).map_err(odd)?,
        })
    }

    fn one(&self, s: &str) -> Result<Vec<f32>> {
        let (a, b) = ids(&self.t, s, 512)?;
        let ty = NdTensor::from_data(a.shape(), vec![0i32; a.len()]);
        let mut inp: Vec<(NodeId, ValueOrView)> = vec![
            (self.m.node_id("input_ids").map_err(odd)?, a.view().into()),
            (self.m.node_id("attention_mask").map_err(odd)?, b.view().into()),
        ];
        if let Ok(id) = self.m.node_id("token_type_ids") {
            inp.push((id, ty.view().into()));
        }
        let [o] = self.m.run_n(inp, [self.m.output_ids()[0]], None).map_err(odd)?;
        let o: NdTensor<f32, 3> = o.try_into().map_err(odd)?;
        let [_, n, d] = o.shape();
        Ok(norm(
            (0..d)
                .map(|k| (0..n).map(|j| o[[0, j, k]]).sum::<f32>() / n as f32)
                .collect(),
        ))
    }

    /// Of something that is kept.
    pub fn kept(&self, s: &str) -> Result<Vec<f32>> {
        self.one(&format!("passage: {s}"))
    }

    /// Of what is searched for.
    pub fn asked(&self, s: &str) -> Result<Vec<f32>> {
        self.one(&format!("query: {s}"))
    }
}

pub struct Eye {
    see: Option<Model>,
    say: Option<(Model, Tokenizer)>,
}

impl Eye {
    pub fn open(models: &Models, see: bool) -> Result<Eye> {
        Ok(if see {
            Eye {
                see: Some(Model::load_file(models.path("picture.onnx")?).map_err(odd)?),
                say: None,
            }
        } else {
            Eye {
                see: None,
                say: Some((
                    Model::load_file(models.path("picture-words.onnx")?).map_err(odd)?,
                    Tokenizer::from_file(models.path("picture.json")?).map_err(odd)?,
                )),
            }
        })
    }

    pub fn look(&self, i: &DynamicImage) -> Result<Vec<f32>> {
        let m = self.see.as_ref().ok_or(CoreError::NoModel)?;
        let i = i
            .resize_to_fill(224, 224, image::imageops::FilterType::CatmullRom)
            .into_rgb8();
        let (mean, sd) = (
            [0.481_454_66f32, 0.457_827_5, 0.408_210_73],
            [0.268_629_54f32, 0.261_302_6, 0.275_777_1],
        );
        let mut d = vec![0f32; 3 * 224 * 224];
        for (x, y, p) in i.enumerate_pixels() {
            for c in 0..3 {
                d[c * 224 * 224 + y as usize * 224 + x as usize] = (p[c] as f32 / 255. - mean[c]) / sd[c];
            }
        }
        let a = NdTensor::from_data([1, 3, 224, 224], d);
        let id = m.node_id("image_embeds").map_err(odd)?;
        let [o] = m
            .run_n(vec![(m.input_ids()[0], a.view().into())], [id], None)
            .map_err(odd)?;
        let o: NdTensor<f32, 2> = o.try_into().map_err(odd)?;
        Ok(norm(o.iter().copied().collect()))
    }

    pub fn words(&self, s: &str) -> Result<Vec<f32>> {
        let (m, t) = self.say.as_ref().ok_or(CoreError::NoModel)?;
        let (a, b) = ids(t, s, 77)?;
        let mut inp: Vec<(NodeId, ValueOrView)> =
            vec![(m.node_id("input_ids").map_err(odd)?, a.view().into())];
        if let Ok(id) = m.node_id("attention_mask") {
            inp.push((id, b.view().into()));
        }
        let id = m.node_id("text_embeds").map_err(odd)?;
        let [o] = m.run_n(inp, [id], None).map_err(odd)?;
        let o: NdTensor<f32, 2> = o.try_into().map_err(odd)?;
        Ok(norm(o.iter().copied().collect()))
    }
}

/// All lists of one kind, side by side in memory, to be compared in one pass.
#[derive(Default)]
pub struct Shelf {
    pub things: Vec<String>,
    parts: Vec<u32>,
    scale: Vec<f32>,
    data: Vec<i8>,
    wide: usize,
}

impl Shelf {
    pub fn add(&mut self, thing: &str, part: u32, b: &[u8]) {
        let wide = b.len().saturating_sub(4);
        if wide == 0 || (self.wide != 0 && self.wide != wide) {
            return;
        }
        self.wide = wide;
        self.things.push(thing.into());
        self.parts.push(part);
        self.scale
            .push(f32::from_le_bytes([b[0], b[1], b[2], b[3]]) / 127.0);
        self.data.extend(b[4..].iter().map(|x| *x as i8));
    }

    pub fn len(&self) -> usize {
        self.things.len()
    }

    pub fn is_empty(&self) -> bool {
        self.things.is_empty()
    }

    /// The best things with their score and the part that fits, best first, each once.
    pub fn near(&self, q: &[f32], most: usize) -> Vec<(String, u32, f32)> {
        if q.len() != self.wide || self.wide == 0 {
            return vec![];
        }
        let top = q.iter().fold(1e-9f32, |m, x| m.max(x.abs()));
        let qi: Vec<i32> = q.iter().map(|x| (x / top * 127.0).round() as i32).collect();
        let mut all: Vec<(f32, usize)> = self
            .data
            .chunks_exact(self.wide)
            .enumerate()
            .map(|(i, v)| {
                let s: i32 = v.iter().zip(&qi).map(|(a, b)| *a as i32 * b).sum();
                (s as f32 * self.scale[i] * top / 127.0, i)
            })
            .collect();
        let keep = (most * 4).min(all.len());
        if keep < all.len() && keep > 0 {
            all.select_nth_unstable_by(keep - 1, |a, b| b.0.total_cmp(&a.0));
            all.truncate(keep);
        }
        all.sort_by(|a, b| b.0.total_cmp(&a.0));
        let mut seen = std::collections::HashSet::new();
        all.into_iter()
            .filter(|(_, i)| seen.insert(self.things[*i].as_str()))
            .take(most)
            .map(|(s, i)| (self.things[i].clone(), self.parts[i], s))
            .collect()
    }
}

/// On short searches all scores lie close together, and there is always a first place. So something counts
/// only when it stands out from the middle of the fifty best.
pub fn stands_out(best: &[(String, u32, f32)], by: f32) -> Vec<&(String, u32, f32)> {
    if best.is_empty() {
        return vec![];
    }
    let first = &best[..best.len().min(50)];
    let middle = first[first.len() / 2].2;
    // With only a few things there is no middle to speak of: then the first must stand out from the last.
    let middle = if first.len() < 8 {
        first[first.len() - 1].2
    } else {
        middle
    };
    first.iter().filter(|x| x.2 >= middle + by).collect()
}

/// Of what is near in meaning (`own`), what counts: it is clearly nearer than the ten that follow the best one, or very near. A chat
/// about one subject has many that are near, and nothing in it is far ahead of the rest. Both numbers were found with the searches
/// of `tests/searches.json`.
pub fn ahead(best: &[(String, u32, f32)]) -> Vec<&(String, u32, f32)> {
    const NEXT: usize = 10;
    // Two texts that have nothing to do with each other, for the places that are missing in a chat with little in it.
    const FAR: f32 = 0.05;
    let next: f32 = (1..=NEXT).map(|i| best.get(i).map_or(FAR, |x| x.2)).sum::<f32>() / NEXT as f32;
    best.iter()
        .filter(|x| x.2 >= next + 0.125 || x.2 >= 0.3)
        .collect()
}

/// Text in bits of about 300 words, cut between sentences or lines where that is possible.
pub fn chunks(text: &str) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    let mut now: Vec<&str> = vec![];
    for w in text.split_whitespace() {
        now.push(w);
        if now.len() >= 300 || now.len() >= 220 && w.ends_with(['.', '!', '?', '。']) {
            out.push(now.join(" "));
            now.clear();
        }
    }
    if !now.is_empty() {
        out.push(now.join(" "));
    }
    out.truncate(200);
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use rand::{Rng, SeedableRng};

    #[test]
    fn a_hundred_thousand_are_compared_fast_and_right() {
        let mut r = rand::rngs::StdRng::seed_from_u64(3);
        let mut one = || norm((0..384).map(|_| r.random_range(-1.0..1.0)).collect());
        let mut s = Shelf::default();
        let q = one();
        for i in 0..100_000 {
            let v = if i == 77_777 {
                norm(q.iter().zip(one()).map(|(a, b)| a + b * 0.3).collect())
            } else if i < 2000 {
                one()
            } else {
                vec![]
            };
            // Random ones are used again: making them all would take longer than comparing them.
            if v.is_empty() {
                let b = s.data[(i % 2000) * 384..(i % 2000 + 1) * 384].to_vec();
                s.things.push(i.to_string());
                s.parts.push(0);
                s.scale.push(s.scale[i % 2000]);
                s.data.extend(b);
            } else {
                s.add(&i.to_string(), 0, &pack(&v));
            }
        }
        let t = std::time::Instant::now();
        let n = s.near(&q, 50);
        let took = t.elapsed();
        assert_eq!(n[0].0, "77777");
        assert!((n[0].2 - 0.95).abs() < 0.04, "{}", n[0].2);
        assert!(took.as_millis() < 400, "{took:?}"); // 100 ms with optimisation, see tool/measure.dart
        assert_eq!(stands_out(&n, 0.02).len(), 1 + stands_out(&n[1..], 0.02).len());
    }

    #[test]
    fn what_counts_as_the_same() {
        let list = |s: &[f32]| -> Vec<(String, u32, f32)> {
            s.iter()
                .enumerate()
                .map(|(i, s)| (i.to_string(), 0, *s))
                .collect()
        };
        let shown = |s: &[f32]| ahead(&list(s)).len();
        assert_eq!(shown(&[]), 0);
        assert_eq!(
            shown(&[0.28, 0.1, 0.1, 0.09, 0.09, 0.08, 0.08, 0.07, 0.07, 0.06, 0.06]),
            1
        );
        assert_eq!(
            shown(&[0.2, 0.14, 0.13, 0.12, 0.12, 0.11, 0.11, 0.1, 0.1, 0.1, 0.1]),
            0
        );
        assert_eq!(
            shown(&[0.5, 0.49, 0.48, 0.47, 0.46, 0.45, 0.44, 0.43, 0.42, 0.41, 0.4, 0.2]),
            11
        );
        assert_eq!(shown(&[0.2]), 1, "alone in the chat, and near");
        assert_eq!(shown(&[0.1]), 0, "alone in the chat, and far");
        // What all have in common is gone, and the length is one again.
        let v: Vec<f32> = COMMON
            .iter()
            .enumerate()
            .map(|(i, c)| *c as f32 / 2000.0 + (i == 7) as u8 as f32)
            .collect();
        assert!((own(&v)[7] - 1.0).abs() < 1e-3);
        assert_eq!(own(&[1.0, 2.0]), [1.0, 2.0], "of another model");
    }

    #[test]
    fn bits_keep_their_meaning() {
        let v = norm(vec![0.1, -0.5, 0.9, 0.0]);
        for (a, b) in v.iter().zip(unpack(&pack(&v))) {
            assert!((a - b).abs() < 0.005);
        }
        let c = chunks(&"One two three four five six seven eight nine ten. ".repeat(100));
        assert_eq!(c.len(), 5);
        assert!(c.iter().all(|c| c.ends_with('.')));
    }
}
