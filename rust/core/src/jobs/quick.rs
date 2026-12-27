//! Hears speech in 25 languages of Europe with Parakeet TDT 0.6B v3 from NVIDIA. It makes less than half as many mistakes as the
//! small Whisper when somebody mumbles or a street is near, and it is faster, because it looks only at what was said and not always at
//! half a minute. Whisper stays for all other languages.
use super::speech::Said;
use crate::jobs::halve;
use crate::{CoreError, Result};
use rten::{Model, NodeId, ValueOrView};
use rten_tensor::prelude::*;
use rten_tensor::NdTensor;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

const RATE: usize = 16_000;
/// Samples from one look at the sound to the next, how many it looks at, and how many numbers come of it.
const STEP: usize = 160;
const LOOK: usize = 400;
const FFT: usize = 512;
const MELS: usize = 128;
/// One step of the model is this long.
const FRAME: u64 = 80;
/// The size of what the model remembers of the words so far.
const MEMORY: [usize; 3] = [2, 1, 640];
/// So many ways to understand it are followed at once.
const WIDE: usize = 4;
/// So many next bits of words are tried for each of them.
const TRIED: usize = 6;
/// How much likelier each bit of a phrase is that somebody may say here. With 2 and more it hears them where nobody says them. Found with
/// 100 recordings of people and 67 spoken commands, see `docs/findings.md`.
const LEAN: f32 = 1.4;

/// What it knows. The first one is what yfme speaks itself.
const KNOWS: &[&str] = &[
    "en", "bg", "hr", "cs", "da", "nl", "et", "fi", "fr", "de", "el", "hu", "it", "lv", "lt", "mt", "pl",
    "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk",
];

pub fn knows(lang: &str) -> bool {
    KNOWS.contains(&lang)
}

fn odd<E: std::fmt::Display>(e: E) -> CoreError {
    log::warn!("quick: {e}");
    CoreError::NotSupported("sound")
}

/// The bits of words it writes with. The number of a bit is its line.
struct Bits {
    all: Vec<String>,
    of: HashMap<String, u32>,
    score: Vec<f32>,
}

impl Bits {
    fn read(text: &str) -> Result<Bits> {
        let (mut all, mut of, mut score) = (vec![], HashMap::new(), vec![]);
        for (n, line) in text.lines().enumerate() {
            let (bit, s) = line.rsplit_once('\t').ok_or(CoreError::Damaged)?;
            of.insert(bit.to_string(), n as u32);
            all.push(bit.to_string());
            score.push(s.trim().parse().map_err(odd)?);
        }
        Ok(Bits { all, of, score })
    }

    /// A phrase in its bits: the two neighbours that belong together most are joined, until none do.
    fn cut(&self, phrase: &str) -> Vec<u32> {
        let mut p: Vec<String> = format!("\u{2581}{}", phrase.trim().replace(' ', "\u{2581}"))
            .chars()
            .map(String::from)
            .collect();
        loop {
            let mut best: Option<(f32, usize)> = None;
            for i in 0..p.len().saturating_sub(1) {
                if let Some(n) = self.of.get(&format!("{}{}", p[i], p[i + 1])) {
                    let s = self.score[*n as usize];
                    if best.is_none_or(|b| s > b.0) {
                        best = Some((s, i));
                    }
                }
            }
            let Some((_, i)) = best else { break };
            let next = p.remove(i + 1);
            p[i].push_str(&next);
        }
        // A letter that it does not have ends the phrase: the rest would not follow the beginning.
        p.iter().map_while(|b| self.of.get(b).copied()).collect()
    }
}

/// The phrases that may be said, as one tree. A way to understand something gets a little for each bit that goes on with one, and gives
/// it back when the phrase does not go on.
#[derive(Default)]
struct Phrases {
    next: Vec<HashMap<u32, usize>>,
    /// What was given up to here.
    given: Vec<f32>,
    whole: Vec<bool>,
    /// The longest end of this that is a beginning of another phrase.
    back: Vec<usize>,
}

