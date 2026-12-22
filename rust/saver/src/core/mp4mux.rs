//! Combine fragmented MP4 files (separate video and audio streams, as YouTube,
//! Vimeo, Reddit and most DASH/HLS-fMP4 sites serve them) into one playable
//! file, without re-encoding and without loading the media into memory.
//!
//! Inputs must be fragmented (`moov` + `moof`/`mdat` pairs). The output is a
//! fragmented MP4 with every track, fragments interleaved by time, and real
//! durations written into `mvhd`/`tkhd`/`mdhd`/`mehd` so players can seek.

use anyhow::{anyhow, bail, Context, Result};
use std::fs::File;
use std::io::{BufWriter, Read, Seek, SeekFrom, Write};
use std::path::Path;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BoxRef {
    pub kind: [u8; 4],
    pub offset: u64,
    pub header: u64,
    pub size: u64,
}

/// Top-level boxes of a file.
pub fn scan_top(file: &mut File) -> Result<Vec<BoxRef>> {
    let len = file.metadata()?.len();
    let mut out = Vec::new();
    let mut pos = 0u64;
    while pos + 8 <= len {
        file.seek(SeekFrom::Start(pos))?;
        let mut h = [0u8; 16];
        file.read_exact(&mut h[..8])?;
        let mut size = rd32(&h, 0) as u64;
        let kind = [h[4], h[5], h[6], h[7]];
        let mut header = 8;
        if size == 1 {
            file.read_exact(&mut h[8..16])?;
            size = rd64(&h, 8);
            header = 16;
        } else if size == 0 {
            size = len - pos;
        }
        if size < header || pos + size > len {
            // Truncated tail: ignore it rather than failing the whole file.
            break;
        }
        out.push(BoxRef {
            kind,
            offset: pos,
            header,
            size,
        });
        pos += size;
    }
    Ok(out)
}

/// Child boxes inside an in-memory box payload.
fn children(buf: &[u8]) -> Vec<(usize, usize, usize, [u8; 4])> {
    // (start, header_len, end, kind)
    let mut out = Vec::new();
    let mut pos = 0usize;
    while pos + 8 <= buf.len() {
        let mut size = rd32(buf, pos) as usize;
        let kind = [buf[pos + 4], buf[pos + 5], buf[pos + 6], buf[pos + 7]];
        let mut header = 8;
        if size == 1 {
            if pos + 16 > buf.len() {
                break;
            }
            size = rd64(buf, pos + 8) as usize;
            header = 16;
        } else if size == 0 {
            size = buf.len() - pos;
        }
        if size < header || pos + size > buf.len() {
            break;
        }
        out.push((pos, header, pos + size, kind));
        pos += size;
    }
    out
}

fn make_box(kind: &[u8; 4], payload: &[u8]) -> Vec<u8> {
    let mut v = Vec::with_capacity(payload.len() + 8);
    v.extend_from_slice(&((payload.len() + 8) as u32).to_be_bytes());
    v.extend_from_slice(kind);
    v.extend_from_slice(payload);
    v
}

fn rd32(b: &[u8], at: usize) -> u32 {
    b.get(at..at + 4)
        .map(|x| u32::from_be_bytes([x[0], x[1], x[2], x[3]]))
        .unwrap_or(0)
}
fn rd64(b: &[u8], at: usize) -> u64 {
    (rd32(b, at) as u64) << 32 | rd32(b, at + 4) as u64
}
fn wr32(b: &mut [u8], at: usize, v: u32) {
    b[at..at + 4].copy_from_slice(&v.to_be_bytes());
}
fn wr64(b: &mut [u8], at: usize, v: u64) {
    b[at..at + 8].copy_from_slice(&v.to_be_bytes());
}

/// Find a direct child box by kind; returns the whole box (header included).
fn find(buf: &[u8], kind: &[u8; 4]) -> Option<(usize, usize, usize)> {
    children(buf)
        .into_iter()
        .find(|c| &c.3 == kind)
        .map(|c| (c.0, c.1, c.2))
}

#[derive(Debug, Clone)]
struct Track {
    id: u32,
    timescale: u32,
    trak: Vec<u8>,
    trex: Option<Vec<u8>>,
    default_duration: u32,
}

#[derive(Debug, Clone)]
struct Fragment {
    input: usize,
    moof_offset: u64,
    moof: Vec<u8>,
    data: Vec<BoxRef>,
    /// Earliest decode time of the fragment, in seconds.
    start: f64,
}

