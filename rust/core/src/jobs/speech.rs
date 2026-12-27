//! Words that are said, in videos and voice notes, with their times.
use super::quick::{knows, Quick};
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

/// Whisper asks this now and then: whether it should stop.
///
/// # Safety
/// `stop` is a pointer to an `AtomicBool` that lives.
unsafe extern "C" fn halted(stop: *mut std::ffi::c_void) -> bool {
    // SAFETY: as promised above.
    unsafe { &*(stop as *const AtomicBool) }.load(Ordering::Relaxed)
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

/// Where the voice begins between two times, in milliseconds. The model likes to say that the first words begin with the
/// sound, however long nothing is said there: tapping them would play silence.
fn begins(s: &[f32], from: u64, to: u64) -> u64 {
    const STEP: usize = RATE / 50;
    let at = |ms: u64| (ms as usize * RATE / 1000).min(s.len());
    let part = &s[at(from)..at(to.max(from))];
    let loud: Vec<f32> = part.chunks(STEP).map(|c| c.iter().map(|x| x * x).sum()).collect();
    let most = loud.iter().copied().fold(0f32, f32::max);
    match loud.iter().position(|x| *x > most / 100.0) {
        // A short breath before the first word belongs to it.
        Some(n) if n >= 15 => from + n as u64 * 20,
        _ => from,
    }
}

/// True when the last fifth of a second is quiet: a good place to cut.
fn quiet(s: &[f32]) -> bool {
    let t = &s[s.len().saturating_sub(RATE / 5)..];
    t.iter().map(|x| x * x).sum::<f32>() / (t.len().max(1) as f32) < 0.00002
}

/// Whether somebody speaks: a voice comes and goes, and a room does not. The loud moments have to be twice as strong as the
/// quiet ones, and more than a rustle.
fn spoken(s: &[f32]) -> bool {
    let mut loud: Vec<f32> = s
        .chunks(RATE / 50)
        .map(|c| (c.iter().map(|x| x * x).sum::<f32>() / c.len() as f32).sqrt())
        .collect();
    loud.sort_by(f32::total_cmp);
    let at = |part: usize| loud.get(loud.len() * part / 100).copied().unwrap_or(0.0);
    at(92) > 0.003 && at(92) > at(20) * 2.0
}

/// What the better ear likes to hear in a hiss and in the noise of a street when nobody speaks.
fn noise(said: &[Said]) -> bool {
    const LIKED: &[&str] = &[
        "yeah",
        "yes",
        "okay",
        "ok",
        "thank you",
        "thanks",
        "great",
        "mm",
        "mmhmm",
        "hmm",
        "uh",
        "uhhuh",
        "um",
        "oh",
        "bye",
        "so",
        "i",
    ];
    said.iter().all(|s| {
        let bare: String = s
            .text
            .to_lowercase()
            .chars()
            .filter(|c| c.is_alphabetic() || *c == ' ')
            .collect();
        LIKED.contains(&bare.trim())
    })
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
    /// For the languages it knows, once it is here.
    quick: Option<Quick>,
}

/// What is known about a sound before it is heard. Nothing by default.
#[derive(Clone, Debug, Default)]
pub struct Expect {
    /// Its language, like `en`. A few words are too little to tell it from.
    lang: Option<String>,
    /// Words that are likely in it, written as they should come out.
    hint: Option<String>,
    /// How sentences that are likely may begin and end.
    phrases: Vec<String>,
}

impl Expect {
    /// Takes only what the model can use: a language it does not know, or none, is found by itself.
    pub fn of(lang: &str, hint: &str) -> Expect {
        let lang = lang.split(['-', '_']).next().unwrap_or("").to_lowercase();
        let known = lang.len() == 2
            && lang.chars().all(|c| c.is_ascii_lowercase())
            && whisper_rs::get_lang_id(&lang).is_some();
        let hint: String = hint.chars().filter(|c| *c != '\0').take(600).collect();
        Expect {
            lang: known.then_some(lang),
            hint: Some(hint).filter(|h| !h.trim().is_empty()),
            phrases: vec![],
        }
    }

    pub fn with(mut self, phrases: Vec<String>) -> Expect {
        self.phrases = phrases;
        self.phrases.truncate(600);
        self
    }
}

fn threads() -> usize {
    std::thread::available_parallelism()
        .map_or(2, |n| n.get())
        .clamp(1, 4)
}

/// Whether this processor has what whisper.cpp is made with, see `.cargo/config.toml`. Without it the whole app would stop.
pub fn can_hear() -> bool {
    #[cfg(target_arch = "x86_64")]
    let can = is_x86_feature_detected!("avx2")
        && is_x86_feature_detected!("fma")
        && is_x86_feature_detected!("f16c")
        && is_x86_feature_detected!("bmi2");
    #[cfg(not(target_arch = "x86_64"))]
    let can = true;
    can
}

impl Ear {
    pub fn new(model: &Path) -> Result<Ear> {
        if !can_hear() {
            return Err(CoreError::NotSupported("processor"));
        }
        whisper_rs::install_logging_hooks();
        let c = WhisperContext::new_with_params(model, WhisperContextParameters::default()).map_err(odd)?;
        Ok(Ear { c, quick: None })
    }

    /// Takes the better one, too.
    pub fn with(mut self, quick: Option<Quick>) -> Ear {
        self.quick = quick;
        self
    }

    /// The language that is spoken, found in the first half minute.
    fn language(&self, pcm: &[f32]) -> Result<Option<String>> {
        let mut st = self.c.create_state().map_err(odd)?;
        let n = threads();
        st.pcm_to_mel(pcm, n).map_err(odd)?;
        let (id, _) = st.lang_detect(0, n).map_err(odd)?;
        Ok(whisper_rs::get_lang_str(id).map(str::to_string))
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
            self.part(s, from, &mut lang, &Expect::default(), stop, &mut out)?;
            from += s.len() as u64 * 1000 / RATE as u64;
            said(from as f32);
            Ok(true)
        })?;
        Ok(tidy(out))
    }

    /// The words of up to half a minute of sound that begins at `from` milliseconds.
    fn part(
        &self,
        s: &[f32],
        from: u64,
        lang: &mut Option<String>,
        expect: &Expect,
        stop: &Arc<AtomicBool>,
        out: &mut Vec<Said>,
    ) -> Result<()> {
        let hint = expect.hint.as_deref();
        let loud = s.iter().map(|x| x * x).sum::<f32>() / s.len().max(1) as f32;
        // With a hint it would find those words in the hiss of a quiet room, too, and a command would be done that nobody gave.
        if loud > 0.000_001 && (hint.is_none() || self.quick.is_some() || spoken(s)) {
            // Less than a second is filled up with silence, which it needs.
            let mut pcm = s.to_vec();
            pcm.resize(pcm.len().max(RATE + RATE / 10), 0.0);
            if let Some(q) = &self.quick {
                if lang.is_none() {
                    *lang = self.language(&pcm)?;
                }
                if lang.as_deref().is_some_and(knows) {
                    let mut said = q.hear(&pcm, &expect.phrases, stop)?;
                    if noise(&said) && !spoken(s) {
                        said.clear();
                    }
                    out.extend(said.into_iter().map(|x| Said { ms: from + x.ms, ..x }));
                    return Ok(());
                }
            }
            let mut st = self.c.create_state().map_err(odd)?;
            let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
            p.set_n_threads(threads() as i32);
            p.set_print_progress(false);
            p.set_print_realtime(false);
            p.set_print_special(false);
            p.set_print_timestamps(false);
            p.set_suppress_blank(true);
            p.set_suppress_nst(true);
            p.set_language(Some(lang.as_deref().unwrap_or("auto")));
            if let Some(h) = hint {
                p.set_initial_prompt(h);
                // The model always looks at half a minute. For a few words a part of that is enough and takes less than half as long.
                // Below 768 it begins to say things twice.
                p.set_audio_ctx((s.len() / (RATE / 50) + 200).clamp(768, 1500) as i32);
                // Whoever waits for a command is better off with the first answer than with five tries.
                p.set_temperature_inc(0.0);
                p.set_max_tokens(64 + (s.len() / RATE * 8) as i32);
            }
            // Not `set_abort_callback_safe`: in 0.16 it reads its closure as another type than it wrote, and stops at random.
            // SAFETY: `stop` is borrowed until the end of this function, so it outlives `full`, which alone calls `halted`, and
            // an atomic may be read from any thread.
            unsafe {
                p.set_abort_callback(Some(halted));
                p.set_abort_callback_user_data(Arc::as_ptr(stop) as *mut std::ffi::c_void);
            }
            st.full(p, &pcm).map_err(|e| {
                if stop.load(Ordering::Relaxed) {
                    CoreError::Refused("stopped")
                } else {
                    odd(e)
                }
            })?;
            if lang.is_none() {
                *lang = whisper_rs::get_lang_str(st.full_lang_id_from_state()).map(str::to_string);
            }
            for g in st.as_iter() {
                let mut text = g.to_str_lossy().map(|t| t.trim().to_string()).unwrap_or_default();
                if hint.is_some() {
                    text = once(&text);
                }
                if g.no_speech_probability() > 0.6 || !word(&text) {
                    continue;
                }
                let at = |t: i64| t.max(0) as u64 * 10;
                let ms = from + begins(s, at(g.start_timestamp()), at(g.end_timestamp()));
                if ms < from + s.len() as u64 * 1000 / RATE as u64 {
                    out.push(Said { ms, text });
                }
            }
        }
        Ok(())
    }

    /// Ways to understand a short command, the likeliest first. That one is what `hear_samples` gives.
    pub fn hear_ways(&self, pcm: &[f32], expect: &Expect, stop: &Arc<AtomicBool>) -> Result<Vec<Vec<Said>>> {
        match (&self.quick, expect.lang.as_deref()) {
            (Some(q), Some(l)) if knows(l) && !expect.phrases.is_empty() && pcm.len() <= RATE * 30 => {
                let loud = pcm.iter().map(|x| x * x).sum::<f32>() / pcm.len().max(1) as f32;
                if loud <= 0.000_001 {
                    return Ok(vec![]);
                }
                let mut pcm = pcm.to_vec();
                pcm.resize(pcm.len().max(RATE + RATE / 10), 0.0);
                let mut ways = q.ways(&pcm, &expect.phrases, stop)?;
                if ways.first().is_some_and(|w| noise(w)) && !spoken(&pcm) {
                    ways.clear();
                }
                Ok(ways)
            }
            _ => Ok(vec![self.hear_samples(pcm, expect, stop)?]),
        }
    }

    /// The words of samples that are here already, as of a recording that goes on.
    pub fn hear_samples(&self, pcm: &[f32], expect: &Expect, stop: &Arc<AtomicBool>) -> Result<Vec<Said>> {
        let (mut out, mut lang) = (vec![], expect.lang.clone());
        for (n, s) in pcm.chunks(RATE * 30).enumerate() {
            self.part(s, n as u64 * 30_000, &mut lang, expect, stop, &mut out)?;
        }
        Ok(tidy(out))
    }
}