impl Phrases {
    fn of(bits: &Bits, phrases: &[String]) -> Phrases {
        let mut t = Phrases::default();
        t.add();
        for p in phrases {
            let mut c = p.chars();
            let upper = c
                .next()
                .map(|f| f.to_uppercase().chain(c).collect::<String>())
                .unwrap_or_default();
            for say in [p.clone(), upper] {
                let mut at = 0;
                for b in bits.cut(&say) {
                    at = match t.next[at].get(&b) {
                        Some(n) => *n,
                        None => {
                            let n = t.add();
                            t.given[n] = t.given[at] + LEAN;
                            t.next[at].insert(b, n);
                            n
                        }
                    };
                }
                t.whole[at] = at != 0;
            }
        }
        let mut todo: VecDeque<usize> = t.next[0].values().copied().collect();
        while let Some(a) = todo.pop_front() {
            let after: Vec<(u32, usize)> = t.next[a].iter().map(|(k, v)| (*k, *v)).collect();
            for (k, b) in after {
                let mut f = t.back[a];
                while f != 0 && !t.next[f].contains_key(&k) {
                    f = t.back[f];
                }
                t.back[b] = t.next[f].get(&k).copied().unwrap_or(0);
                todo.push_back(b);
            }
        }
        t
    }

    fn add(&mut self) -> usize {
        self.next.push(HashMap::new());
        self.given.push(0.0);
        self.whole.push(false);
        self.back.push(0);
        self.next.len() - 1
    }

    /// Where the bit `k` leads from `at`, what of it stays given, and what it is worth.
    fn step(&self, at: usize, stays: f32, k: u32) -> (usize, f32, f32) {
        let mut a = at;
        while a != 0 && !self.next[a].contains_key(&k) {
            a = self.back[a];
        }
        let to = self.next[a].get(&k).copied().unwrap_or(0);
        let worth = self.given[to] - (self.given[at] - stays);
        let stays = if self.whole[to] {
            self.given[to]
        } else if to == 0 || a != at {
            0.0
        } else {
            stays
        };
        (to, stays, worth)
    }

    /// What was given for a phrase that did not go to its end.
    fn owed(&self, at: usize, stays: f32) -> f32 {
        self.given[at] - stays
    }
}

/// One way to understand it so far.
#[derive(Clone)]
struct Way {
    score: f32,
    /// What the model remembered before the last bit.
    memory: std::rc::Rc<Memory>,
    at: usize,
    stays: f32,
    /// Bits in this step of time.
    here: usize,
    /// The step in which each bit came.
    when: Vec<u32>,
}

struct Memory(NdTensor<f32, 3>, NdTensor<f32, 3>);
type Ways = HashMap<Vec<u32>, Way>;

struct Io {
    a: NodeId,
    b: NodeId,
}

pub struct Quick {
    listen: Model,
    remember: Model,
    choose: Model,
    listen_in: Io,
    remember_in: Io,
    memory_in: Io,
    choose_in: Io,
    bits: Bits,
    mels: Vec<(usize, Vec<f32>)>,
}