struct Input {
    file: File,
    movie_timescale: u32,
    mvhd: Vec<u8>,
    others: Vec<Vec<u8>>,
    tracks: Vec<Track>,
    fragments: Vec<Fragment>,
}

fn parse_track(trak: &[u8]) -> Result<(u32, u32)> {
    let payload_trak = &trak[8..];
    let (s, h, _) = find(payload_trak, b"tkhd").ok_or_else(|| anyhow!("trak without tkhd"))?;
    let tk = &payload_trak[s + h..];
    let id = if tk[0] == 1 {
        rd32(tk, 4 + 16)
    } else {
        rd32(tk, 4 + 8)
    };
    let (ms, mh, me) = find(payload_trak, b"mdia").ok_or_else(|| anyhow!("trak without mdia"))?;
    let mdia = &payload_trak[ms + mh..me];
    let (ds, dh, _) = find(mdia, b"mdhd").ok_or_else(|| anyhow!("mdia without mdhd"))?;
    let md = &mdia[ds + dh..];
    let ts = if md[0] == 1 {
        rd32(md, 4 + 16)
    } else {
        rd32(md, 4 + 8)
    };
    Ok((id, ts.max(1)))
}

fn open_input(path: &Path, index: usize) -> Result<Input> {
    let mut file = File::open(path).with_context(|| format!("open {}", path.display()))?;
    let top = scan_top(&mut file)?;
    let moov_ref = top
        .iter()
        .find(|b| &b.kind == b"moov")
        .ok_or_else(|| anyhow!("no moov box"))?;
    let moov = read_box(&mut file, moov_ref)?;
    let moov_payload = &moov[moov_ref.header as usize..];

    let mut mvhd = Vec::new();
    let mut others = Vec::new();
    let mut traks = Vec::new();
    let mut trexes = Vec::new();
    for (s, h, e, kind) in children(moov_payload) {
        let whole = moov_payload[s..e].to_vec();
        match &kind {
            b"mvhd" => mvhd = whole,
            b"trak" => traks.push(whole),
            b"mvex" => {
                let mv = &moov_payload[s + h..e];
                for (cs, _, ce, ck) in children(mv) {
                    if &ck == b"trex" {
                        trexes.push(mv[cs..ce].to_vec());
                    }
                }
            }
            b"udta" | b"meta" | b"iods" => others.push(whole),
            _ => {}
        }
    }
    if mvhd.is_empty() {
        bail!("no mvhd");
    }
    let mv = &mvhd[8..];
    let movie_timescale = if mv[0] == 1 {
        rd32(mv, 4 + 16)
    } else {
        rd32(mv, 4 + 8)
    }
    .max(1);

    let mut tracks = Vec::new();
    for trak in traks {
        let (id, timescale) = parse_track(&trak)?;
        let trex = trexes.iter().find(|t| rd32(t, 12) == id).cloned();
        let default_duration = trex.as_ref().map(|t| rd32(t, 20)).unwrap_or(0);
        tracks.push(Track {
            id,
            timescale,
            trak,
            trex,
            default_duration,
        });
    }
    if tracks.is_empty() {
        bail!("no tracks");
    }

    let mut fragments = Vec::new();
    let mut i = 0;
    while i < top.len() {
        if &top[i].kind == b"moof" {
            let moof = read_box(&mut file, &top[i])?;
            let mut data = Vec::new();
            let mut j = i + 1;
            while j < top.len() && &top[j].kind != b"moof" {
                if &top[j].kind == b"mdat" {
                    data.push(top[j]);
                }
                j += 1;
            }
            let start = fragment_start(&moof, &tracks);
            fragments.push(Fragment {
                input: index,
                moof_offset: top[i].offset,
                moof,
                data,
                start,
            });
            i = j;
        } else {
            i += 1;
        }
    }
    if fragments.is_empty() {
        bail!(NotFragmented);
    }
    Ok(Input {
        file,
        movie_timescale,
        mvhd,
        others,
        tracks,
        fragments,
    })
}

#[derive(Debug, thiserror::Error)]
#[error("file is not a fragmented MP4")]
pub struct NotFragmented;

fn read_box(file: &mut File, b: &BoxRef) -> Result<Vec<u8>> {
    if b.size > 64 * 1024 * 1024 {
        bail!("box too large to read");
    }
    let mut v = vec![0u8; b.size as usize];
    file.seek(SeekFrom::Start(b.offset))?;
    file.read_exact(&mut v)?;
    Ok(v)
}

