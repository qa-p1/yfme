//! Streams often come as MPEG transport streams or as bare AAC, which photo galleries and most players on
//! phones refuse. This puts H.264 pictures and AAC sound into a fragmented MP4, without re-encoding.
//! Anything else inside is `CannotRepack`, and the caller keeps the file as it came.

use anyhow::{bail, Result};
use std::fs::File;
use std::io::{BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::path::Path;

const PACKET: usize = 188;
/// The clock of a transport stream.
const CLOCK: u64 = 90_000;
const WRAP: u64 = 1 << 33;
/// A step in time larger than this is a cut to another stream, not a gap.
const JUMP: u64 = 10 * CLOCK;

#[derive(Debug, thiserror::Error)]
#[error("this stream cannot be put into an MP4 as it is")]
pub struct CannotRepack;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Sort {
    Transport,
    /// AAC frames one after another, each piece with an ID3 tag in front.
    Aac,
}

/// What a finished part really is, by its first bytes.
pub fn sort_of(path: &Path) -> Option<Sort> {
    let mut b = vec![0u8; 64 * 1024];
    let n = read_full(&mut File::open(path).ok()?, &mut b).ok()?;
    let b = &b[..n];
    if n > PACKET * 2 && b[0] == 0x47 && b[PACKET] == 0x47 && b[PACKET * 2] == 0x47 {
        return Some(Sort::Transport);
    }
    let at = id3_len(b).unwrap_or(0);
    let h = Adts::read(b.get(at..)?)?;
    let next = b.get(at + h.len..)?;
    (id3_len(next).is_some() || Adts::read(next).is_some()).then_some(Sort::Aac)
}

/// The earliest time in the file, on the stream's own clock.
pub fn first_time(path: &Path) -> Result<Option<u64>> {
    let mut first: Option<u64> = None;
    let mut units = 0;
    read_units(path, &mut |u| {
        if let Some(t) = u.dts {
            first = Some(first.map_or(t, |f| f.min(t)));
        }
        units += 1;
        Ok(units < 64)
    })?;
    Ok(first)
}

/// Writes `src` to `out` as a fragmented MP4. `base` is the moment that becomes zero, so that picture and
/// sound from two files stay in step.
pub fn to_mp4(src: &Path, out: &Path, base: u64) -> Result<()> {
    let mut w = Writer::new(File::create(out)?, base);
    read_units(src, &mut |u| {
        w.take(u)?;
        Ok(true)
    })?;
    w.finish()
}

// ---- reading ----

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Codec {
    Avc,
    Aac,
}

struct Unit {
    codec: Codec,
    pts: Option<u64>,
    dts: Option<u64>,
    data: Vec<u8>,
    /// Which streams the file says it has, as far as it is known.
    all: [bool; 2],
}

struct Pid {
    id: u16,
    codec: Codec,
    data: Vec<u8>,
}

fn read_full(r: &mut impl Read, b: &mut [u8]) -> std::io::Result<usize> {
    let mut n = 0;
    while n < b.len() {
        match r.read(&mut b[n..])? {
            0 => break,
            k => n += k,
        }
    }
    Ok(n)
}

/// Hands every packet of picture or sound to `f`, until it says false.
fn read_units(path: &Path, f: &mut dyn FnMut(Unit) -> Result<bool>) -> Result<()> {
    match sort_of(path) {
        Some(Sort::Transport) => read_transport(path, f),
        Some(Sort::Aac) => read_aac(path, f),
        None => bail!(CannotRepack),
    }
}

fn read_transport(path: &Path, f: &mut dyn FnMut(Unit) -> Result<bool>) -> Result<()> {
    let mut r = BufReader::with_capacity(1 << 20, File::open(path)?);
    let mut p = [0u8; PACKET];
    let mut pmt: Option<u16> = None;
    let mut pids: Vec<Pid> = vec![];
    while read_full(&mut r, &mut p)? == PACKET {
        if p[0] != 0x47 {
            // Pieces are cut at packets. If one was not, look for the next packet.
            let Some(skip) = p.iter().skip(1).position(|b| *b == 0x47) else {
                continue;
            };
            r.seek(SeekFrom::Current(skip as i64 + 1 - PACKET as i64))?;
            continue;
        }
        let start = p[1] & 0x40 != 0;
        let id = u16::from_be_bytes([p[1] & 0x1f, p[2]]);
        if p[3] & 0x10 == 0 || p[3] & 0xc0 != 0 {
            continue;
        }
        let at = if p[3] & 0x20 != 0 { 5 + p[4] as usize } else { 4 };
        let Some(body) = p.get(at..) else { continue };
        if id == 0 && start {
            pmt = read_pat(body).or(pmt);
            continue;
        }
        if Some(id) == pmt && start {
            let Some(found) = read_pmt(body)? else { continue };
            for (id, codec) in found {
                if !pids.iter().any(|x| x.codec == codec) {
                    pids.push(Pid {
                        id,
                        codec,
                        data: vec![],
                    });
                } else if let Some(x) = pids.iter_mut().find(|x| x.codec == codec) {
                    x.id = id;
                }
            }
            continue;
        }
        let all = has(&pids);
        let Some(x) = pids.iter_mut().find(|x| x.id == id) else {
            continue;
        };
        if start && !x.data.is_empty() {
            let whole = std::mem::take(&mut x.data);
            if let Some(u) = unit(x.codec, whole, all) {
                if !f(u)? {
                    return Ok(());
                }
            }
        }
        if start || !x.data.is_empty() {
            x.data.extend_from_slice(body);
        }
    }
    let all = has(&pids);
    for x in pids {
        if let Some(u) = unit(x.codec, x.data, all) {
            if !f(u)? {
                break;
            }
        }
    }
    Ok(())
}

fn has(pids: &[Pid]) -> [bool; 2] {
    [Codec::Avc, Codec::Aac].map(|c| pids.iter().any(|x| x.codec == c))
}

fn read_pat(b: &[u8]) -> Option<u16> {
    let t = b.get(1 + *b.first()? as usize..)?;
    let end = 3 + section_len(t)?.checked_sub(4)?;
    t.get(8..end)?
        .as_chunks()
        .0
        .iter()
        .find(|[a, b, _, _]| *a != 0 || *b != 0)
        .map(|[_, _, c, d]| u16::from_be_bytes([c & 0x1f, *d]))
}

fn section_len(t: &[u8]) -> Option<usize> {
    Some(u16::from_be_bytes([*t.get(1)? & 0x0f, *t.get(2)?]) as usize)
}

fn read_pmt(b: &[u8]) -> Result<Option<Vec<(u16, Codec)>>> {
    let parsed = (|| {
        let t = b.get(1 + *b.first()? as usize..)?;
        let end = (3 + section_len(t)?.checked_sub(4)?).min(t.len());
        let mut at = 12 + (u16::from_be_bytes([*t.get(10)? & 0x0f, *t.get(11)?]) as usize);
        let mut out = vec![];
        while at + 5 <= end {
            let id = u16::from_be_bytes([t[at + 1] & 0x1f, t[at + 2]]);
            out.push((t[at], id));
            at += 5 + u16::from_be_bytes([t[at + 3] & 0x0f, t[at + 4]]) as usize;
        }
        Some(out)
    })();
    let Some(list) = parsed else { return Ok(None) };
    let mut out = vec![];
    for (kind, id) in list {
        match kind {
            0x1b => out.push((id, Codec::Avc)),
            0x0f => out.push((id, Codec::Aac)),
            // Other pictures and sounds. Leaving one out would lose something without a word.
            0x01..=0x04 | 0x10 | 0x11 | 0x24 | 0x42 | 0x80..=0x87 | 0xc1 | 0xc2 | 0xcf | 0xdb => {
                bail!(CannotRepack)
            }
            _ => {}
        }
    }
    Ok(Some(out))
}

fn unit(codec: Codec, mut b: Vec<u8>, all: [bool; 2]) -> Option<Unit> {
    if b.len() < 9 || b[..3] != [0, 0, 1] {
        return None;
    }
    let time = |b: &[u8]| -> Option<u64> {
        let b = b.get(..5)?;
        Some(
            ((b[0] as u64 >> 1) & 7) << 30
                | (b[1] as u64) << 22
                | (b[2] as u64 >> 1) << 15
                | (b[3] as u64) << 7
                | b[4] as u64 >> 1,
        )
    };
    let pts = (b[7] & 0x80 != 0).then(|| time(&b[9..])).flatten();
    let dts = (b[7] & 0x40 != 0).then(|| time(b.get(14..)?)).flatten().or(pts);
    let long = u16::from_be_bytes([b[4], b[5]]) as usize;
    if long > 0 {
        b.truncate(6 + long);
    }
    let at = (9 + b[8] as usize).min(b.len());
    b.drain(..at);
    Some(Unit {
        codec,
        pts,
        dts,
        data: b,
        all,
    })
}

fn read_aac(path: &Path, f: &mut dyn FnMut(Unit) -> Result<bool>) -> Result<()> {
    let mut r = BufReader::with_capacity(1 << 20, File::open(path)?);
    let mut buf: Vec<u8> = vec![];
    let mut time: Option<u64> = None;
    let mut more = true;
    let all = [false, true];
    loop {
        if more && buf.len() < 64 * 1024 {
            let mut b = vec![0u8; 256 * 1024];
            let n = read_full(&mut r, &mut b)?;
            more = n == b.len();
            buf.extend_from_slice(&b[..n]);
        }
        if let Some(n) = id3_len(&buf) {
            time = id3_time(&buf[..n.min(buf.len())]).or(time);
            buf.drain(..n.min(buf.len()));
            continue;
        }
        // Everything up to the next tag, or what is there now.
        let mut at = 0;
        while let Some(h) = buf.get(at..).and_then(Adts::read) {
            if at + h.len > buf.len() {
                break;
            }
            at += h.len;
            if at > 32 * 1024 || buf.get(at..).is_some_and(|b| id3_len(b).is_some()) {
                break;
            }
        }
        if at == 0 {
            return Ok(());
        }
        let u = Unit {
            codec: Codec::Aac,
            pts: time,
            dts: time,
            data: buf.drain(..at).collect(),
            all,
        };
        time = None;
        if !f(u)? {
            return Ok(());
        }
    }
}

fn id3_len(b: &[u8]) -> Option<usize> {
    let h = b.get(..10)?;
    if &h[..3] != b"ID3" || h[6..10].iter().any(|x| x & 0x80 != 0) {
        return None;
    }
    let n = h[6..10].iter().fold(0usize, |n, x| n << 7 | *x as usize);
    Some(10 + n)
}

fn id3_time(b: &[u8]) -> Option<u64> {
    const NAME: &[u8] = b"com.apple.streaming.transportStreamTimestamp\0";
    let at = b.windows(NAME.len()).position(|w| w == NAME)? + NAME.len();
    let t = b.get(at..at + 8)?;
    Some(t.iter().fold(0u64, |n, x| n << 8 | *x as u64) & (WRAP - 1))
}

struct Adts {
    head: usize,
    len: usize,
    config: [u8; 2],
    rate: u32,
    channels: u8,
}

impl Adts {
    fn read(b: &[u8]) -> Option<Adts> {
        const RATES: [u32; 13] = [
            96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
        ];
        let h = b.get(..7)?;
        if h[0] != 0xff || h[1] & 0xf6 != 0xf0 {
            return None;
        }
        let (object, r) = ((h[2] >> 6) + 1, h[2] >> 2 & 0xf);
        let channels = (h[2] & 1) << 2 | h[3] >> 6;
        let len = (h[3] as usize & 3) << 11 | (h[4] as usize) << 3 | h[5] as usize >> 5;
        let head = if h[1] & 1 == 0 { 9 } else { 7 };
        if len <= head {
            return None;
        }
        Some(Adts {
            head,
            len,
            config: [object << 3 | r >> 1, (r & 1) << 7 | channels << 3],
            rate: *RATES.get(r as usize)?,
            channels,
        })
    }
}

// ---- writing ----

struct Sample {
    dts: u64,
    cts: u32,
    key: bool,
    data: Vec<u8>,
}

#[derive(Default)]
struct Video {
    sps: Vec<u8>,
    pps: Vec<u8>,
    clock: Clock,
    samples: Vec<Sample>,
    step: u64,
}

#[derive(Default)]
struct Sound {
    config: Option<([u8; 2], u32, u8)>,
    clock: Clock,
    rest: Vec<u8>,
    /// Where the next frame starts, in samples of sound.
    next: Option<u64>,
    samples: Vec<(u64, Vec<u8>)>,
}

/// Follows a clock that starts again after 26 hours and jumps where two streams meet.
#[derive(Default)]
struct Clock {
    last: Option<u64>,
    shift: i128,
}

impl Clock {
    fn at(&mut self, t: u64, step: u64) -> u64 {
        let mut v = t as i128 + self.shift;
        if let Some(last) = self.last {
            let last = last as i128;
            while v + (WRAP as i128) / 2 < last {
                self.shift += WRAP as i128;
                v += WRAP as i128;
            }
            if (v - last).abs() > JUMP as i128 {
                self.shift += last + step as i128 - v;
                v = last + step as i128;
            }
        }
        let v = v.max(0) as u64;
        self.last = Some(self.last.map_or(v, |l| l.max(v)));
        v
    }
}

struct Writer {
    out: BufWriter<File>,
    base: u64,
    pos: u64,
    started: bool,
    seq: u32,
    all: [bool; 2],
    video: Video,
    sound: Sound,
}

impl Writer {
    fn new(f: File, base: u64) -> Writer {
        Writer {
            out: BufWriter::with_capacity(1 << 20, f),
            base,
            pos: 0,
            started: false,
            seq: 0,
            all: [false; 2],
            video: Video {
                step: CLOCK / 30,
                ..Default::default()
            },
            sound: Sound::default(),
        }
    }

    fn take(&mut self, u: Unit) -> Result<()> {
        self.all = [self.all[0] || u.all[0], self.all[1] || u.all[1]];
        match u.codec {
            Codec::Avc => self.picture(u),
            Codec::Aac => self.hear(u),
        }
    }

    fn picture(&mut self, u: Unit) -> Result<()> {
        let v = &mut self.video;
        let (mut data, mut key, mut shown) = (Vec::with_capacity(u.data.len() + 16), false, false);
        for n in nals(&u.data) {
            match n[0] & 0x1f {
                7 if v.sps.is_empty() => v.sps = n.to_vec(),
                8 if v.pps.is_empty() => v.pps = n.to_vec(),
                // Another picture size in the middle, as with an advertisement: one MP4 track cannot hold it.
                7 if v.sps != n => bail!(CannotRepack),
                8 if v.pps != n => bail!(CannotRepack),
                7..=9 | 12 => continue,
                t => {
                    // A new start: a key picture, or the note that decoding can begin here.
                    key |= t == 5 || (t == 6 && n.get(1) == Some(&6));
                    shown |= (1..=5).contains(&t);
                    data.extend_from_slice(&(n.len() as u32).to_be_bytes());
                    data.extend_from_slice(n);
                }
            }
        }
        if data.is_empty() {
            return Ok(());
        }
        let Some(dts) = u.dts else {
            // The rest of a picture that was cut in two.
            if let Some(s) = v.samples.last_mut() {
                s.data.extend(data);
            }
            return Ok(());
        };
        // Nothing can be shown before the first key picture.
        if !shown || (!key && v.clock.last.is_none()) {
            return Ok(());
        }
        let was = v.clock.last;
        let mut t = v.clock.at(dts, v.step);
        if let Some(was) = was {
            t = t.max(was + 1);
            v.clock.last = Some(t);
            v.step = (t - was).min(CLOCK);
        }
        let cts = u.pts.map_or(0, |p| (p + WRAP - dts) % WRAP).min(JUMP) as u32;
        let first = v.samples.first().map_or(t, |s| s.dts);
        if (key && t > first + CLOCK) || t > first + 6 * CLOCK {
            self.flush(false)?;
        }
        self.video.samples.push(Sample {
            dts: t,
            cts,
            key,
            data,
        });
        Ok(())
    }

    fn hear(&mut self, u: Unit) -> Result<()> {
        let s = &mut self.sound;
        let left = s.rest.len();
        s.rest.extend(u.data);
        let mut at = 0;
        let mut told = u.pts;
        while at < s.rest.len() {
            let Some(h) = Adts::read(&s.rest[at..]) else {
                if s.rest.len() - at < 9 {
                    break;
                }
                at += 1;
                continue;
            };
            if at + h.len > s.rest.len() {
                break;
            }
            if h.channels == 0 {
                bail!(CannotRepack);
            }
            match s.config {
                None => s.config = Some((h.config, h.rate, h.channels)),
                Some((c, ..)) if c != h.config => bail!(CannotRepack),
                _ => {}
            }
            let rate = h.rate as u64;
            // The time belongs to the first frame that starts in this packet.
            if at >= left {
                if let Some(p) = told.take() {
                    let t = s.clock.at(p, 1024 * CLOCK / rate) * rate / CLOCK;
                    let expected = *s.next.get_or_insert(t);
                    // Small steps are rounding. A real hole is kept, so that the sound stays in step.
                    if t > expected + rate / 10 {
                        s.next = Some(t);
                    }
                }
            }
            let t = s.next.unwrap_or(0);
            s.samples.push((t, s.rest[at + h.head..at + h.len].to_vec()));
            s.next = Some(t + 1024);
            at += h.len;
        }
        s.rest.drain(..at);
        if !self.all[0] && self.sound.samples.len() >= 200 {
            self.flush(false)?;
        }
        Ok(())
    }

    /// Writes what is complete as one fragment for each track.
    fn flush(&mut self, last: bool) -> Result<()> {
        if !self.started {
            let waits = (self.all[0] && self.video.samples.is_empty())
                || (self.all[1] && self.sound.config.is_none());
            // Half a minute without a sound that was announced: there is none.
            let long = match (self.video.samples.first(), self.video.samples.last()) {
                (Some(a), Some(b)) => b.dts - a.dts > 30 * CLOCK,
                _ => self.sound.samples.len() > 1500,
            };
            if waits && !long && !last {
                return Ok(());
            }
            // Never a film that lost its picture on the way.
            if self.all[0] && self.video.samples.is_empty() {
                bail!(CannotRepack);
            }
            self.all[1] = self.sound.config.is_some();
            if self.all == [false; 2] {
                bail!(CannotRepack);
            }
            let head = self.head()?;
            self.put(&head)?;
            self.started = true;
        }
        let video = std::mem::take(&mut self.video.samples);
        if self.all[0] && !video.is_empty() {
            let end = if last { None } else { self.video.clock.last };
            let mut rows = Vec::with_capacity(video.len());
            for (i, s) in video.iter().enumerate() {
                let next = video.get(i + 1).map(|n| n.dts).or(end).unwrap_or(0);
                let long = if next > s.dts {
                    next - s.dts
                } else {
                    self.video.step
                };
                rows.push([
                    long as u32,
                    s.data.len() as u32,
                    if s.key { 0x0200_0000 } else { 0x0101_0000 },
                    s.cts,
                ]);
            }
            let at = video[0].dts.saturating_sub(self.base);
            self.fragment(1, at, &rows, video.iter().map(|s| s.data.as_slice()))?;
        }
        let sound = std::mem::take(&mut self.sound.samples);
        if let (true, Some((_, rate, _)), false) = (self.all[1], self.sound.config, sound.is_empty()) {
            let end = self.sound.next.unwrap_or(0);
            let base = self.base * rate as u64 / CLOCK;
            let mut rows = Vec::with_capacity(sound.len());
            for (i, (t, d)) in sound.iter().enumerate() {
                let next = sound.get(i + 1).map_or(end, |n| n.0);
                rows.push([next.saturating_sub(*t) as u32, d.len() as u32, 0x0200_0000, 0]);
            }
            let at = sound[0].0.saturating_sub(base);
            let id = if self.all[0] { 2 } else { 1 };
            self.fragment(id, at, &rows, sound.iter().map(|s| s.1.as_slice()))?;
        }
        Ok(())
    }

    fn finish(mut self) -> Result<()> {
        self.flush(true)?;
        self.out.flush()?;
        Ok(())
    }

    fn put(&mut self, b: &[u8]) -> Result<()> {
        self.out.write_all(b)?;
        self.pos += b.len() as u64;
        Ok(())
    }

    fn fragment<'a>(
        &mut self,
        id: u32,
        at: u64,
        rows: &[[u32; 4]],
        data: impl Iterator<Item = &'a [u8]>,
    ) -> Result<()> {
        self.seq += 1;
        let make = |offset: u32| {
            let mut run = be(&[rows.len() as u32, offset]);
            for r in rows {
                run.extend(be(r));
            }
            let traf = [
                full(b"tfhd", 0, 0x02_0000, &be(&[id])),
                full(b"tfdt", 1, 0, &at.to_be_bytes()),
                full(b"trun", 0, 0xf01, &run),
            ]
            .concat();
            boxed(
                b"moof",
                &[full(b"mfhd", 0, 0, &be(&[self.seq])), boxed(b"traf", &traf)].concat(),
            )
        };
        let moof = make(make(0).len() as u32 + 8);
        let size: u64 = rows.iter().map(|r| r[1] as u64).sum();
        self.put(&moof)?;
        self.put(&be(&[u32::try_from(size + 8)?]))?;
        self.put(b"mdat")?;
        for d in data {
            self.put(d)?;
        }
        Ok(())
    }

    fn head(&self) -> Result<Vec<u8>> {
        let mut traks = vec![];
        let mut trex = vec![];
        let mut add = |t: Vec<u8>| {
            let id = traks.len() as u32 + 1;
            trex.extend(full(b"trex", 0, 0, &be(&[id, 1, 0, 0, 0])));
            traks.push(t);
        };
        if self.all[0] {
            let v = &self.video;
            let (w, h) = size(&v.sps).ok_or(CannotRepack)?;
            if v.pps.is_empty() || v.sps.len() < 4 {
                bail!(CannotRepack);
            }
            let mut c = vec![1, v.sps[1], v.sps[2], v.sps[3], 0xff, 0xe1];
            c.extend((v.sps.len() as u16).to_be_bytes());
            c.extend(&v.sps);
            c.push(1);
            c.extend((v.pps.len() as u16).to_be_bytes());
            c.extend(&v.pps);
            let mut e = be(&[0, 1, 0, 0, 0, 0]);
            e.extend((w as u16).to_be_bytes());
            e.extend((h as u16).to_be_bytes());
            e.extend(be(&[0x0048_0000, 0x0048_0000, 0]));
            e.extend(1u16.to_be_bytes());
            e.extend([0u8; 32]);
            e.extend([0, 0x18, 0xff, 0xff]);
            e.extend(boxed(b"avcC", &c));
            let head = full(b"vmhd", 0, 1, &[0; 8]);
            add(trak(1, CLOCK as u32, (w, h), b"vide", &head, &boxed(b"avc1", &e)));
        }
        if let (true, Some((config, rate, channels))) = (self.all[1], self.sound.config) {
            let id = if self.all[0] { 2 } else { 1 };
            let mut d = vec![3, 25, 0, 0, 0, 4, 17, 0x40, 0x15, 0, 0, 0];
            d.extend(be(&[0, 0]));
            d.extend([5, 2, config[0], config[1], 6, 1, 2]);
            let mut e = be(&[0, 1, 0, 0]);
            e.extend((channels as u16).to_be_bytes());
            e.extend([0, 16, 0, 0, 0, 0]);
            e.extend(be(&[rate << 16]));
            e.extend(full(b"esds", 0, 0, &d));
            let head = full(b"smhd", 0, 0, &[0; 4]);
            add(trak(id, rate, (0, 0), b"soun", &head, &boxed(b"mp4a", &e)));
        }
        let mut mvhd = be(&[0, 0, 1000, 0, 0x0001_0000, 0x0100_0000, 0, 0]);
        mvhd.extend(be(&MATRIX));
        mvhd.extend([0u8; 24]);
        mvhd.extend(be(&[traks.len() as u32 + 1]));
        let mut moov = full(b"mvhd", 0, 0, &mvhd);
        moov.extend(traks.concat());
        moov.extend(boxed(b"mvex", &trex));
        let mut out = boxed(b"ftyp", b"isom\0\0\x02\0isomiso6avc1mp41");
        out.extend(boxed(b"moov", &moov));
        Ok(out)
    }
}

