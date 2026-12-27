//! Makes the numbers of an 8-bit model half as large, in memory.
//!
//! Processors for PCs multiply and add bytes in pairs, and the sum of two has room for 32,767. Without VNNI a pair of full 8-bit numbers does
//! not fit, and what comes out is noise. (Phones and Apple's processors add into more room.) With weights of 7 bits every pair fits.
//! So each table of weights is halved, and its scale doubled: the model says the same, a hair less exactly.
//!
//! The model is an ONNX file, which is protobuf: fields with a number, a kind and a length. Nothing changes its length here.
use crate::{CoreError, Result};
use std::collections::HashMap;
use std::ops::Range;

/// Whether this processor needs it.
pub fn needed() -> bool {
    #[cfg(target_arch = "x86_64")]
    {
        !(std::arch::is_x86_feature_detected!("avx512vnni")
            && std::arch::is_x86_feature_detected!("avx512bw"))
    }
    #[cfg(not(target_arch = "x86_64"))]
    false
}

const ODD: CoreError = CoreError::Damaged;

fn varint(b: &[u8], at: &mut usize) -> Result<u64> {
    let mut v = 0;
    for shift in (0..64).step_by(7) {
        let x = *b.get(*at).ok_or(ODD)?;
        *at += 1;
        v |= u64::from(x & 127) << shift;
        if x < 128 {
            return Ok(v);
        }
    }
    Err(ODD)
}

/// The fields of one message: the number, where its content lies, and a plain number as it is.
fn fields(
    b: &[u8],
    of: Range<usize>,
    mut each: impl FnMut(u64, Range<usize>, u64) -> Result<()>,
) -> Result<()> {
    let mut at = of.start;
    while at < of.end {
        let tag = varint(b, &mut at)?;
        let from = at;
        let mut n = 0;
        let place = match tag & 7 {
            0 => {
                n = varint(b, &mut at)?;
                from..at
            }
            1 => from..from + 8,
            2 => {
                let len = usize::try_from(varint(b, &mut at)?).map_err(|_| ODD)?;
                at..at.checked_add(len).ok_or(ODD)?
            }
            5 => from..from + 4,
            _ => return Err(ODD),
        };
        if place.end > of.end {
            return Err(ODD);
        }
        at = place.end;
        each(tag >> 3, place, n)?;
    }
    Ok(())
}

/// A table of the model: what it holds, and where.
#[derive(Default)]
struct Table {
    kind: u64,
    raw: Range<usize>,
    floats: Range<usize>,
    whole: Range<usize>,
}

const BYTES: u64 = 2; // u8
const SIGNED: u64 = 3; // i8