/// Walk each `traf` of a `moof`, calling `f(traf_payload_offset_in_moof, traf_len)`.
fn trafs(moof: &[u8]) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    for (s, h, e, k) in children(&moof[8..]) {
        if &k == b"traf" {
            out.push((8 + s + h, 8 + e));
        }
    }
    out
}

fn tfhd_info(traf: &[u8]) -> Option<(usize, u32, u32)> {
    // returns (offset of tfhd payload within traf, flags, track_id)
    let (s, h, _) = find(traf, b"tfhd")?;
    let p = s + h;
    let flags = rd32(traf, p) & 0x00ff_ffff;
    Some((p, flags, rd32(traf, p + 4)))
}

fn fragment_start(moof: &[u8], tracks: &[Track]) -> f64 {
    let mut best = f64::MAX;
    for (a, b) in trafs(moof) {
        let traf = &moof[a..b];
        let Some((_, _, tid)) = tfhd_info(traf) else {
            continue;
        };
        let ts = tracks
            .iter()
            .find(|t| t.id == tid)
            .map(|t| t.timescale)
            .unwrap_or(1);
        if let Some((s, h, _)) = find(traf, b"tfdt") {
            let p = s + h;
            let t = if traf[p] == 1 {
                rd64(traf, p + 4)
            } else {
                rd32(traf, p + 4) as u64
            };
            best = best.min(t as f64 / ts as f64);
        }
    }
    if best == f64::MAX {
        0.0
    } else {
        best
    }
}

/// Total of sample durations in a moof for one track id.
fn fragment_duration(moof: &[u8], track: &Track) -> u64 {
    let mut total = 0u64;
    for (a, b) in trafs(moof) {
        let traf = &moof[a..b];
        let Some((p, flags, tid)) = tfhd_info(traf) else {
            continue;
        };
        if tid != track.id {
            continue;
        }
        let mut q = p + 8;
        if flags & 0x1 != 0 {
            q += 8;
        }
        if flags & 0x2 != 0 {
            q += 4;
        }
        let default = if flags & 0x8 != 0 {
            rd32(traf, q)
        } else {
            track.default_duration
        };
        for (s, h, e, k) in children(traf) {
            if &k != b"trun" {
                continue;
            }
            let t = &traf[s + h..e];
            let tflags = rd32(t, 0) & 0x00ff_ffff;
            let count = rd32(t, 4) as u64;
            let mut at = 8;
            if tflags & 0x1 != 0 {
                at += 4;
            }
            if tflags & 0x4 != 0 {
                at += 4;
            }
            if tflags & 0x100 == 0 {
                total += count * default as u64;
                continue;
            }
            let per = 4 * [0x100, 0x200, 0x400, 0x800]
                .iter()
                .filter(|f| tflags & **f != 0)
                .count();
            for i in 0..count as usize {
                let o = at + i * per;
                if o + 4 > t.len() {
                    break;
                }
                total += rd32(t, o) as u64;
            }
        }
    }
    total
}

fn set_full_duration(
    b: &mut [u8],
    payload_at: usize,
    field_after_v0: usize,
    field_after_v1: usize,
    value: u64,
) {
    // b[payload_at] is the FullBox version byte.
    if b[payload_at] == 1 {
        wr64(b, payload_at + 4 + field_after_v1, value);
    } else if value <= u32::MAX as u64 {
        wr32(b, payload_at + 4 + field_after_v0, value as u32);
    }
}

/// Rewrite track id and durations inside a `trak` box.
fn patch_trak(trak: &mut [u8], new_id: u32, movie_duration: u64, media_duration: u64) -> Result<()> {
    let (s, h, _) = find(&trak[8..], b"tkhd").ok_or_else(|| anyhow!("no tkhd"))?;
    let p = 8 + s + h;
    if trak[p] == 1 {
        wr32(trak, p + 4 + 16, new_id);
    } else {
        wr32(trak, p + 4 + 8, new_id);
    }
    set_full_duration(trak, p, 16, 24, movie_duration);
    let (ms, mh, me) = find(&trak[8..], b"mdia").ok_or_else(|| anyhow!("no mdia"))?;
    let mdia_at = 8 + ms + mh;
    let (ds, dh, _) = find(&trak[mdia_at..8 + me], b"mdhd").ok_or_else(|| anyhow!("no mdhd"))?;
    let dp = mdia_at + ds + dh;
    set_full_duration(trak, dp, 12, 20, media_duration);
    Ok(())
}