/// The sound of a WAV file that is still being written, from `from` milliseconds, and how long it is so far. What its
/// head says about its length is not true yet, so it is not asked.
pub fn so_far(path: &Path, from: u64) -> Result<(Vec<f32>, u64)> {
    use std::io::{Read, Seek, SeekFrom};
    let no = || CoreError::NotSupported("sound");
    let mut f = std::fs::File::open(path)?;
    let mut h = [0u8; 12];
    f.read_exact(&mut h).map_err(|_| no())?;
    if &h[..4] != b"RIFF" || &h[8..] != b"WAVE" {
        return Err(no());
    }
    let (mut rate, mut channels) = (0u32, 0u16);
    let start = loop {
        let mut c = [0u8; 8];
        f.read_exact(&mut c).map_err(|_| no())?;
        let n = u32::from_le_bytes([c[4], c[5], c[6], c[7]]);
        if &c[..4] == b"data" {
            break f.stream_position()?;
        }
        if &c[..4] == b"fmt " {
            let mut b = vec![0u8; n.clamp(16, 200) as usize];
            f.read_exact(&mut b).map_err(|_| no())?;
            channels = u16::from_le_bytes([b[2], b[3]]);
            rate = u32::from_le_bytes([b[4], b[5], b[6], b[7]]);
            if u16::from_le_bytes([b[14], b[15]]) != 16 {
                return Err(no());
            }
        } else {
            f.seek(SeekFrom::Current(n as i64))?;
        }
    };
    if rate == 0 || channels == 0 {
        return Err(no());
    }
    let frame = channels as u64 * 2;
    let end = f.metadata()?.len();
    let until = end.saturating_sub(start) / frame * 1000 / rate as u64;
    // At most ten minutes at once: more is not waited for on a page.
    let at = from.max(until.saturating_sub(600_000)) * rate as u64 / 1000 * frame;
    f.seek(SeekFrom::Start(start + at))?;
    let mut b = vec![];
    f.read_to_end(&mut b)?;
    let mono: Vec<f32> = b
        .chunks_exact(frame as usize)
        .map(|c| {
            c.as_chunks()
                .0
                .iter()
                .map(|x| i16::from_le_bytes(*x) as f32 / 32768.0)
                .sum::<f32>()
                / channels as f32
        })
        .collect();
    let step = rate as f64 / RATE as f64;
    let n = (mono.len() as f64 / step) as usize;
    let out = (0..n)
        .map(|i| {
            let a = (i as f64 * step) as usize;
            let z = (((i + 1) as f64 * step) as usize).clamp(a + 1, mono.len().max(a + 1));
            let part = &mono[a.min(mono.len())..z.min(mono.len())];
            part.iter().sum::<f32>() / part.len().max(1) as f32
        })
        .collect();
    Ok((out, until))
}