const MATRIX: [u32; 9] = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000];

fn trak(id: u32, scale: u32, (w, h): (u32, u32), kind: &[u8; 4], head: &[u8], entry: &[u8]) -> Vec<u8> {
    let volume = if kind == b"soun" { 0x0100_0000 } else { 0 };
    let mut tkhd = be(&[0, 0, id, 0, 0, 0, 0, 0, volume]);
    tkhd.extend(be(&MATRIX));
    tkhd.extend(be(&[w << 16, h << 16]));
    let mut hdlr = be(&[0]);
    hdlr.extend(kind);
    hdlr.extend([0u8; 13]);
    let dref = full(b"dref", 0, 0, &[be(&[1]), full(b"url ", 0, 1, &[])].concat());
    let stbl = [
        full(b"stsd", 0, 0, &[be(&[1]), entry.to_vec()].concat()),
        full(b"stts", 0, 0, &be(&[0])),
        full(b"stsc", 0, 0, &be(&[0])),
        full(b"stsz", 0, 0, &be(&[0, 0])),
        full(b"stco", 0, 0, &be(&[0])),
    ]
    .concat();
    let minf = [head.to_vec(), boxed(b"dinf", &dref), boxed(b"stbl", &stbl)].concat();
    let mdia = [
        full(b"mdhd", 0, 0, &be(&[0, 0, scale, 0, 0x55c4_0000])),
        full(b"hdlr", 0, 0, &hdlr),
        boxed(b"minf", &minf),
    ]
    .concat();
    boxed(
        b"trak",
        &[full(b"tkhd", 0, 3, &tkhd), boxed(b"mdia", &mdia)].concat(),
    )
}

