//! Words that are said, in videos and voice notes, with their times.
use crate::{CoreError, Result};
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use symphonia::core::audio::SampleBuffer;
use symphonia::core::codecs::DecoderOptions;
use symphonia::core::errors::Error as Sound;
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;
use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};

const RATE: usize = 16_000;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Said {
    pub ms: u64,
    pub text: String,
}

fn odd<E: std::fmt::Display>(e: E) -> CoreError {
    log::warn!("speech: {e}");
    CoreError::NotSupported("sound")
}

/// The sound of a file as one channel of 16,000 samples a second. `part` gets the samples of about half a
/// minute at a time, so that a long recording needs little memory.
pub fn decode(path: &Path, mut part: impl FnMut(&[f32]) -> Result<bool>) -> Result<()> {
    let s = MediaSourceStream::new(Box::new(std::fs::File::open(path)?), Default::default());
    let mut hint = Hint::new();
    if let Some(e) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(e);
    }
    let p = symphonia::default::get_probe()
        .format(&hint, s, &FormatOptions::default(), &MetadataOptions::default())
        .map_err(odd)?;
    let mut f = p.format;
    let track = f
        .tracks()
        .iter()
        .find(|t| {
            t.codec_params.sample_rate.is_some()
                && symphonia::default::get_codecs()
                    .get_codec(t.codec_params.codec)
                    .is_some()
        })
        .ok_or(CoreError::NotSupported("no sound"))?;
    let id = track.id;
    let mut d = symphonia::default::get_codecs()
        .make(&track.codec_params, &DecoderOptions::default())
        .map_err(odd)?;
    let mut out: Vec<f32> = Vec::with_capacity(RATE * 30);
    // Where the next sample to write lies between those that come in, and the sum of what is averaged.
    let (mut at, mut last) = (0f64, 0f32);
    loop {
        let packet = match f.next_packet() {
            Ok(p) => p,
            Err(Sound::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => break,
            Err(Sound::ResetRequired) => break,
            Err(e) => return Err(odd(e)),
        };
        if packet.track_id() != id {
            continue;
        }
        let a = match d.decode(&packet) {
            Ok(a) => a,
            Err(Sound::DecodeError(_)) => continue, // one broken packet does not spoil the rest
            Err(e) => return Err(odd(e)),
        };
        let spec = *a.spec();
        let n = spec.channels.count().max(1);
        let mut b = SampleBuffer::<f32>::new(a.capacity() as u64, spec);
        b.copy_interleaved_ref(a);
        let step = spec.rate as f64 / RATE as f64;
        let mono: Vec<f32> = b
            .samples()
            .chunks(n)
            .map(|c| c.iter().sum::<f32>() / n as f32)
            .collect();
        while at < mono.len() as f64 {
            let i = at as usize;
            // Averages what lies between two samples: high tones do not come back as low ones.
            let to = ((at + step).min(mono.len() as f64)) as usize;
            let v = if to > i + 1 {
                mono[i..to].iter().sum::<f32>() / (to - i) as f32
            } else {
                let k = (at - i as f64) as f32;
                let b = mono.get(i + 1).copied().unwrap_or(mono[i]);
                mono[i] * (1.0 - k) + b * k
            };
            last = v;
            out.push(v);
            at += step;
        }
        at -= mono.len() as f64;
        if out.len() >= RATE * 28 && quiet(&out) || out.len() >= RATE * 30 {
            if !part(&out)? {
                return Ok(());
            }
            out.clear();
        }
    }
    let _ = last;
    if !out.is_empty() {
        part(&out)?;
    }
    Ok(())
}

/// True when the last fifth of a second is quiet: a good place to cut.
fn quiet(s: &[f32]) -> bool {
    let t = &s[s.len().saturating_sub(RATE / 5)..];
    t.iter().map(|x| x * x).sum::<f32>() / (t.len().max(1) as f32) < 0.00002
}

/// How loud it is, as 60 bars from 0 to 1, and how long, for the wave on a card.
pub fn wave(path: &Path, bars: usize) -> Result<(Vec<f32>, u64)> {
    let mut loud: Vec<f32> = vec![];
    let mut n = 0u64;
    decode(path, |s| {
        n += s.len() as u64;
        loud.extend(
            s.chunks(RATE / 20)
                .map(|c| c.iter().fold(0f32, |m, x| m.max(x.abs()))),
        );
        Ok(true)
    })?;
    if loud.is_empty() {
        return Err(CoreError::NotSupported("no sound"));
    }
    let most = loud.iter().copied().fold(0.02f32, f32::max);
    let out = (0..bars)
        .map(|b| {
            let (a, z) = (b * loud.len() / bars, ((b + 1) * loud.len()).div_ceil(bars));
            let part = &loud[a..z.max(a + 1).min(loud.len())];
            (part.iter().sum::<f32>() / part.len().max(1) as f32 / most * 100.0).round() / 100.0
        })
        .collect();
    Ok((out, n * 1000 / RATE as u64))
}

pub struct Ear {
    c: WhisperContext,
}

impl Ear {
    pub fn new(model: &Path) -> Result<Ear> {
        whisper_rs::install_logging_hooks();
        let c = WhisperContext::new_with_params(model, WhisperContextParameters::default()).map_err(odd)?;
        Ok(Ear { c })
    }