/// Halves every table of weights that has a scale of its own.
pub fn halve(b: &mut [u8]) -> Result<()> {
    let mut tables: HashMap<String, Table> = HashMap::new();
    let mut graph = 0..0;
    fields(b, 0..b.len(), |f, p, _| {
        if f == 7 {
            graph = p;
        }
        Ok(())
    })?;
    fields(b, graph, |f, p, _| {
        if f != 5 {
            return Ok(());
        }
        let (mut t, mut name) = (Table::default(), String::new());
        fields(b, p, |f, p, n| {
            match f {
                2 => t.kind = n,
                4 => t.floats = p,
                5 => t.whole = p,
                8 => name = String::from_utf8_lossy(&b[p]).into_owned(),
                9 => t.raw = p,
                _ => {}
            }
            Ok(())
        })?;
        tables.insert(name, t);
        Ok(())
    })?;
    let mut done = 0;
    for (name, w) in &tables {
        let Some(of) = name.strip_suffix("_quantized") else {
            continue;
        };
        let (Some(scale), Some(zero)) = (
            tables.get(&format!("{of}_scale")),
            tables.get(&format!("{of}_zero_point")),
        ) else {
            return Err(ODD);
        };
        let at = if scale.raw.is_empty() {
            scale.floats.clone()
        } else {
            scale.raw.clone()
        };
        if w.raw.is_empty() || at.is_empty() || at.len() % 4 != 0 {
            return Err(ODD);
        }
        for i in at.step_by(4) {
            let f = f32::from_le_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]]) * 2.0;
            b[i..i + 4].copy_from_slice(&f.to_le_bytes());
        }
        // Where nothing is lies at another number. It stands as a byte, or as a number whose length must stay.
        let nought = if zero.raw.is_empty() {
            zero.whole.clone()
        } else {
            zero.raw.clone()
        };
        let was = match (nought.len(), zero.raw.is_empty()) {
            (0, _) => 0,
            (1, false) => u64::from(b[nought.start]),
            (_, true) => {
                let mut i = nought.start;
                let v = varint(b, &mut i)?;
                if i != nought.end {
                    return Err(ODD);
                }
                v
            }
            // One for each row: none of ours has that.
            _ => return Err(ODD),
        };
        match w.kind {
            BYTES => {
                let was = i32::try_from(was).ok().filter(|z| *z < 256).ok_or(ODD)?;
                let now = 128 + (was - 128).div_euclid(2);
                if !nought.is_empty() {
                    b[nought.start] = if zero.raw.is_empty() && was > 127 {
                        now as u8 | 128
                    } else {
                        now as u8
                    };
                }
                let of: Vec<u8> = (0..256)
                    .map(|x| {
                        (f64::from(now) + f64::from(x - was) / 2.0)
                            .round()
                            .clamp(64.0, 192.0) as u8
                    })
                    .collect();
                b[w.raw.clone()].iter_mut().for_each(|x| *x = of[usize::from(*x)]);
            }
            SIGNED if was == 0 => {
                b[w.raw.clone()]
                    .iter_mut()
                    .for_each(|x| *x = (f32::from(*x as i8) / 2.0).round() as i8 as u8);
            }
            _ => return Err(ODD),
        }
        done += 1;
    }
    if done == 0 {
        return Err(ODD);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn field(n: u8, body: &[u8]) -> Vec<u8> {
        let mut out = vec![n << 3 | 2];
        let mut len = body.len();
        while len > 127 {
            out.push(len as u8 | 128);
            len >>= 7;
        }
        out.push(len as u8);
        out.extend(body);
        out
    }

    fn table(name: &str, kind: u8, number: u8, body: &[u8]) -> Vec<u8> {
        field(
            5,
            &[vec![2 << 3, kind], field(8, name.as_bytes()), field(number, body)].concat(),
        )
    }

    #[test]
    fn a_model_says_the_same_with_numbers_half_as_large() {
        let all: Vec<u8> = (0..=255).collect();
        for zero in [0u8, 70, 127, 128, 129, 202, 255] {
            let z = if zero > 127 { vec![zero, 1] } else { vec![zero] };
            let graph = [
                table("a.weight_quantized", 2, 9, &all),
                table("a.weight_scale", 1, 4, &0.5f32.to_le_bytes()),
                table("a.weight_zero_point", 2, 5, &z),
                table("b_quantized", 3, 9, &all),
                table("b_scale", 1, 9, &3f32.to_le_bytes()),
                table("b_zero_point", 3, 5, &[0]),
                table("other", 1, 9, &all),
            ]
            .concat();
            let was = [vec![8, 7], field(7, &graph)].concat();
            let mut now = was.clone();
            halve(&mut now).unwrap();
            assert_eq!(now.len(), was.len());
            let find =
                |b: &[u8], what: &[u8]| b.windows(what.len()).position(|w| w == what).unwrap() + what.len();
            let at = find(&was, b"a.weight_quantized") + 3;
            let s = find(&was, b"a.weight_scale") + 2;
            assert_eq!(now[s..s + 4], 1f32.to_le_bytes());
            let p = find(&was, b"a.weight_zero_point") + 2;
            let nought = if zero > 127 {
                i32::from(now[p] & 127) + 128
            } else {
                i32::from(now[p])
            };
            for x in 0..256usize {
                let new = i32::from(now[at + x]);
                assert!((new - 128).abs() <= 64, "{x}: {new}");
                let (a, b) = ((x as i32 - i32::from(zero)) as f32 * 0.5, (new - nought) as f32);
                assert!((a - b).abs() <= 0.75, "{zero} {x}: {a} {b}");
            }
            let at = find(&was, b"b_quantized") + 3;
            assert_eq!((now[at + 127], now[at + 128]), (64, 192));
            assert_eq!(now[now.len() - 256..], all[..], "what has no scale stays");
        }
    }

    #[test]
    fn what_is_no_model_is_said() {
        for b in [&b""[..], b"no", &[0x3a, 200, 1, 2], &[0xff; 40]] {
            assert!(halve(&mut b.to_vec()).is_err());
        }
    }
}