fn be(v: &[u32]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_be_bytes()).collect()
}

fn boxed(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    let mut v = be(&[body.len() as u32 + 8]);
    v.extend(kind);
    v.extend(body);
    v
}

fn full(kind: &[u8; 4], version: u8, flags: u32, body: &[u8]) -> Vec<u8> {
    boxed(
        kind,
        &[be(&[(version as u32) << 24 | flags]), body.to_vec()].concat(),
    )
}

/// The parts of a picture between the `00 00 01` marks.
fn nals(b: &[u8]) -> Vec<&[u8]> {
    let mut marks = vec![];
    let mut i = 0;
    while i + 3 <= b.len() {
        if b[i + 2] > 1 {
            i += 3;
        } else if b[i..i + 3] == [0, 0, 1] {
            marks.push(i);
            i += 3;
        } else {
            i += 1;
        }
    }
    let mut out = vec![];
    for (n, at) in marks.iter().enumerate() {
        let end = marks.get(n + 1).copied().unwrap_or(b.len());
        let mut x = &b[at + 3..end];
        while let [head @ .., 0] = x {
            x = head;
        }
        if !x.is_empty() {
            out.push(x);
        }
    }
    out
}

struct Bits {
    data: Vec<u8>,
    at: usize,
}

impl Bits {
    fn bit(&mut self) -> Option<u32> {
        let b = *self.data.get(self.at / 8)?;
        let v = b >> (7 - self.at % 8) & 1;
        self.at += 1;
        Some(v as u32)
    }
    fn bits(&mut self, n: u32) -> Option<u32> {
        (0..n).try_fold(0u32, |v, _| Some(v << 1 | self.bit()?))
    }
    fn ue(&mut self) -> Option<u32> {
        let mut n = 0;
        while self.bit()? == 0 {
            n += 1;
            if n > 31 {
                return None;
            }
        }
        Some(((1u64 << n) - 1) as u32 + self.bits(n)?)
    }
    fn se(&mut self) -> Option<i32> {
        let v = self.ue()? as i64;
        Some(if v % 2 == 0 { -(v / 2) } else { v / 2 + 1 } as i32)
    }
}