    /// Everything that is said. The language is found by itself. Silence and music give nothing.
    pub fn hear(&self, path: &Path, stop: &Arc<AtomicBool>, mut said: impl FnMut(f32)) -> Result<Vec<Said>> {
        let mut out: Vec<Said> = vec![];
        let mut from = 0u64;
        let mut lang: Option<String> = None;
        decode(path, |s| {
            if stop.load(Ordering::Relaxed) {
                return Err(CoreError::Refused("stopped"));
            }
            let loud = s.iter().map(|x| x * x).sum::<f32>() / s.len().max(1) as f32;
            if loud > 0.000_001 {
                let mut st = self.c.create_state().map_err(odd)?;
                let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
                let threads = std::thread::available_parallelism()
                    .map(|n| n.get())
                    .unwrap_or(2)
                    .clamp(1, 4) as i32;
                p.set_n_threads(threads);
                p.set_print_progress(false);
                p.set_print_realtime(false);
                p.set_print_special(false);
                p.set_print_timestamps(false);
                p.set_suppress_blank(true);
                p.set_suppress_nst(true);
                p.set_language(Some(lang.as_deref().unwrap_or("auto")));
                let halt = stop.clone();
                p.set_abort_callback_safe(move || halt.load(Ordering::Relaxed));
                // Less than a second is filled up with silence, which it needs.
                let mut pcm = s.to_vec();
                pcm.resize(pcm.len().max(RATE + RATE / 10), 0.0);
                st.full(p, &pcm).map_err(|e| {
                    if stop.load(Ordering::Relaxed) {
                        CoreError::Refused("stopped")
                    } else {
                        odd(e)
                    }
                })?;
                if lang.is_none() {
                    lang = whisper_rs::get_lang_str(st.full_lang_id_from_state()).map(str::to_string);
                }
                for g in st.as_iter() {
                    let text = g.to_str_lossy().map(|t| t.trim().to_string()).unwrap_or_default();
                    if g.no_speech_probability() > 0.6 || !word(&text) {
                        continue;
                    }
                    let ms = from + g.start_timestamp().max(0) as u64 * 10;
                    if ms < from + s.len() as u64 * 1000 / RATE as u64 {
                        out.push(Said { ms, text });
                    }
                }
            }
            from += s.len() as u64 * 1000 / RATE as u64;
            said(from as f32);
            Ok(true)
        })?;
        Ok(tidy(out))
    }
}

/// `[Music]`, `(applause)` and lone signs are not words.
fn word(t: &str) -> bool {
    let bare = t.trim_matches(|c: char| !c.is_alphanumeric() && !matches!(c, '[' | '(' | '*' | '♪'));
    t.chars().any(char::is_alphanumeric) && !matches!(bare.chars().next(), Some('[' | '(' | '*' | '♪'))
}

/// On silence and music it likes to say one line again and again. Three times the same is nothing.
fn tidy(v: Vec<Said>) -> Vec<Said> {
    let mut out: Vec<Said> = vec![];
    let mut i = 0;
    while i < v.len() {
        let n = v[i..].iter().take_while(|x| x.text == v[i].text).count();
        if n < 3 {
            out.extend(v[i..i + n].iter().cloned());
        }
        i += n;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A WAV file with a tone, made here.
    pub fn tone(path: &Path, secs: f32, rate: u32, hz: f32, volume: f32) {
        let n = (secs * rate as f32) as u32;
        let mut b = Vec::with_capacity(44 + n as usize * 4);
        b.extend(b"RIFF");
        b.extend((36 + n * 4).to_le_bytes());
        b.extend(b"WAVEfmt ");
        b.extend(16u32.to_le_bytes());
        b.extend(1u16.to_le_bytes());
        b.extend(2u16.to_le_bytes());
        b.extend(rate.to_le_bytes());
        b.extend((rate * 4).to_le_bytes());
        b.extend(4u16.to_le_bytes());
        b.extend(16u16.to_le_bytes());
        b.extend(b"data");
        b.extend((n * 4).to_le_bytes());
        for i in 0..n {
            let v = ((i as f32 / rate as f32 * hz * std::f32::consts::TAU).sin() * volume * 32000.0) as i16;
            b.extend(v.to_le_bytes());
            b.extend(v.to_le_bytes());
        }
        std::fs::write(path, b).unwrap();
    }

    #[test]
    fn sound_is_read_in_parts_and_keeps_its_length() {
        let d = tempfile::tempdir().unwrap();
        for (rate, secs) in [(44_100, 65.0), (48_000, 3.0), (8_000, 2.5), (16_000, 1.0)] {
            let p = d.path().join("a.wav");
            tone(&p, secs, rate, 440.0, 0.5);
            let (mut n, mut parts) = (0, 0);
            decode(&p, |s| {
                n += s.len();
                parts += 1;
                assert!(s.len() < RATE * 31);
                Ok(true)
            })
            .unwrap();
            assert!((n as f32 / RATE as f32 - secs).abs() < 0.01, "{rate}: {n}");
            assert_eq!(parts, (secs / 30.0).ceil() as usize);
            let (w, ms) = wave(&p, 60).unwrap();
            assert!(
                w.len() == 60 && w.iter().all(|v| *v > 0.8) && (ms as f32 / 1000.0 - secs).abs() < 0.02,
                "{w:?} {ms}"
            );
        }
        std::fs::write(d.path().join("x.mp3"), "nothing").unwrap();
        assert!(decode(&d.path().join("x.mp3"), |_| Ok(true)).is_err());
    }

    #[test]
    fn what_is_no_word_goes() {
        let s = |t: &str| Said {
            ms: 0,
            text: t.into(),
        };
        assert_eq!(
            tidy(vec![
                s("a"),
                s("Thank you."),
                s("Thank you."),
                s("Thank you."),
                s("b"),
                s("b")
            ]),
            [s("a"), s("b"), s("b")]
        );
        assert!(
            word("Hello") && !word("[Music]") && !word("♪ la la ♪") && !word("...") && !word("(applause)")
        );
    }
}