fn ftyp() -> Vec<u8> {
    let mut p = Vec::new();
    p.extend_from_slice(b"isom");
    p.extend_from_slice(&512u32.to_be_bytes());
    for brand in [b"isom", b"iso6", b"iso2", b"avc1", b"mp41"] {
        p.extend_from_slice(brand);
    }
    make_box(b"ftyp", &p)
}

/// Merge fragmented MP4 inputs (typically one video + one audio) into `out`.
pub fn merge(inputs: &[&Path], out: &Path) -> Result<()> {
    if inputs.is_empty() {
        bail!("nothing to merge");
    }
    let mut ins = Vec::new();
    for (i, p) in inputs.iter().enumerate() {
        ins.push(open_input(p, i)?);
    }
    let movie_ts = ins[0].movie_timescale;

    // New track ids, in input order.
    let mut next_id = 1u32;
    let mut id_map: Vec<Vec<(u32, u32)>> = Vec::new(); // per input: (old, new)
    for inp in &ins {
        let mut m = Vec::new();
        for t in &inp.tracks {
            m.push((t.id, next_id));
            next_id += 1;
        }
        id_map.push(m);
    }

    // Durations per track.
    let mut movie_duration = 0u64;
    let mut traks = Vec::new();
    let mut trexes = Vec::new();
    for (ii, inp) in ins.iter().enumerate() {
        for t in &inp.tracks {
            let media: u64 = inp.fragments.iter().map(|f| fragment_duration(&f.moof, t)).sum();
            let movie = (media as u128 * movie_ts as u128 / t.timescale as u128) as u64;
            movie_duration = movie_duration.max(movie);
            let new_id = id_map[ii]
                .iter()
                .find(|m| m.0 == t.id)
                .map(|m| m.1)
                .unwrap_or(t.id);
            let mut trak = t.trak.clone();
            patch_trak(&mut trak, new_id, movie, media)?;
            traks.push(trak);
            let mut trex = t.trex.clone().unwrap_or_else(|| {
                let mut p = vec![0u8; 24];
                wr32(&mut p, 8, 1); // default_sample_description_index
                make_box(b"trex", &p)
            });
            wr32(&mut trex, 12, new_id);
            trexes.push(trex);
        }
    }

    let mut mvhd = ins[0].mvhd.clone();
    set_full_duration(&mut mvhd, 8, 12, 20, movie_duration);
    let mlen = mvhd.len();
    wr32(&mut mvhd, mlen - 4, next_id);

    let mut mvex = Vec::new();
    let mut mehd = vec![1u8, 0, 0, 0];
    mehd.extend_from_slice(&movie_duration.to_be_bytes());
    mvex.extend(make_box(b"mehd", &mehd));
    for t in &trexes {
        mvex.extend_from_slice(t);
    }

    let mut moov = Vec::new();
    moov.extend(mvhd);
    for t in &traks {
        moov.extend_from_slice(t);
    }
    moov.extend(make_box(b"mvex", &mvex));
    for o in &ins[0].others {
        moov.extend_from_slice(o);
    }
    let moov = make_box(b"moov", &moov);

    // Interleave fragments by start time (stable for equal times).
    let mut frags: Vec<Fragment> = ins.iter().flat_map(|i| i.fragments.clone()).collect();
    frags.sort_by(|a, b| a.start.partial_cmp(&b.start).unwrap_or(std::cmp::Ordering::Equal));

    let tmp = out.with_extension("muxing");
    let result = (|| -> Result<()> {
        let mut w = BufWriter::with_capacity(1 << 20, File::create(&tmp)?);
        let mut pos = 0u64;
        let head = ftyp();
        w.write_all(&head)?;
        pos += head.len() as u64;
        w.write_all(&moov)?;
        pos += moov.len() as u64;

        for (seq, f) in frags.iter().enumerate() {
            let mut moof = f.moof.clone();
            let new_moof_pos = pos;
            // New positions of the data boxes, written right after this moof.
            let mut new_data = Vec::new();
            let mut p = new_moof_pos + moof.len() as u64;
            for d in &f.data {
                new_data.push((d.offset, d.size, p));
                p += d.size;
            }
            // mfhd sequence number
            if let Some((s, h, _)) = find(&moof[8..], b"mfhd") {
                wr32(&mut moof, 8 + s + h + 4, seq as u32 + 1);
            }
            for (a, b) in trafs(&moof) {
                let Some((tp, flags, tid)) = tfhd_info(&moof[a..b]) else {
                    continue;
                };
                let new_id = id_map[f.input]
                    .iter()
                    .find(|m| m.0 == tid)
                    .map(|m| m.1)
                    .unwrap_or(tid);
                wr32(&mut moof, a + tp + 4, new_id);
                if flags & 0x1 != 0 {
                    let at = a + tp + 8;
                    let old = rd64(&moof, at);
                    let new = new_data
                        .iter()
                        .find(|(o, s, _)| old >= *o && old < o + s)
                        .map(|(o, _, n)| n + (old - o))
                        .unwrap_or_else(|| old.wrapping_sub(f.moof_offset).wrapping_add(new_moof_pos));
                    wr64(&mut moof, at, new);
                }
            }
            w.write_all(&moof)?;
            pos += moof.len() as u64;
            let file = &mut ins[f.input].file;
            for d in &f.data {
                file.seek(SeekFrom::Start(d.offset))?;
                let copied = std::io::copy(&mut (&mut *file).take(d.size), &mut w)?;
                if copied != d.size {
                    bail!("input ended early");
                }
                pos += d.size;
            }
        }
        w.flush()?;
        Ok(())
    })();
    match result {
        Ok(()) => {
            std::fs::rename(&tmp, out)?;
            Ok(())
        }
        Err(e) => {
            let _ = std::fs::remove_file(&tmp);
            Err(e)
        }
    }
}