/// Width and height out of an H.264 sequence header.
fn size(sps: &[u8]) -> Option<(u32, u32)> {
    let mut data = vec![];
    let mut zeros = 0;
    for &b in sps.get(1..)? {
        if zeros >= 2 && b == 3 {
            zeros = 0;
            continue;
        }
        zeros = if b == 0 { zeros + 1 } else { 0 };
        data.push(b);
    }
    let mut r = Bits { data, at: 0 };
    let profile = r.bits(8)?;
    r.bits(16)?;
    r.ue()?;
    let mut chroma = 1;
    if matches!(
        profile,
        100 | 110 | 122 | 244 | 44 | 83 | 86 | 118 | 128 | 138 | 139 | 134 | 135
    ) {
        chroma = r.ue()?;
        if chroma == 3 {
            r.bit()?;
        }
        r.ue()?;
        r.ue()?;
        r.bit()?;
        if r.bit()? == 1 {
            for i in 0..if chroma == 3 { 12 } else { 8 } {
                if r.bit()? == 1 {
                    let (mut last, mut next) = (8i32, 8i32);
                    for _ in 0..if i < 6 { 16 } else { 64 } {
                        if next != 0 {
                            next = (last + r.se()? + 256) % 256;
                        }
                        if next != 0 {
                            last = next;
                        }
                    }
                }
            }
        }
    }
    r.ue()?;
    match r.ue()? {
        0 => {
            r.ue()?;
        }
        1 => {
            r.bit()?;
            r.se()?;
            r.se()?;
            for _ in 0..r.ue()?.min(255) {
                r.se()?;
            }
        }
        _ => {}
    }
    r.ue()?;
    r.bit()?;
    let w = r.ue()?.checked_add(1)?.checked_mul(16)?;
    let map = r.ue()?.checked_add(1)?;
    let frames = r.bit()?;
    if frames == 0 {
        r.bit()?;
    }
    r.bit()?;
    let h = map.checked_mul(16)?.checked_mul(2 - frames)?;
    let (mut cut_w, mut cut_h) = (0, 0);
    if r.bit()? == 1 {
        let (l, ri, t, b) = (r.ue()?, r.ue()?, r.ue()?, r.ue()?);
        let x = if chroma == 1 || chroma == 2 { 2 } else { 1 };
        let y = if chroma == 1 { 2 } else { 1 } * (2 - frames);
        cut_w = l.checked_add(ri)?.checked_mul(x)?;
        cut_h = t.checked_add(b)?.checked_mul(y)?;
    }
    let (w, h) = (w.checked_sub(cut_w)?, h.checked_sub(cut_h)?);
    (w > 0 && h > 0 && w <= 16384 && h <= 16384).then_some((w, h))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::mp4mux;

    // Made with ffmpeg from its own test picture and tone: 3 seconds, 75 pictures, 128 by 96.
    const BOTH: &[u8] = include_bytes!("../../tests/data/both.ts");
    const PICTURE: &[u8] = include_bytes!("../../tests/data/picture.ts");
    const SOUND: &[u8] = include_bytes!("../../tests/data/sound.aac");

    fn count(b: &[u8], what: &[u8]) -> usize {
        b.windows(what.len()).filter(|w| *w == what).count()
    }

    #[test]
    fn a_transport_stream_becomes_an_mp4_with_picture_and_sound() {
        let d = tempfile::tempdir().unwrap();
        let (from, to, last) = (d.path().join("a"), d.path().join("b.mp4"), d.path().join("c.mp4"));
        std::fs::write(&from, BOTH).unwrap();
        assert_eq!(sort_of(&from), Some(Sort::Transport));
        let base = first_time(&from).unwrap().unwrap();
        to_mp4(&from, &to, base).unwrap();
        assert!(mp4mux::is_fragmented(&to));
        mp4mux::merge(&[&to], &last).unwrap();
        let b = std::fs::read(&last).unwrap();
        assert_eq!(
            (count(&b, b"trak"), count(&b, b"avcC"), count(&b, b"esds")),
            (2, 1, 1)
        );
        // The length of the whole, in thousandths, stands behind the name, the version and two dates.
        let at = b.windows(4).position(|w| w == b"mvhd").unwrap() + 20;
        let ms = u32::from_be_bytes(b[at..at + 4].try_into().unwrap());
        assert!((2950..3100).contains(&ms), "{ms}");
    }

    #[test]
    fn picture_and_sound_from_two_files_are_joined() {
        let d = tempfile::tempdir().unwrap();
        let p = |n: &str| d.path().join(n);
        std::fs::write(p("v"), PICTURE).unwrap();
        std::fs::write(p("a"), SOUND).unwrap();
        assert_eq!(sort_of(&p("a")), Some(Sort::Aac));
        to_mp4(&p("v"), &p("v.mp4"), first_time(&p("v")).unwrap().unwrap()).unwrap();
        to_mp4(&p("a"), &p("a.mp4"), 0).unwrap();
        mp4mux::merge(&[&p("v.mp4"), &p("a.mp4")], &p("o.mp4")).unwrap();
        let b = std::fs::read(p("o.mp4")).unwrap();
        assert_eq!(
            (count(&b, b"trak"), count(&b, b"avcC"), count(&b, b"esds")),
            (2, 1, 1)
        );
    }

    #[test]
    fn pieces_of_sound_with_tags_between_them_are_one_sound() {
        let mut tagged = vec![];
        let name = b"PRIV\0\0\0\x35\0\0com.apple.streaming.transportStreamTimestamp\0";
        for t in [900_000u64, 1_170_000] {
            tagged.extend(b"ID3\x04\0\0\0\0\0\x3f");
            tagged.extend(name);
            tagged.extend(t.to_be_bytes());
            tagged.extend(SOUND);
        }
        let d = tempfile::tempdir().unwrap();
        let (from, to) = (d.path().join("a"), d.path().join("b.mp4"));
        std::fs::write(&from, &tagged).unwrap();
        assert_eq!(first_time(&from).unwrap(), Some(900_000));
        to_mp4(&from, &to, 900_000).unwrap();
        let mut sizes = 0;
        let mut at = 0;
        while let Some(h) = Adts::read(&SOUND[at..]) {
            sizes += h.len - h.head;
            at += h.len;
        }
        let mut f = File::open(&to).unwrap();
        let data: u64 = mp4mux::scan_top(&mut f)
            .unwrap()
            .iter()
            .filter(|b| &b.kind == b"mdat")
            .map(|b| b.size - b.header)
            .sum();
        assert_eq!(data, 2 * sizes as u64, "every frame, and no tag");
    }

    #[test]
    fn what_it_does_not_know_is_refused_and_not_cut() {
        let d = tempfile::tempdir().unwrap();
        let (from, to) = (d.path().join("a"), d.path().join("b"));
        // The same stream, saying that its picture is HEVC.
        let mut other = BOTH.to_vec();
        let pmt = other
            .windows(5)
            .position(|w| w == [0x1b, 0xe1, 0x00, 0xf0, 0x00])
            .unwrap();
        for at in (pmt % PACKET..other.len()).step_by(PACKET) {
            if other[at..].starts_with(&[0x1b, 0xe1, 0x00, 0xf0, 0x00]) {
                other[at] = 0x24;
            }
        }
        std::fs::write(&from, &other).unwrap();
        let e = to_mp4(&from, &to, 0).unwrap_err();
        assert!(e.downcast_ref::<CannotRepack>().is_some());
        std::fs::write(&from, b"<html>no film here</html>").unwrap();
        assert_eq!(sort_of(&from), None);
        // Cut anywhere, it never panics.
        for n in (0..BOTH.len()).step_by(997) {
            std::fs::write(&from, &BOTH[n..]).unwrap();
            let _ = to_mp4(&from, &to, 0);
            std::fs::write(&from, &BOTH[..n]).unwrap();
            let _ = to_mp4(&from, &to, 0);
        }
    }

    #[test]
    fn a_clock_goes_on_after_its_end_and_over_a_cut() {
        let mut c = Clock::default();
        assert_eq!(c.at(WRAP - 3000, 3000), WRAP - 3000);
        assert_eq!(c.at(0, 3000), WRAP);
        assert_eq!(c.at(3000, 3000), WRAP + 3000);
        assert_eq!(c.at(50 * CLOCK, 3000), WRAP + 6000, "a cut to another stream");
        assert_eq!(c.at(50 * CLOCK + 3000, 3000), WRAP + 9000);
    }
}