/// `[Music]`, `(applause)` and lone signs are not words.
fn word(t: &str) -> bool {
    let bare = t.trim_matches(|c: char| !c.is_alphanumeric() && !matches!(c, '[' | '(' | '*' | '♪'));
    t.chars().any(char::is_alphanumeric) && !matches!(bare.chars().next(), Some('[' | '(' | '*' | '♪'))
}

/// `Take a photo. Take a photo.` was said once: on a short sound the model likes to go round in a circle.
fn once(t: &str) -> String {
    let mut out: Vec<&str> = vec![];
    for s in t
        .split_inclusive(['.', '!', '?'])
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        // One word can be meant twice, and `12.50` is no end of a sentence.
        if s.contains(' ') && out.last() == Some(&s) {
            continue;
        }
        out.push(s);
    }
    if out.len() == t.split_inclusive(['.', '!', '?']).count() {
        return t.to_string();
    }
    out.join(" ")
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
    fn a_lone_thank_you_is_noise_and_a_command_is_none() {
        let said = |t: &[&str]| -> Vec<Said> {
            let one = |t: &&str| Said {
                ms: 0,
                text: t.to_string(),
            };
            t.iter().map(one).collect()
        };
        assert!(noise(&said(&["Thank you."])) && noise(&said(&["Yeah.", "Mm-hmm."])) && noise(&[]));
        assert!(!noise(&said(&["Undo that."])) && !noise(&said(&["Yeah.", "Take me home."])));
    }

    #[test]
    fn words_begin_where_somebody_speaks() {
        let mut s = vec![0.0005f32; 2 * RATE];
        s.extend((0..RATE).map(|i| (i as f32 * 0.1).sin() * 0.3));
        s.extend(vec![0.0; RATE]);
        assert_eq!(begins(&s, 0, 4000), 2000);
        assert_eq!(begins(&s, 1900, 4000), 1900, "that near is right already");
        assert_eq!(
            (
                begins(&s, 2500, 3000),
                begins(&s, 3500, 3400),
                begins(&s, 9000, 9900)
            ),
            (2500, 3500, 9000)
        );
        assert_eq!(begins(&vec![0.0; RATE], 0, 1000), 0);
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
        // A recording that goes on: its head says nothing about its length yet.
        let p = d.path().join("goes_on.wav");
        tone(&p, 3.0, 48_000, 440.0, 0.5);
        let mut b = std::fs::read(&p).unwrap();
        b[40..44].copy_from_slice(&[0; 4]);
        std::fs::write(&p, &b).unwrap();
        let (all, until) = so_far(&p, 0).unwrap();
        assert_eq!((all.len(), until), (3 * RATE, 3000));
        assert_eq!(so_far(&p, 2000).unwrap().0.len(), RATE);
        std::fs::write(d.path().join("x.mp3"), "nothing").unwrap();
        assert!(so_far(&d.path().join("x.mp3"), 0).is_err());
        assert!(decode(&d.path().join("x.mp3"), |_| Ok(true)).is_err());
    }

    #[test]
    fn only_what_the_model_can_use_is_expected() {
        let e = |l: &str, h: &str| {
            let e = Expect::of(l, h);
            (e.lang, e.hint)
        };
        assert_eq!(
            e("en", "Start a scan."),
            (Some("en".into()), Some("Start a scan.".into()))
        );
        assert_eq!(e("de-AT", " "), (Some("de".into()), None));
        assert_eq!(e("en_GB", "a\0b"), (Some("en".into()), Some("ab".into())));
        for odd in ["", "auto", "xx", "e\0", "english"] {
            assert_eq!(e(odd, "").0, None, "{odd:?}");
        }
        assert_eq!(e("", &"é".repeat(5000)).1.unwrap().chars().count(), 600);
    }

    #[test]
    fn a_room_is_no_voice() {
        let mut x = 7u32;
        let mut hiss = |n: usize, loud: f32| -> Vec<f32> {
            (0..n)
                .map(|_| {
                    x = x.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                    ((x >> 16) as f32 / 65_536.0 - 0.5) * loud
                })
                .collect()
        };
        for loud in [0.0, 0.002, 0.01, 0.1, 0.6] {
            assert!(!spoken(&hiss(3 * RATE, loud)), "{loud}");
        }
        // Three words of a third of a second in a room that hisses, and a word in a long silence.
        let mut s = vec![];
        for _ in 0..3 {
            s.extend(hiss(RATE / 3, 0.01));
            s.extend(hiss(RATE / 3, 0.1));
        }
        assert!(spoken(&s));
        let mut s = hiss(4 * RATE, 0.004);
        s.extend(hiss(RATE / 2, 0.06));
        assert!(spoken(&s));
        assert!(!spoken(&[]));
    }

    #[test]
    fn what_goes_round_in_a_circle_is_said_once() {
        assert_eq!(once("Take a photo. Take a photo. Take a photo."), "Take a photo.");
        for t in [
            "I spent 12.50 on lunch.",
            "No. No.",
            "Take a photo. Start a scan.",
            "Undo that",
            "",
        ] {
            assert_eq!(once(t), t);
        }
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