/// True if the file looks like a fragmented MP4.
pub fn is_fragmented(path: &Path) -> bool {
    let Ok(mut f) = File::open(path) else { return false };
    let Ok(top) = scan_top(&mut f) else { return false };
    top.iter().any(|b| &b.kind == b"moov") && top.iter().any(|b| &b.kind == b"moof")
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    fn full(kind: &[u8; 4], version: u8, flags: u32, body: &[u8]) -> Vec<u8> {
        let mut p = vec![version];
        p.extend_from_slice(&flags.to_be_bytes()[1..]);
        p.extend_from_slice(body);
        make_box(kind, &p)
    }

    /// Build a tiny fragmented MP4 with one track and `frags` fragments of
    /// `samples` samples each; sample payload bytes are `fill`.
    pub fn synth(track_id: u32, timescale: u32, frags: u32, samples: u32, dur: u32, fill: u8) -> Vec<u8> {
        let mut mvhd = vec![0u8; 96];
        wr32(&mut mvhd, 8, 1000);
        wr32(&mut mvhd, 92, track_id + 1);
        let mvhd = full(b"mvhd", 0, 0, &mvhd);
        let mut tkhd = vec![0u8; 80];
        wr32(&mut tkhd, 8, track_id);
        let tkhd = full(b"tkhd", 0, 3, &tkhd);
        let mut mdhd = vec![0u8; 20];
        wr32(&mut mdhd, 8, timescale);
        let mdhd = full(b"mdhd", 0, 0, &mdhd);
        let hdlr = full(b"hdlr", 0, 0, &[0u8; 20]);
        let mut mdia = mdhd.clone();
        mdia.extend(hdlr);
        let mut trak = tkhd;
        trak.extend(make_box(b"mdia", &mdia));
        let mut trex = vec![0u8; 20];
        wr32(&mut trex, 0, track_id);
        wr32(&mut trex, 4, 1);
        wr32(&mut trex, 8, dur);
        let trex = full(b"trex", 0, 0, &trex);
        let mut moov = mvhd;
        moov.extend(make_box(b"trak", &trak));
        moov.extend(make_box(b"mvex", &trex));

        let mut out = make_box(b"ftyp", b"dash\0\0\0\0iso6");
        out.extend(make_box(b"moov", &moov));
        out.extend(full(b"sidx", 0, 0, &[0u8; 24]));
        for i in 0..frags {
            let mfhd = full(b"mfhd", 0, 0, &(i + 1).to_be_bytes());
            let tfhd = full(b"tfhd", 0, 0x020000, &track_id.to_be_bytes());
            let tfdt = full(
                b"tfdt",
                1,
                0,
                &((i as u64) * samples as u64 * dur as u64).to_be_bytes(),
            );
            // trun with data_offset + per-sample sizes (4 bytes each sample)
            let mut tr = Vec::new();
            tr.extend_from_slice(&samples.to_be_bytes());
            tr.extend_from_slice(&0u32.to_be_bytes()); // data_offset placeholder
            for _ in 0..samples {
                tr.extend_from_slice(&4u32.to_be_bytes());
            }
            let trun = full(b"trun", 0, 0x000201, &tr);
            let mut traf = tfhd;
            traf.extend(tfdt);
            traf.extend(trun);
            let mut moof_p = mfhd;
            moof_p.extend(make_box(b"traf", &traf));
            let mut moof = make_box(b"moof", &moof_p);
            // data_offset = moof size + mdat header
            let off = moof.len() as u32 + 8;
            // locate trun data_offset: search for the trun box
            let pos = moof.windows(4).position(|w| w == b"trun").unwrap();
            wr32(&mut moof, pos + 4 + 4 + 4, off);
            out.extend(moof);
            out.extend(make_box(
                b"mdat",
                &vec![fill.wrapping_add(i as u8); (samples * 4) as usize],
            ));
        }
        out
    }

    #[allow(clippy::type_complexity)]
    fn parse_out(bytes: &[u8]) -> (Vec<u8>, Vec<(Vec<u8>, Vec<u8>)>) {
        let mut moov = Vec::new();
        let mut pairs = Vec::new();
        let top = children(bytes);
        let mut i = 0;
        while i < top.len() {
            let (s, _, e, k) = top[i];
            if &k == b"moov" {
                moov = bytes[s..e].to_vec();
            }
            if &k == b"moof" {
                let (ms, _, me, _) = top[i + 1];
                pairs.push((bytes[s..e].to_vec(), bytes[ms..me].to_vec()));
            }
            i += 1;
        }
        (moov, pairs)
    }

    #[test]
    fn merges_video_and_audio() {
        let dir = tempfile::tempdir().unwrap();
        let v = dir.path().join("v.mp4");
        let a = dir.path().join("a.m4a");
        std::fs::write(&v, synth(1, 90000, 3, 5, 3000, 0x10)).unwrap();
        std::fs::write(&a, synth(1, 48000, 4, 8, 1024, 0xa0)).unwrap();
        assert!(is_fragmented(&v));
        let out = dir.path().join("out.mp4");
        merge(&[&v, &a], &out).unwrap();
        let bytes = std::fs::read(&out).unwrap();
        assert_eq!(&bytes[4..8], b"ftyp");
        let (moov, pairs) = parse_out(&bytes);
        assert_eq!(pairs.len(), 7);
        // Two traks with ids 1 and 2; next_track_ID = 3.
        let mp = &moov[8..];
        let traks: Vec<_> = children(mp).into_iter().filter(|c| &c.3 == b"trak").collect();
        assert_eq!(traks.len(), 2);
        let ids: Vec<u32> = traks
            .iter()
            .map(|t| parse_track(&mp[t.0..t.2]).unwrap().0)
            .collect();
        assert_eq!(ids, vec![1, 2]);
        let (ms, mh, me) = find(mp, b"mvhd").unwrap();
        assert_eq!(rd32(&mp[ms..me], me - ms - 4), 3);
        // movie duration: video 3*5*3000/90000 = 0.5s, audio 4*8*1024/48000 = 0.6827s -> 682 ms
        let mv = &mp[ms + mh..me];
        assert_eq!(rd32(mv, 4 + 12), 682);
        // No sidx survives; sequence numbers are 1..=7; each trun points into its own mdat.
        assert!(!bytes.windows(4).any(|w| w == b"sidx"));
        let mut seen_audio = 0;
        for (n, (moof, mdat)) in pairs.iter().enumerate() {
            let (s, h, _) = find(&moof[8..], b"mfhd").unwrap();
            assert_eq!(rd32(&moof[8..], s + h + 4), n as u32 + 1);
            let (a0, b0) = trafs(moof)[0];
            let (_, _, tid) = tfhd_info(&moof[a0..b0]).unwrap();
            if tid == 2 {
                seen_audio += 1;
                assert!(mdat[8..].iter().all(|&x| x >= 0xa0));
            } else {
                assert_eq!(tid, 1);
                assert!(mdat[8..].iter().all(|&x| x < 0xa0));
            }
        }
        assert_eq!(seen_audio, 4);
    }

    #[test]
    fn rejects_progressive_files() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("p.mp4");
        let mut b = make_box(b"ftyp", b"isom\0\0\0\0");
        let mut mvhd = vec![0u8; 100];
        mvhd[0] = 0;
        let mut moov = make_box(b"mvhd", &mvhd);
        let _ = &mut moov;
        b.extend(make_box(b"moov", &moov));
        b.extend(make_box(b"mdat", &[1, 2, 3]));
        std::fs::write(&p, &b).unwrap();
        assert!(!is_fragmented(&p));
        assert!(merge(&[&p], &dir.path().join("o.mp4")).is_err());
    }
}