/// On a phone the file itself is the memory: the system may let go of it when it needs room, and does not end yfme for it. A computer
/// reads it, because Windows removes no file that is used so.
fn open(path: &Path, half: bool) -> Result<Model> {
    if half {
        let mut b = std::fs::read(path)?;
        halve::halve(&mut b)?;
        return Model::load(b).map_err(odd);
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    {
        // SAFETY: the file lies in yfme's own folder. Nothing writes into it after its hash was checked; it is only removed, which
        // does not change what is mapped.
        unsafe { Model::load_mmap(path) }.map_err(odd)
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    Model::load_file(path).map_err(odd)
}

impl Quick {
    pub const FILES: [&'static str; 4] = [
        "quick-words.txt",
        "quick-choose.onnx",
        "quick-remember.onnx",
        "quick-listen.onnx",
    ];

    pub fn new(dir: &Path) -> Result<Quick> {
        Self::with(dir, halve::needed())
    }

    /// `half`: with weights of 7 bits, which every processor can work with.
    pub fn with(dir: &Path, half: bool) -> Result<Quick> {
        let [words, choose, remember, listen] = Self::FILES.map(|f| dir.join(f));
        let bits = Bits::read(&std::fs::read_to_string(words)?)?;
        let (listen, remember, choose) = (open(&listen, half)?, open(&remember, half)?, open(&choose, half)?);
        let io = |m: &Model, a: &str, b: &str| -> Result<Io> {
            Ok(Io {
                a: m.node_id(a).map_err(odd)?,
                b: m.node_id(b).map_err(odd)?,
            })
        };
        Ok(Quick {
            listen_in: io(&listen, "audio_signal", "length")?,
            remember_in: io(&remember, "targets", "target_length")?,
            memory_in: io(&remember, "states.1", "onnx::Slice_3")?,
            choose_in: io(&choose, "encoder_outputs", "decoder_outputs")?,
            listen,
            remember,
            choose,
            bits,
            mels: mels(),
        })
    }

    /// What is said in up to half a minute of sound, with the milliseconds where each sentence begins.
    pub fn hear(&self, pcm: &[f32], phrases: &[String], stop: &AtomicBool) -> Result<Vec<Said>> {
        let ways = self.ways(pcm, phrases, stop)?;
        Ok(ways.into_iter().next().unwrap_or_default())
    }

    /// The same, and after the likeliest way to understand it a few others.
    pub fn ways(&self, pcm: &[f32], phrases: &[String], stop: &AtomicBool) -> Result<Vec<Vec<Said>>> {
        let (x, n) = look(pcm, &self.mels);
        let x = NdTensor::from_data([1, MELS, n], x);
        let len = NdTensor::from_data([1], vec![n as i32]);
        let out = self.listen.output_ids();
        let input: Vec<(NodeId, ValueOrView)> = vec![
            (self.listen_in.a, x.view().into()),
            (self.listen_in.b, len.view().into()),
        ];
        let [h] = self.listen.run_n(input, [out[0]], None).map_err(odd)?;
        let h: NdTensor<f32, 3> = h.try_into().map_err(odd)?;
        let t = Phrases::of(&self.bits, phrases);
        let ways = self.understand(&h, &t, stop)?;
        let mut had = std::collections::HashSet::new();
        Ok(ways
            .iter()
            .map(|(b, w)| write(&self.bits, b, w))
            // Another comma is no other way to understand it.
            .filter(|said| {
                let bare = said.iter().flat_map(|s| s.text.chars());
                had.insert(
                    bare.filter(|c| c.is_alphanumeric())
                        .flat_map(char::to_lowercase)
                        .collect::<String>(),
                )
            })
            .take(WIDE + 1)
            .collect())
    }

    fn after(&self, last: u32, m: &Memory) -> Result<(NdTensor<f32, 3>, std::rc::Rc<Memory>)> {
        let k = NdTensor::from_data([1, 1], vec![last as i32]);
        let n = NdTensor::from_data([1], vec![1i32]);
        let o = self.remember.output_ids();
        let input: Vec<(NodeId, ValueOrView)> = vec![
            (self.remember_in.a, k.view().into()),
            (self.remember_in.b, n.view().into()),
            (self.memory_in.a, m.0.view().into()),
            (self.memory_in.b, m.1.view().into()),
        ];
        let [d, a, b] = self
            .remember
            .run_n(input, [o[0], o[2], o[3]], None)
            .map_err(odd)?;
        Ok((
            d.try_into().map_err(odd)?,
            std::rc::Rc::new(Memory(a.try_into().map_err(odd)?, b.try_into().map_err(odd)?)),
        ))
    }

    /// Bits and the steps they came in, the likeliest first. Every way goes on by itself: after each bit the model says how many steps
    /// to go, so the ways that are furthest behind go first.
    fn understand(
        &self,
        h: &NdTensor<f32, 3>,
        t: &Phrases,
        stop: &AtomicBool,
    ) -> Result<Vec<(Vec<u32>, Vec<u32>)>> {
        let none = self.bits.all.len() as u32;
        let [_, wide, n] = h.shape();
        let empty = || NdTensor::zeros(MEMORY);
        let first = Way {
            score: 0.0,
            memory: std::rc::Rc::new(Memory(empty(), empty())),
            at: 0,
            stays: 0.0,
            here: 0,
            when: vec![],
        };
        let mut known: HashMap<Vec<u32>, (NdTensor<f32, 3>, std::rc::Rc<Memory>)> = HashMap::new();
        let mut waiting: BTreeMap<usize, Ways> = BTreeMap::from([(0, Ways::from([(vec![], first)]))]);
        let mut done = Ways::new();
        while let Some((now, mut ways)) = waiting.pop_first() {
            if stop.load(Ordering::Relaxed) {
                return Err(CoreError::Refused("stopped"));
            }
            let sound = NdTensor::from_data(
                [1, wide, 1],
                (0..wide).map(|i| h[[0, i, now]]).collect::<Vec<f32>>(),
            );
            // Several bits can come in one step.
            while !ways.is_empty() {
                let mut top: Vec<(Vec<u32>, Way)> = std::mem::take(&mut ways).into_iter().collect();
                top.sort_by(|a, b| b.1.score.total_cmp(&a.1.score));
                top.truncate(WIDE);
                for (bits, w) in top {
                    if !known.contains_key(&bits) {
                        let last = bits.last().copied().unwrap_or(none);
                        known.insert(bits.clone(), self.after(last, &w.memory)?);
                    }
                    let (d, memory) = &known[&bits];
                    let input: Vec<(NodeId, ValueOrView)> = vec![
                        (self.choose_in.a, sound.view().into()),
                        (self.choose_in.b, d.view().into()),
                    ];
                    let [z] = self
                        .choose
                        .run_n(input, [self.choose.output_ids()[0]], None)
                        .map_err(odd)?;
                    let z: Vec<f32> = z
                        .into_tensor::<f32>()
                        .ok_or(CoreError::NoModel)?
                        .iter()
                        .copied()
                        .collect();
                    if z.len() <= none as usize + 1 {
                        return Err(CoreError::NoModel);
                    }
                    let likely = log_soft(&z[..=none as usize]);
                    let steps = log_soft(&z[none as usize + 1..]);
                    let go = (0..steps.len()).fold(0, |a, b| if steps[b] > steps[a] { b } else { a });
                    let mut put = |to: usize, bits: Vec<u32>, w: Way| {
                        let into = if to == now {
                            &mut ways
                        } else if to >= n {
                            &mut done
                        } else {
                            waiting.entry(to).or_default()
                        };
                        match into.get_mut(&bits) {
                            // The same words on another way: both count for them.
                            Some(o) => {
                                let both = add_logs(o.score, w.score);
                                if w.score > o.score {
                                    *o = w;
                                }
                                o.score = both;
                            }
                            None => {
                                into.insert(bits, w);
                            }
                        }
                    };
                    for k in best_of(&likely[..none as usize], TRIED)
                        .into_iter()
                        .chain(t.next[w.at].keys().copied().filter(|k| {
                            // A phrase that has begun may go on with what is less likely, and one may begin.
                            likely[*k as usize] > if w.at == 0 { -7.0 } else { -9.0 }
                        }))
                        .collect::<std::collections::BTreeSet<u32>>()
                    {
                        let (at, stays, worth) = t.step(w.at, w.stays, k);
                        let go = if go == 0 && w.here >= 4 { 1 } else { go };
                        let mut b = bits.clone();
                        b.push(k);
                        let mut when = w.when.clone();
                        when.push(now as u32);
                        put(
                            now + go,
                            b,
                            Way {
                                score: w.score + likely[k as usize] + steps[go] + worth,
                                memory: memory.clone(),
                                at,
                                stays,
                                here: if go == 0 { w.here + 1 } else { 0 },
                                when,
                            },
                        );
                    }
                    let go = go.max(1);
                    put(
                        now + go,
                        bits,
                        Way {
                            score: w.score + likely[none as usize] + steps[go],
                            here: 0,
                            ..w
                        },
                    );
                }
            }
            // Ways far behind the best ones never win any more.
            let mut all: Vec<f32> = waiting
                .values()
                .flat_map(|w| w.values().map(|w| w.score))
                .collect();
            if all.len() > WIDE * 2 {
                all.sort_by(|a, b| b.total_cmp(a));
                let least = all[WIDE * 2 - 1];
                waiting.retain(|_, w| {
                    w.retain(|_, w| w.score >= least);
                    !w.is_empty()
                });
                known.retain(|bits, _| waiting.values().any(|w| w.contains_key(bits)));
            }
        }
        let worth = |w: &Way| w.score - t.owed(w.at, w.stays);
        let mut all: Vec<_> = done.into_iter().collect();
        all.sort_by(|a, b| worth(&b.1).total_cmp(&worth(&a.1)));
        all.truncate(WIDE * 8);
        Ok(all.into_iter().map(|(b, w)| (b, w.when)).collect())
    }
}

/// Sentences out of bits. A long one is cut where somebody takes a breath.
fn write(b: &Bits, bits: &[u32], when: &[u32]) -> Vec<Said> {
    let mut out: Vec<Said> = vec![];
    let mut now = String::new();
    let mut from = 0;
    let mut last = 0;
    let mut end = |now: &mut String, from: u32| {
        let text = std::mem::take(now).trim().to_string();
        if text.chars().any(char::is_alphanumeric) {
            out.push(Said {
                ms: (from as u64 * FRAME).saturating_sub(FRAME),
                text,
            });
        }
    };
    for (k, t) in bits.iter().zip(when) {
        let bit = &b.all[*k as usize];
        if bit.starts_with('<') && bit.ends_with('>') {
            continue;
        }
        let begins = bit.starts_with('\u{2581}');
        let over = now.ends_with(['.', '?', '!']) || now.len() > 90 && t.saturating_sub(last) > 6;
        if begins && over {
            end(&mut now, from);
        }
        if now.is_empty() {
            from = *t;
        }
        now.push_str(&bit.replace('\u{2581}', " "));
        last = *t;
    }
    end(&mut now, from);
    out
}

fn add_logs(a: f32, b: f32) -> f32 {
    let m = a.max(b);
    m + ((a - m).exp() + (b - m).exp()).ln()
}

fn log_soft(z: &[f32]) -> Vec<f32> {
    let m = z.iter().copied().fold(f32::MIN, f32::max);
    let s = m + z.iter().map(|x| (x - m).exp()).sum::<f32>().ln();
    z.iter().map(|x| x - s).collect()
}

fn best_of(v: &[f32], n: usize) -> Vec<u32> {
    let mut i: Vec<u32> = (0..v.len() as u32).collect();
    let by = |a: &u32, b: &u32| v[*b as usize].total_cmp(&v[*a as usize]);
    if n < i.len() {
        i.select_nth_unstable_by(n, by);
        i.truncate(n);
    }
    i
}

/// Which tones each of the 128 numbers adds up, and how much of each: from the first tone on.
fn mels() -> Vec<(usize, Vec<f32>)> {
    let mel = |f: f64| {
        if f < 1000.0 {
            f * 3.0 / 200.0
        } else {
            15.0 + (f / 1000.0).ln() * 27.0 / 6.4f64.ln()
        }
    };
    let tone = |m: f64| {
        if m < 15.0 {
            m * 200.0 / 3.0
        } else {
            1000.0 * ((m - 15.0) * 6.4f64.ln() / 27.0).exp()
        }
    };
    let top = mel(RATE as f64 / 2.0);
    let edge = |i: usize| tone(top * i as f64 / (MELS + 1) as f64);
    (0..MELS)
        .map(|i| {
            let (a, b, c) = (edge(i), edge(i + 1), edge(i + 2));
            let all: Vec<f32> = (0..=FFT / 2)
                .map(|k| {
                    let f = k as f64 * RATE as f64 / FFT as f64;
                    let w = ((f - a) / (b - a)).min((c - f) / (c - b)).max(0.0);
                    (w * 2.0 / (c - a)) as f32
                })
                .collect();
            let from = all.iter().position(|x| *x > 0.0).unwrap_or(0);
            let to = all.iter().rposition(|x| *x > 0.0).map_or(from, |x| x + 1);
            (from, all[from..to].to_vec())
        })
        .collect()
}

/// The sound as the model sees it: 128 numbers for each hundredth of a second, one row for each number. How loud it is all in all
/// makes no difference.
fn look(pcm: &[f32], mels: &[(usize, Vec<f32>)]) -> (Vec<f32>, usize) {
    use std::f32::consts::PI;
    let mut x = vec![0f32; FFT / 2];
    x.extend((0..pcm.len()).map(|i| pcm[i] - if i == 0 { 0.0 } else { 0.97 * pcm[i - 1] }));
    x.resize(x.len() + FFT / 2, 0.0);
    let n = pcm.len() / STEP + 1;
    let edge = (FFT - LOOK) / 2;
    let window: Vec<f32> = (0..FFT)
        .map(|i| {
            if (edge..edge + LOOK).contains(&i) {
                0.5 - 0.5 * (2.0 * PI * (i - edge) as f32 / (LOOK - 1) as f32).cos()
            } else {
                0.0
            }
        })
        .collect();
    let turn: Vec<(f32, f32)> = (0..FFT / 2)
        .map(|i| (-2.0 * PI * i as f32 / FFT as f32).sin_cos())
        .map(|(s, c)| (c, s))
        .collect();
    let mut out = vec![0f32; MELS * n];
    let (mut re, mut im) = ([0f32; FFT], [0f32; FFT]);
    for t in 0..n {
        for (i, w) in window.iter().enumerate() {
            let to = i.reverse_bits() >> (usize::BITS - FFT.trailing_zeros());
            re[to] = x.get(t * STEP + i).copied().unwrap_or(0.0) * w;
            im[to] = 0.0;
        }
        let mut len = 2;
        while len <= FFT {
            for a in (0..FFT).step_by(len) {
                for k in 0..len / 2 {
                    let (c, s) = turn[k * FFT / len];
                    let (p, q) = (a + k, a + k + len / 2);
                    let (r, i) = (re[q] * c - im[q] * s, re[q] * s + im[q] * c);
                    (re[q], im[q]) = (re[p] - r, im[p] - i);
                    (re[p], im[p]) = (re[p] + r, im[p] + i);
                }
            }
            len *= 2;
        }
        for (m, (from, w)) in mels.iter().enumerate() {
            let sum: f32 = w
                .iter()
                .enumerate()
                .map(|(i, w)| w * (re[from + i] * re[from + i] + im[from + i] * im[from + i]))
                .sum();
            out[m * n + t] = (sum + 2f32.powi(-24)).ln();
        }
    }
    for row in out.chunks_exact_mut(n) {
        let mean = row.iter().sum::<f32>() / n as f32;
        let sd = (row.iter().map(|v| (v - mean) * (v - mean)).sum::<f32>() / (n - 1).max(1) as f32).sqrt();
        row.iter_mut().for_each(|v| *v = (*v - mean) / (sd + 1e-5));
    }
    (out, n)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bits() -> Bits {
        let all = "<blk>\t0\n\u{2581}\t-9\ns\t-9\na\t-9\nv\t-9\ne\t-9\nt\t-9\nk\t-9\n\u{2581}s\t-3\n\u{2581}sa\t-4\nve\t-5\n\u{2581}save\t-6\n\u{2581}t\t-3\nS\t-9\n\u{2581}S\t-8\n";
        Bits::read(all).unwrap()
    }

    #[test]
    fn a_phrase_is_cut_as_the_model_writes_it() {
        let b = bits();
        let said = |p: &str| -> Vec<String> { b.cut(p).iter().map(|k| b.all[*k as usize].clone()).collect() };
        assert_eq!(said("save"), ["\u{2581}save"]);
        assert_eq!(said("tas"), ["\u{2581}t", "a", "s"]);
        // It ends where a letter is not known.
        assert_eq!(said("saxe"), ["\u{2581}sa"]);
        assert!(Bits::read("no score").is_err());
    }

    #[test]
    fn what_a_phrase_was_worth_goes_when_it_does_not_go_on() {
        let b = bits();
        let t = Phrases::of(&b, &["tas".into()]);
        let k = |s: &str| b.of[s];
        let (at, stays, one) = t.step(0, 0.0, k("\u{2581}t"));
        assert_eq!((stays, one), (0.0, LEAN));
        let (_, _, back) = t.step(at, stays, k("v"));
        assert_eq!(one + back, 0.0);
        assert_eq!(t.owed(at, stays), LEAN);
        // To its end it stays.
        let (at, stays, two) = t.step(at, stays, k("a"));
        let (at, stays, three) = t.step(at, stays, k("s"));
        assert_eq!(t.owed(at, stays), 0.0);
        let (at, stays, after) = t.step(at, stays, k("v"));
        assert_eq!((at, stays, after), (0, 0.0, 0.0));
        assert!((one + two + three - 3.0 * LEAN).abs() < 1e-5);
    }

    #[test]
    fn a_tone_is_seen_where_it_is_and_loudness_makes_no_difference() {
        let m = mels();
        let s: Vec<f32> = (0..RATE)
            .map(|i| {
                let on = if i > RATE / 2 { 0.3 } else { 0.0 };
                on * (i as f32 * 1000.0 * std::f32::consts::TAU / RATE as f32).sin()
            })
            .collect();
        let (x, n) = look(&s, &m);
        assert_eq!((n, x.len()), (101, 101 * MELS));
        let row = |hz: f32| {
            let bin = (hz * FFT as f32 / RATE as f32).round() as usize;
            m.iter()
                .position(|(f, w)| (*f..f + w.len()).contains(&bin) && w[bin - f] > 0.005)
                .unwrap()
        };
        let at = |r: usize, t: usize| x[r * n + t];
        assert!(at(row(1000.0), 80) > 0.8 && at(row(1000.0), 20) < -0.8);
        let quiet: Vec<f32> = s.iter().map(|v| v * 0.1 + 0.0).collect();
        let (y, _) = look(&quiet, &m);
        assert!((y[row(1000.0) * n + 80] - at(row(1000.0), 80)).abs() < 0.2);
    }

    #[test]
    fn sentences_begin_where_they_are_said() {
        let q = |bits: &[&str], when: &[u32]| -> Vec<(u64, String)> {
            let all = "<blk>\t0\n\u{2581}Save\t0\n\u{2581}it\t0\n.\t0\n\u{2581}Go\t0\n?\t0\n<x>\t0\n";
            let b = Bits::read(all).unwrap();
            let k: Vec<u32> = bits.iter().map(|x| b.of[*x]).collect();
            write(&b, &k, when).into_iter().map(|s| (s.ms, s.text)).collect()
        };
        assert_eq!(
            q(
                &["<x>", "\u{2581}Save", "\u{2581}it", ".", "\u{2581}Go", "?"],
                &[1, 5, 7, 8, 30, 31]
            ),
            [(320, "Save it.".into()), (2320, "Go?".into())]
        );
        assert_eq!(q(&["."], &[3]), []);
    }
}
