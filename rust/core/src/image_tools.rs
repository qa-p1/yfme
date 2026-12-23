//! Pictures: small ones for the cards, editing, and finding the paper in a photo. The original is only
//! read. What comes out holds no place, no camera and no other notes from the photo.
use crate::{CoreError, Result};
use image::codecs::jpeg::JpegEncoder;
use image::{DynamicImage, GrayImage, ImageDecoder, ImageReader, Rgb, RgbImage, Rgba, RgbaImage};
use serde::{Deserialize, Serialize};
use std::io::{Cursor, Write};
use std::path::Path;

/// A place on a picture, from 0 to 1 in both directions.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Point {
    pub x: f32,
    pub y: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Line {
    /// `#rrggbb`.
    pub color: String,
    /// As a part of the picture's width.
    pub width: f32,
    /// x, y and pressure, each from 0 to 1.
    pub points: Vec<[f32; 3]>,
    /// A marker lets what is below shine through.
    #[serde(default)]
    pub marker: bool,
}

/// One change. They are done in their order, each on what the one before gave.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "do", rename_all = "snake_case")]
pub enum Step {
    Crop {
        x: f32,
        y: f32,
        w: f32,
        h: f32,
    },
    /// By quarters, to the right.
    Turn {
        quarters: u32,
    },
    Flip,
    Straighten {
        degrees: f32,
    },
    Blur {
        x: f32,
        y: f32,
        w: f32,
        h: f32,
    },
    Draw {
        lines: Vec<Line>,
    },
    /// The longer side, in pixels.
    Size {
        most: u32,
    },
    /// Another picture on top, like a signature: its file, and where.
    Stamp {
        path: String,
        x: f32,
        y: f32,
        w: f32,
    },
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Type {
    #[default]
    Jpeg,
    Png,
    Webp,
    Gif,
}

impl Type {
    pub fn ext(self) -> &'static str {
        match self {
            Type::Jpeg => "jpg",
            Type::Png => "png",
            Type::Webp => "webp",
            Type::Gif => "gif",
        }
    }
    pub fn of(name: &str) -> Type {
        match crate::thing::ext_of(name).as_str() {
            "png" => Type::Png,
            "webp" => Type::Webp,
            "gif" => Type::Gif,
            _ => Type::Jpeg,
        }
    }
}

fn bad(_: image::ImageError) -> CoreError {
    CoreError::NotSupported("picture")
}

/// Opens a picture the way the camera meant it: its own turn mark is applied.
pub fn load(path: &Path) -> Result<DynamicImage> {
    from(ImageReader::open(path)?.with_guessed_format()?)
}

pub fn load_bytes(b: &[u8]) -> Result<DynamicImage> {
    from(ImageReader::new(Cursor::new(b)).with_guessed_format()?)
}

fn from<R: std::io::BufRead + std::io::Seek>(mut r: ImageReader<R>) -> Result<DynamicImage> {
    let mut limits = image::Limits::default();
    limits.max_alloc = Some(1024 * 1024 * 1024);
    limits.max_image_width = Some(40_000);
    limits.max_image_height = Some(40_000);
    r.limits(limits);
    let mut d = r.into_decoder().map_err(bad)?;
    let turn = d
        .orientation()
        .unwrap_or(image::metadata::Orientation::NoTransforms);
    let mut i = DynamicImage::from_decoder(d).map_err(bad)?;
    i.apply_orientation(turn);
    Ok(i)
}

/// Width and height as shown, without opening all of it.
pub fn size(path: &Path) -> Option<(u32, u32)> {
    let mut d = ImageReader::open(path)
        .ok()?
        .with_guessed_format()
        .ok()?
        .into_decoder()
        .ok()?;
    let (w, h) = d.dimensions();
    use image::metadata::Orientation as O;
    let side = matches!(
        d.orientation(),
        Ok(O::Rotate90 | O::Rotate270 | O::Rotate90FlipH | O::Rotate270FlipH)
    );
    Some(if side { (h, w) } else { (w, h) })
}

pub fn encode(i: &DynamicImage, t: Type, quality: u8) -> Result<Vec<u8>> {
    let mut out = Cursor::new(vec![]);
    match t {
        Type::Jpeg => {
            let rgb = flat(i);
            JpegEncoder::new_with_quality(&mut out, quality.clamp(1, 100))
                .encode_image(&rgb)
                .map_err(bad)?;
        }
        Type::Png => i.write_to(&mut out, image::ImageFormat::Png).map_err(bad)?,
        Type::Webp => DynamicImage::ImageRgba8(i.to_rgba8())
            .write_to(&mut out, image::ImageFormat::WebP)
            .map_err(bad)?,
        Type::Gif => DynamicImage::ImageRgba8(i.to_rgba8())
            .write_to(&mut out, image::ImageFormat::Gif)
            .map_err(bad)?,
    }
    Ok(out.into_inner())
}

/// Without see-through parts: on white, as a JPEG needs it.
fn flat(i: &DynamicImage) -> RgbImage {
    if !i.color().has_alpha() {
        return i.to_rgb8();
    }
    let a = i.to_rgba8();
    RgbImage::from_fn(a.width(), a.height(), |x, y| {
        let Rgba([r, g, b, al]) = *a.get_pixel(x, y);
        let on = |c: u8| ((c as u32 * al as u32 + 255 * (255 - al as u32)) / 255) as u8;
        Rgb([on(r), on(g), on(b)])
    })
}

/// The small picture for the cards.
pub fn thumb(i: &DynamicImage, most: u32) -> Result<(Vec<u8>, u32, u32)> {
    let t = if i.width().max(i.height()) > most {
        i.thumbnail(most, most)
    } else {
        i.clone()
    };
    let png = i.color().has_alpha() && t.to_rgba8().pixels().any(|p| p.0[3] < 250);
    let b = encode(&t, if png { Type::Png } else { Type::Jpeg }, 82)?;
    Ok((b, t.width(), t.height()))
}

fn area(i: &DynamicImage, x: f32, y: f32, w: f32, h: f32) -> (u32, u32, u32, u32) {
    let (iw, ih) = (i.width() as f32, i.height() as f32);
    let x0 = (x.clamp(0.0, 1.0) * iw).round().min(iw - 1.0);
    let y0 = (y.clamp(0.0, 1.0) * ih).round().min(ih - 1.0);
    let x1 = ((x + w).clamp(0.0, 1.0) * iw).round().max(x0 + 1.0);
    let y1 = ((y + h).clamp(0.0, 1.0) * ih).round().max(y0 + 1.0);
    (x0 as u32, y0 as u32, (x1 - x0) as u32, (y1 - y0) as u32)
}

pub fn edit(mut i: DynamicImage, steps: &[Step]) -> Result<DynamicImage> {
    for s in steps {
        i = match s {
            Step::Crop { x, y, w, h } => {
                let (x, y, w, h) = area(&i, *x, *y, *w, *h);
                i.crop_imm(x, y, w, h)
            }
            Step::Turn { quarters } => match quarters % 4 {
                1 => i.rotate90(),
                2 => i.rotate180(),
                3 => i.rotate270(),
                _ => i,
            },
            Step::Flip => i.fliph(),
            Step::Straighten { degrees } => lean(&i, *degrees),
            Step::Blur { x, y, w, h } => {
                let a = area(&i, *x, *y, *w, *h);
                gone(i, a)
            }
            Step::Draw { lines } => draw(i, lines),
            Step::Size { most } if i.width().max(i.height()) > *most && *most > 0 => {
                i.resize(*most, *most, image::imageops::FilterType::CatmullRom)
            }
            Step::Size { .. } => i,
            Step::Stamp { path, x, y, w } => {
                let s = load(Path::new(path))?;
                let sw = ((w.clamp(0.01, 1.0) * i.width() as f32) as u32).max(1);
                let sh = (sw as u64 * s.height() as u64 / s.width().max(1) as u64).max(1) as u32;
                let s = s
                    .resize_exact(sw, sh, image::imageops::FilterType::CatmullRom)
                    .to_rgba8();
                let mut base = i.to_rgba8();
                let at = (
                    (x * base.width() as f32) as i64,
                    (y * base.height() as f32) as i64,
                );
                image::imageops::overlay(&mut base, &s, at.0, at.1);
                DynamicImage::ImageRgba8(base)
            }
        };
    }
    Ok(i)
}

/// Turns by a few degrees and cuts the empty corners off.
fn lean(i: &DynamicImage, degrees: f32) -> DynamicImage {
    if degrees.abs() < 0.05 {
        return i.clone();
    }
    let a = degrees.clamp(-45.0, 45.0).to_radians();
    let src = i.to_rgba8();
    let (w, h) = (src.width() as f32, src.height() as f32);
    let (sin, cos) = (a.sin().abs(), a.cos().abs());
    // The largest upright rectangle of the same shape that fits inside the turned picture.
    let k = (w / (w * cos + h * sin)).min(h / (w * sin + h * cos));
    let (nw, nh) = ((w * k).floor().max(1.0), (h * k).floor().max(1.0));
    let (s, c) = (a.sin(), a.cos());
    DynamicImage::ImageRgba8(RgbaImage::from_fn(nw as u32, nh as u32, |x, y| {
        let (dx, dy) = (x as f32 + 0.5 - nw / 2.0, y as f32 + 0.5 - nh / 2.0);
        near(
            &src,
            dx * c + dy * s + w / 2.0 - 0.5,
            -dx * s + dy * c + h / 2.0 - 0.5,
        )
    }))
}

/// The colour between four pixels.
fn near(i: &RgbaImage, x: f32, y: f32) -> Rgba<u8> {
    let (w, h) = (i.width() as i64, i.height() as i64);
    let (x0, y0) = (x.floor(), y.floor());
    let (fx, fy) = (x - x0, y - y0);
    let at = |dx: i64, dy: i64| {
        i.get_pixel(
            (x0 as i64 + dx).clamp(0, w - 1) as u32,
            (y0 as i64 + dy).clamp(0, h - 1) as u32,
        )
        .0
    };
    let (a, b, c, d) = (at(0, 0), at(1, 0), at(0, 1), at(1, 1));
    let mut out = [0u8; 4];
    for (n, o) in out.iter_mut().enumerate() {
        let top = a[n] as f32 * (1.0 - fx) + b[n] as f32 * fx;
        let low = c[n] as f32 * (1.0 - fx) + d[n] as f32 * fx;
        *o = (top * (1.0 - fy) + low * fy).round() as u8;
    }
    Rgba(out)
}

/// Makes a part unreadable for good: a few large blocks of its average, softened. Nothing in the file could
/// bring it back.
fn gone(i: DynamicImage, (x, y, w, h): (u32, u32, u32, u32)) -> DynamicImage {
    let mut img = i.to_rgba8();
    let small = image::imageops::crop_imm(&img, x, y, w, h).to_image();
    let long = w.max(h);
    let n = (long as f32 / 6.0).max(1.0);
    let (bw, bh) = (
        ((w as f32 / n).ceil() as u32).max(1),
        ((h as f32 / n).ceil() as u32).max(1),
    );
    let blocks = image::imageops::resize(&small, bw, bh, image::imageops::FilterType::Triangle);
    let soft = image::imageops::resize(&blocks, w, h, image::imageops::FilterType::Triangle);
    image::imageops::replace(&mut img, &soft, x as i64, y as i64);
    DynamicImage::ImageRgba8(img)
}

fn colour(s: &str) -> [u8; 3] {
    let b = crate::unhex(s.trim_start_matches('#')).unwrap_or_default();
    [
        b.first().copied().unwrap_or(0),
        b.get(1).copied().unwrap_or(0),
        b.get(2).copied().unwrap_or(0),
    ]
}

/// Draws with round, soft-edged strokes that follow the pressure of the pen.
pub fn draw(i: DynamicImage, lines: &[Line]) -> DynamicImage {
    let mut img = i.to_rgba8();
    let (w, h) = (img.width() as f32, img.height() as f32);
    for l in lines {
        // Each line is first a mask, so that it does not get darker where it crosses itself.
        let mut mask = GrayImage::new(img.width(), img.height());
        let dot = |mask: &mut GrayImage, x: f32, y: f32, r: f32| {
            let (x0, x1) = (
                (x - r - 1.0).max(0.0) as u32,
                ((x + r + 1.0).min(w - 1.0)).max(0.0) as u32,
            );
            let (y0, y1) = (
                (y - r - 1.0).max(0.0) as u32,
                ((y + r + 1.0).min(h - 1.0)).max(0.0) as u32,
            );
            for py in y0..=y1 {
                for px in x0..=x1 {
                    let d = ((px as f32 - x).powi(2) + (py as f32 - y).powi(2)).sqrt();
                    let a = ((r + 0.5 - d).clamp(0.0, 1.0) * 255.0) as u8;
                    let p = mask.get_pixel_mut(px, py);
                    p.0[0] = p.0[0].max(a);
                }
            }
        };
        let radius = |p: f32| (l.width * w / 2.0 * (0.4 + 0.6 * p.clamp(0.0, 1.0))).max(0.5);
        let pts: Vec<(f32, f32, f32)> = l
            .points
            .iter()
            .map(|p| (p[0] * w, p[1] * h, radius(p[2])))
            .collect();
        if let [p] = pts[..] {
            dot(&mut mask, p.0, p.1, p.2);
        }
        for s in pts.windows(2) {
            let (a, b) = (s[0], s[1]);
            let len = ((b.0 - a.0).powi(2) + (b.1 - a.1).powi(2)).sqrt();
            let n = (len / (a.2.min(b.2) * 0.4).max(0.5)).ceil().max(1.0) as u32;
            for k in 0..=n {
                let t = k as f32 / n as f32;
                dot(
                    &mut mask,
                    a.0 + (b.0 - a.0) * t,
                    a.1 + (b.1 - a.1) * t,
                    a.2 + (b.2 - a.2) * t,
                );
            }
        }
        let c = colour(&l.color);
        let strength = if l.marker { 0.4 } else { 1.0 };
        for (p, m) in img.pixels_mut().zip(mask.pixels()) {
            if m.0[0] > 0 {
                let a = m.0[0] as f32 / 255.0 * strength;
                for (k, v) in c.iter().enumerate() {
                    p.0[k] = (p.0[k] as f32 * (1.0 - a) + *v as f32 * a).round() as u8;
                }
                p.0[3] = p.0[3].max((a * 255.0) as u8);
            }
        }
    }
    DynamicImage::ImageRgba8(img)
}

// ---- paper ----

/// The four corners of a sheet of paper in a picture, from the top left around to the right. None when no
/// four strong edges stand around something large.
pub fn find_paper(i: &DynamicImage) -> Option<[Point; 4]> {
    let g = i.thumbnail(360, 360).to_luma8();
    // Writing has strong edges too. Without it only the sheet itself is left.
    paper_in(&image::imageops::blur(&without_writing(&g, 5), 1.4))
        .or_else(|| paper_in(&image::imageops::blur(&g, 1.4)))
}

/// Dark lines thinner than twice `r` take the brightness around them.
fn without_writing(g: &GrayImage, r: i32) -> GrayImage {
    let (w, h) = (g.width() as i32, g.height() as i32);
    let pass = |g: &GrayImage, dx: i32, dy: i32, most: bool| {
        GrayImage::from_fn(g.width(), g.height(), |x, y| {
            let all = (-r..=r).map(|o| {
                g.get_pixel(
                    (x as i32 + o * dx).clamp(0, w - 1) as u32,
                    (y as i32 + o * dy).clamp(0, h - 1) as u32,
                )
                .0[0]
            });
            image::Luma([if most { all.max() } else { all.min() }.unwrap_or(0)])
        })
    };
    let wide = pass(&pass(g, 1, 0, true), 0, 1, true);
    pass(&pass(&wide, 1, 0, false), 0, 1, false)
}

fn paper_in(g: &GrayImage) -> Option<[Point; 4]> {
    let (w, h) = (g.width() as i32, g.height() as i32);
    if w < 40 || h < 40 {
        return None;
    }
    let at = |x: i32, y: i32| g.get_pixel(x.clamp(0, w - 1) as u32, y.clamp(0, h - 1) as u32).0[0] as f32;
    let mut edge = vec![(0f32, 0f32); (w * h) as usize];
    let mut most = 0f32;
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let gx = at(x + 1, y - 1) + 2.0 * at(x + 1, y) + at(x + 1, y + 1)
                - at(x - 1, y - 1)
                - 2.0 * at(x - 1, y)
                - at(x - 1, y + 1);
            let gy = at(x - 1, y + 1) + 2.0 * at(x, y + 1) + at(x + 1, y + 1)
                - at(x - 1, y - 1)
                - 2.0 * at(x, y - 1)
                - at(x + 1, y - 1);
            let m = (gx * gx + gy * gy).sqrt();
            most = most.max(m);
            edge[(y * w + x) as usize] = (m, gy.atan2(gx));
        }
    }
    if most < 40.0 {
        return None;
    }
    let floor = (most * 0.12).max(24.0);
    // Every edge point votes for the line that runs through it at a right angle to its slope.
    const A: usize = 180;
    let far = ((w * w + h * h) as f32).sqrt();
    let rn = far as usize * 2 + 2;
    let mut votes = vec![0f32; A * rn];
    let trig: Vec<(f32, f32)> = (0..A)
        .map(|a| (a as f32 / A as f32 * std::f32::consts::PI).sin_cos())
        .collect();
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let (m, dir) = edge[(y * w + x) as usize];
            if m < floor {
                continue;
            }
            let base =
                (dir.rem_euclid(std::f32::consts::PI) / std::f32::consts::PI * A as f32).round() as i32;
            for d in -3..=3 {
                let a = (base + d).rem_euclid(A as i32) as usize;
                let r = x as f32 * trig[a].1 + y as f32 * trig[a].0 + far;
                votes[a * rn + r as usize] += (m / most).sqrt() * (1.0 - d.abs() as f32 * 0.12);
            }
        }
    }
    let mut lines: Vec<(usize, f32)> = vec![];
    for _ in 0..14 {
        let (k, v) = votes
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.total_cmp(b.1))
            .map(|(k, v)| (k, *v))?;
        if v < w.min(h) as f32 * 0.12 {
            break;
        }
        let (a, r) = (k / rn, k % rn);
        lines.push((a, r as f32 + 0.5 - far));
        for da in -9i32..=9 {
            let (mut aa, mut flip) = (a as i32 + da, false);
            if aa < 0 || aa >= A as i32 {
                aa = aa.rem_euclid(A as i32);
                flip = true;
            }
            let c = if flip { 2.0 * far - r as f32 } else { r as f32 };
            for dr in -9i32..=9 {
                let rr = c as i32 + dr;
                if (0..rn as i32).contains(&rr) {
                    votes[aa as usize * rn + rr as usize] = 0.0;
                }
            }
        }
    }
    let cross = |p: (usize, f32), q: (usize, f32)| -> Option<(f32, f32)> {
        let ((s1, c1), (s2, c2)) = (trig[p.0], trig[q.0]);
        let d = c1 * s2 - s1 * c2;
        (d.abs() > 0.2).then(|| ((p.1 * s2 - s1 * q.1) / d, (c1 * q.1 - p.1 * c2) / d))
    };
    let between = |a: usize, b: usize| {
        let d = (a as i32 - b as i32).unsigned_abs() as usize;
        d.min(A - d)
    };
    // How much of a side really lies on an edge that runs along it.
    let along = |a: (f32, f32), b: (f32, f32)| -> f32 {
        let len = ((b.0 - a.0).powi(2) + (b.1 - a.1).powi(2)).sqrt();
        let normal = (b.0 - a.0).atan2(-(b.1 - a.1));
        let n = (len / 2.0).max(8.0) as i32;
        let mut hit = 0;
        for k in 1..n {
            let t = k as f32 / n as f32;
            let (x, y) = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t);
            let ok = (-2..=2).any(|o| {
                let (px, py) = (
                    (x + normal.cos() * o as f32).round() as i32,
                    (y + normal.sin() * o as f32).round() as i32,
                );
                if px < 1 || py < 1 || px >= w - 1 || py >= h - 1 {
                    return false;
                }
                let (m, dir) = edge[(py * w + px) as usize];
                m >= floor && (dir - normal).sin().abs() < 0.35
            });
            hit += ok as i32;
        }
        hit as f32 / (n - 1) as f32
    };
    let mut best: Option<(f32, [(f32, f32); 4])> = None;
    for a in 0..lines.len() {
        for b in a + 1..lines.len() {
            if between(lines[a].0, lines[b].0) > 30 {
                continue;
            }
            for c in 0..lines.len() {
                for d in c + 1..lines.len() {
                    if c == a
                        || c == b
                        || d == a
                        || d == b
                        || between(lines[c].0, lines[d].0) > 30
                        || between(lines[a].0, lines[c].0) < 45
                    {
                        continue;
                    }
                    let q = [
                        cross(lines[a], lines[c]),
                        cross(lines[c], lines[b]),
                        cross(lines[b], lines[d]),
                        cross(lines[d], lines[a]),
                    ];
                    let [Some(p0), Some(p1), Some(p2), Some(p3)] = q else {
                        continue;
                    };
                    let q = [p0, p1, p2, p3];
                    let edge_of = 3.0;
                    if q.iter().any(|p| {
                        p.0 < -edge_of
                            || p.1 < -edge_of
                            || p.0 > w as f32 + edge_of
                            || p.1 > h as f32 + edge_of
                    }) {
                        continue;
                    }
                    let size = (0..4)
                        .map(|i| q[i].0 * q[(i + 1) % 4].1 - q[(i + 1) % 4].0 * q[i].1)
                        .sum::<f32>()
                        .abs()
                        / 2.0;
                    let part = size / (w * h) as f32;
                    if !(0.1..0.97).contains(&part) {
                        continue;
                    }
                    let sides: Vec<f32> = (0..4).map(|i| along(q[i], q[(i + 1) % 4])).collect();
                    let least = sides.iter().copied().fold(1.0, f32::min);
                    if least < 0.55 {
                        continue;
                    }
                    let score = sides.iter().sum::<f32>() / 4.0 * least * part.powf(0.3);
                    if best.as_ref().is_none_or(|b| score > b.0) {
                        best = Some((score, q));
                    }
                }
            }
        }
    }
    let (_, q) = best?;
    // Paper is one thing: what lies inside differs from what lies around all four sides.
    let mean = |scale: f32| {
        let (cx, cy) = (
            q.iter().map(|p| p.0).sum::<f32>() / 4.0,
            q.iter().map(|p| p.1).sum::<f32>() / 4.0,
        );
        let mut v: Vec<f32> = vec![];
        for i in 0..4 {
            for k in 1..10 {
                let t = k as f32 / 10.0;
                let (a, b) = (q[i], q[(i + 1) % 4]);
                let (x, y) = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t);
                let (x, y) = (cx + (x - cx) * scale, cy + (y - cy) * scale);
                if x >= 0.0 && y >= 0.0 && x < w as f32 && y < h as f32 {
                    v.push(at(x as i32, y as i32));
                }
            }
        }
        v.sort_by(f32::total_cmp);
        v.get(v.len() / 2).copied()
    };
    if let (Some(inside), Some(outside)) = (mean(0.93), mean(1.06)) {
        if (inside - outside).abs() < 6.0 {
            return None;
        }
    }
    Some(sorted(q.map(|p| Point {
        x: (p.0 / w as f32).clamp(0.0, 1.0),
        y: (p.1 / h as f32).clamp(0.0, 1.0),
    })))
}

/// From the top left around to the right.
fn sorted(mut q: [Point; 4]) -> [Point; 4] {
    let (cx, cy) = (
        q.iter().map(|p| p.x).sum::<f32>() / 4.0,
        q.iter().map(|p| p.y).sum::<f32>() / 4.0,
    );
    q.sort_by(|a, b| (a.y - cy).atan2(a.x - cx).total_cmp(&(b.y - cy).atan2(b.x - cx)));
    let first = (0..4)
        .min_by(|a, b| (q[*a].x + q[*a].y).total_cmp(&(q[*b].x + q[*b].y)))
        .unwrap_or(0);
    q.rotate_left(first);
    q
}

/// The paper alone, seen from straight above.
pub fn straighten(i: &DynamicImage, q: [Point; 4]) -> DynamicImage {
    let src = i.to_rgba8();
    let (w, h) = (src.width() as f32, src.height() as f32);
    let p = q.map(|p| (p.x * w, p.y * h));
    let len = |a: (f32, f32), b: (f32, f32)| ((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)).sqrt();
    let nw = len(p[0], p[1]).max(len(p[3], p[2])).round().clamp(1.0, 8000.0);
    let nh = len(p[0], p[3]).max(len(p[1], p[2])).round().clamp(1.0, 8000.0);
    let Some(m) = map([(0.0, 0.0), (nw, 0.0), (nw, nh), (0.0, nh)], p) else {
        return i.clone();
    };
    DynamicImage::ImageRgb8(
        DynamicImage::ImageRgba8(RgbaImage::from_fn(nw as u32, nh as u32, |x, y| {
            let (x, y) = (x as f64 + 0.5, y as f64 + 0.5);
            let d = m[6] * x + m[7] * y + 1.0;
            near(
                &src,
                ((m[0] * x + m[1] * y + m[2]) / d) as f32 - 0.5,
                ((m[3] * x + m[4] * y + m[5]) / d) as f32 - 0.5,
            )
        }))
        .to_rgb8(),
    )
}

/// The eight numbers that carry four points to four others.
fn map(from: [(f32, f32); 4], to: [(f32, f32); 4]) -> Option<[f64; 8]> {
    let mut m = [[0f64; 9]; 8];
    for i in 0..4 {
        let (x, y, u, v) = (from[i].0 as f64, from[i].1 as f64, to[i].0 as f64, to[i].1 as f64);
        m[i * 2] = [x, y, 1.0, 0.0, 0.0, 0.0, -x * u, -y * u, u];
        m[i * 2 + 1] = [0.0, 0.0, 0.0, x, y, 1.0, -x * v, -y * v, v];
    }
    for c in 0..8 {
        let p = (c..8).max_by(|a, b| m[*a][c].abs().total_cmp(&m[*b][c].abs()))?;
        m.swap(c, p);
        if m[c][c].abs() < 1e-9 {
            return None;
        }
        for r in 0..8 {
            if r != c {
                let f = m[r][c] / m[c][c];
                let row = m[c];
                for (x, y) in m[r].iter_mut().zip(row).skip(c) {
                    *x -= f * y;
                }
            }
        }
    }
    let mut out = [0f64; 8];
    for (i, o) in out.iter_mut().enumerate() {
        *o = m[i][8] / m[i][i];
    }
    Some(out)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Look {
    /// White paper, colours kept.
    #[default]
    Clean,
    Colour,
    /// Black and white.
    Bw,
}

/// Takes shadows and yellow light out: each spot is measured against the paper around it.
pub fn clean(i: &DynamicImage, look: Look) -> DynamicImage {
    if look == Look::Colour {
        return DynamicImage::ImageRgb8(i.to_rgb8());
    }
    let src = i.to_rgb8();
    let (w, h) = src.dimensions();
    // The paper: the brightest around each spot, on a small copy.
    let small = DynamicImage::ImageRgb8(src.clone()).thumbnail(160, 160).to_rgb8();
    let (sw, sh) = small.dimensions();
    let r = 6i32;
    let paper = RgbImage::from_fn(sw, sh, |x, y| {
        let mut c: [Vec<u8>; 3] = Default::default();
        for dy in -r..=r {
            for dx in -r..=r {
                let p = small.get_pixel(
                    (x as i32 + dx).clamp(0, sw as i32 - 1) as u32,
                    (y as i32 + dy).clamp(0, sh as i32 - 1) as u32,
                );
                for (v, x) in c.iter_mut().zip(p.0) {
                    v.push(x);
                }
            }
        }
        Rgb(c.map(|mut v| {
            v.sort_unstable();
            v[v.len() * 9 / 10]
        }))
    });
    let paper = image::imageops::blur(&paper, 4.0);
    let paper = image::imageops::resize(&paper, w, h, image::imageops::FilterType::Triangle);
    let out = RgbImage::from_fn(w, h, |x, y| {
        let (p, q) = (src.get_pixel(x, y).0, paper.get_pixel(x, y).0);
        let mut v = [0f32; 3];
        for k in 0..3 {
            let t = p[k] as f32 / q[k].max(30) as f32;
            // What is nearly paper is paper. What is dark gets a little darker.
            v[k] = ((t - 0.12) / (0.93 - 0.12)).clamp(0.0, 1.0);
        }
        if look == Look::Bw {
            let g = v[0] * 0.3 + v[1] * 0.59 + v[2] * 0.11;
            let g = ((g - 0.35) / 0.4).clamp(0.0, 1.0);
            v = [g; 3];
        }
        Rgb(v.map(|x| (x * 255.0).round() as u8))
    });
    DynamicImage::ImageRgb8(out)
}

pub fn save(b: &[u8], to: &Path) -> Result<()> {
    let mut f = std::fs::File::create(to)?;
    f.write_all(b)?;
    f.sync_all()?;
    Ok(())
}

/// Writes zeros over the place in every Exif part and in every XMP part. Whether there was one.
fn blank_places(b: &mut [u8]) -> bool {
    let find = |b: &[u8], what: &[u8], from: usize| {
        b.get(from..)
            .and_then(|s| s.windows(what.len()).position(|w| w == what))
            .map(|p| p + from)
    };
    let (mut any, mut at) = (false, 0);
    while let Some(p) = find(b, b"Exif\0\0", at) {
        at = p + 6;
        any |= blank_place(&mut b[p + 6..]).unwrap_or(false);
    }
    at = 0;
    while let Some(p) = find(b, b"<x:xmpmeta", at) {
        let end = find(b, b"</x:xmpmeta>", p).unwrap_or(p + 10);
        if find(&b[..end], b"GPS", p).is_some() {
            // Spaces, so that what reads it finds an empty part.
            let to = (end + 12).min(b.len());
            b[p..to].fill(b' ');
            any = true;
        }
        at = end;
    }
    any
}

/// One Exif part, from its first sign on. `None` when it is none.
fn blank_place(t: &mut [u8]) -> Option<bool> {
    let little = match t.get(..4)? {
        b"II*\0" => true,
        b"MM\0*" => false,
        _ => return None,
    };
    let two = |t: &[u8], at: usize| {
        let v: [u8; 2] = t.get(at..at.checked_add(2)?)?.try_into().ok()?;
        Some(usize::from(if little {
            u16::from_le_bytes(v)
        } else {
            u16::from_be_bytes(v)
        }))
    };
    let four = |t: &[u8], at: usize| {
        let v: [u8; 4] = t.get(at..at.checked_add(4)?)?.try_into().ok()?;
        Some(if little {
            u32::from_le_bytes(v)
        } else {
            u32::from_be_bytes(v)
        } as usize)
    };
    let first = four(t, 4)?;
    let mut any = false;
    for n in 0..two(t, first)? {
        let entry = first + 2 + n * 12;
        if two(t, entry)? != 0x8825 {
            continue;
        }
        let gps = four(t, entry + 8)?;
        for m in 0..two(t, gps)? {
            let e = gps + 2 + m * 12;
            let size = match two(t, e + 2)? {
                3 | 8 => 2,
                4 | 9 | 11 => 4,
                5 | 10 | 12 => 8,
                _ => 1,
            };
            let long = four(t, e + 4)?.saturating_mul(size);
            let to = if long > 4 { four(t, e + 8)? } else { e + 8 };
            // The numbers themselves. Its table stays, so that the part can still be read.
            let end = to.saturating_add(long).min(t.len());
            if let Some(x) = t.get_mut(to..end) {
                any |= x.iter().any(|v| *v != 0);
                x.fill(0);
            }
        }
    }
    Some(any)
}

/// The picture without what the camera wrote about it, the place above all. The way it is turned stays.
/// `None` when there was nothing to take out.
pub fn without_place(path: &Path) -> Result<Option<Vec<u8>>> {
    let b = std::fs::read(path)?;
    if b.starts_with(&[0xff, 0xd8]) {
        let (mut out, mut at, mut cut) = (vec![0xff, 0xd8], 2, false);
        let turn = ImageReader::new(Cursor::new(&b))
            .with_guessed_format()
            .ok()
            .and_then(|r| r.into_decoder().ok())
            .and_then(|mut d| d.orientation().ok())
            .map(|o| o.to_exif())
            .unwrap_or(1);
        if turn > 1 {
            // An Exif part with nothing but the turn mark.
            out.extend([0xff, 0xe1, 0, 34]);
            out.extend(b"Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0");
            out.extend([turn, 0, 0, 0, 0, 0, 0]);
        }
        while at + 4 <= b.len() && b[at] == 0xff && b[at + 1] != 0xda {
            let n = u16::from_be_bytes([b[at + 2], b[at + 3]]) as usize + 2;
            let end = (at + n).min(b.len());
            // APP1 holds Exif and XMP, APP13 what photo programs add.
            if matches!(b[at + 1], 0xe1 | 0xed) {
                cut = true;
            } else {
                out.extend(&b[at..end]);
            }
            at = end;
        }
        out.extend(&b[at.min(b.len())..]);
        return Ok(cut.then_some(out));
    }
    if b.starts_with(b"\x89PNG\r\n\x1a\n") {
        let (mut out, mut at, mut cut) = (b[..8].to_vec(), 8, false);
        while at + 12 <= b.len() {
            let n = u32::from_be_bytes([b[at], b[at + 1], b[at + 2], b[at + 3]]) as usize;
            let end = at.saturating_add(n).saturating_add(12).min(b.len());
            if matches!(&b[at + 4..at + 8], b"eXIf" | b"tEXt" | b"zTXt" | b"iTXt") {
                cut = true;
            } else {
                out.extend(&b[at..end]);
            }
            at = end;
        }
        return Ok(cut.then_some(out));
    }
    if b.len() > 12 && &b[4..8] == b"ftyp" {
        // HEIC and AVIF point into themselves by numbers, so nothing may move: the place is written over where it stands.
        let mut out = b;
        return Ok(blank_places(&mut out).then_some(out));
    }
    if b.len() > 12 && b.starts_with(b"RIFF") && &b[8..12] == b"WEBP" {
        let (mut out, mut at, mut cut) = (b[..12].to_vec(), 12, false);
        while at + 8 <= b.len() {
            let n = u32::from_le_bytes([b[at + 4], b[at + 5], b[at + 6], b[at + 7]]) as usize;
            let end = at.saturating_add(8 + n + (n & 1)).min(b.len());
            match &b[at..at + 4] {
                b"EXIF" | b"XMP " => cut = true,
                b"VP8X" if end > at + 8 => {
                    let from = out.len();
                    out.extend(&b[at..end]);
                    out[from + 8] &= !0x0c;
                }
                _ => out.extend(&b[at..end]),
            }
            at = end;
        }
        let n = (out.len() - 8) as u32;
        out[4..8].copy_from_slice(&n.to_le_bytes());
        return Ok(cut.then_some(out));
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rand::{Rng, SeedableRng};

    /// A sheet with lines of writing, on a table, seen at an angle, in uneven light, with noise.
    fn scene(seed: u64) -> (DynamicImage, [Point; 4]) {
        let mut r = rand::rngs::StdRng::seed_from_u64(seed);
        let (w, h) = (900f32, 1200f32);
        let mut j = |m: f32| r.random_range(-m..m);
        let q = [
            (150.0 + j(70.0), 200.0 + j(80.0)),
            (750.0 + j(70.0), 190.0 + j(80.0)),
            (760.0 + j(70.0), 1000.0 + j(90.0)),
            (140.0 + j(70.0), 1010.0 + j(90.0)),
        ];
        let table = [
            r.random_range(30..120) as f32,
            r.random_range(30..110) as f32,
            r.random_range(30..110) as f32,
        ];
        let m = map(q, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]).unwrap();
        let side: f32 = r.random_range(0.5..0.9);
        let img = RgbImage::from_fn(w as u32, h as u32, |x, y| {
            let (fx, fy) = (x as f64, y as f64);
            let d = m[6] * fx + m[7] * fy + 1.0;
            let (u, v) = (
                (m[0] * fx + m[1] * fy + m[2]) / d,
                (m[3] * fx + m[4] * fy + m[5]) / d,
            );
            let light = side + (1.0 - side) * (x as f32 / w);
            let on = (0.0..1.0).contains(&u) && (0.0..1.0).contains(&v);
            let ink =
                on && (0.1..0.85).contains(&u) && (v * 30.0).fract() < 0.3 && ((u * 60.0) as i32 * 7 % 5) < 3;
            let wood = ((x as f32 * 0.02 + (y as f32 * 0.006).sin() * 2.0).sin() * 8.0).abs();
            let noise: f32 = r.random_range(-6.0..6.0);
            Rgb([0, 1, 2].map(|k| {
                let c = if ink {
                    40.0
                } else if on {
                    235.0
                } else {
                    table[k] + wood
                };
                (c * light + noise).clamp(0.0, 255.0) as u8
            }))
        });
        (
            DynamicImage::ImageRgb8(img),
            q.map(|p| Point {
                x: p.0 / w,
                y: p.1 / h,
            }),
        )
    }

    #[test]
    fn paper_is_found_in_twenty_scenes() {
        for seed in 0..20 {
            let (i, want) = scene(seed);
            let got = find_paper(&i).unwrap_or_else(|| panic!("scene {seed}: no paper"));
            for (g, w) in got.iter().zip(want) {
                assert!(
                    (g.x - w.x).abs() < 0.02 && (g.y - w.y).abs() < 0.02,
                    "scene {seed}: {got:?} for {want:?}"
                );
            }
        }
    }

    #[test]
    fn no_paper_where_none_is() {
        let mut r = rand::rngs::StdRng::seed_from_u64(5);
        let make = |f: &mut dyn FnMut(u32, u32) -> u8| {
            DynamicImage::ImageLuma8(GrayImage::from_fn(600, 800, |x, y| image::Luma([f(x, y)])))
        };
        let all = [
            ("flat", make(&mut |_, _| 120)),
            ("noise", make(&mut |_, _| r.random())),
            (
                "stripes",
                make(&mut |x, _| if x / 40 % 2 == 0 { 60 } else { 180 }),
            ),
            (
                "a ball",
                make(&mut |x, y| {
                    if (x as f32 - 300.0).hypot(y as f32 - 400.0) < 220.0 {
                        220
                    } else {
                        50
                    }
                }),
            ),
            ("a slope", make(&mut |x, y| ((x + y) / 6) as u8)),
        ];
        for (n, i) in all {
            assert_eq!(find_paper(&i), None, "{n}");
        }
    }

    #[test]
    fn straight_paper_is_white_and_ink_is_dark() {
        let (i, q) = scene(3);
        let s = clean(&straighten(&i, q), Look::Clean).to_rgb8();
        let share = |f: &dyn Fn(u8) -> bool| {
            s.pixels().filter(|p| f(p.0[1])).count() as f32 / s.pixels().len() as f32
        };
        assert!(share(&|v| v > 245) > 0.7, "{}", share(&|v| v > 245));
        assert!(share(&|v| v < 80) > 0.05);
        assert!((s.width() as f32 / s.height() as f32 - 0.75).abs() < 0.12);
        let b = clean(&straighten(&i, q), Look::Bw).to_rgb8();
        assert!(b.pixels().all(|p| p.0[0] == p.0[1] && p.0[1] == p.0[2]));
    }

    #[test]
    fn each_step_does_only_its_own() {
        let i = DynamicImage::ImageRgb8(RgbImage::from_fn(400, 200, |x, y| {
            Rgb([
                (x / 2) as u8,
                y as u8,
                if (x / 4 + y / 4) % 2 == 0 { 255 } else { 0 },
            ])
        }));
        let one = |s: Step| edit(i.clone(), &[s]).unwrap();
        let c = one(Step::Crop {
            x: 0.25,
            y: 0.5,
            w: 0.5,
            h: 0.5,
        });
        assert_eq!((c.width(), c.height()), (200, 100));
        assert_eq!(c.to_rgb8().get_pixel(0, 0), i.to_rgb8().get_pixel(100, 100));
        let t = one(Step::Turn { quarters: 1 });
        assert_eq!((t.width(), t.height()), (200, 400));
        assert_eq!(t.to_rgb8().get_pixel(199, 0), i.to_rgb8().get_pixel(0, 0));
        let s = one(Step::Size { most: 100 });
        assert_eq!((s.width(), s.height()), (100, 50));
        let l = one(Step::Straighten { degrees: 5.0 });
        assert!(l.width() < 400 && l.width() > 300);
        // Blurred parts are gone: the fine pattern leaves nothing behind. Around it nothing changed.
        let b = one(Step::Blur {
            x: 0.25,
            y: 0.25,
            w: 0.25,
            h: 0.5,
        })
        .to_rgb8();
        let blue: Vec<u8> = (100..200).map(|x| b.get_pixel(x, 100).0[2]).collect();
        assert!(
            blue.iter().max().unwrap() - blue.iter().min().unwrap() < 30,
            "{blue:?}"
        );
        assert_eq!(b.get_pixel(50, 100), i.to_rgb8().get_pixel(50, 100));
        let d = one(Step::Draw {
            lines: vec![Line {
                color: "#ff0000".into(),
                width: 0.05,
                points: vec![[0.1, 0.5, 1.0], [0.9, 0.5, 1.0]],
                marker: false,
            }],
        })
        .to_rgb8();
        assert_eq!(d.get_pixel(200, 100), &Rgb([255, 0, 0]));
        assert_eq!(d.get_pixel(200, 20), i.to_rgb8().get_pixel(200, 20));
        for t in [Type::Jpeg, Type::Png, Type::Webp, Type::Gif] {
            let b = encode(&i, t, 80).unwrap();
            let back = load_bytes(&b).unwrap();
            assert_eq!((back.width(), back.height()), (400, 200), "{t:?}");
        }
        let (b, w, h) = thumb(&i, 64).unwrap();
        assert!(b.len() < 6000 && (w, h) == (64, 32));
        assert!(load_bytes(b"not a picture").is_err());
    }

    #[test]
    fn the_cameras_turn_mark_is_kept() {
        // A JPEG with "turn right" in its notes, as a phone writes it when held upright.
        let i = DynamicImage::ImageRgb8(RgbImage::from_fn(80, 40, |x, _| {
            Rgb([if x < 40 { 250 } else { 5 }, 0, 0])
        }));
        let j = encode(&i, Type::Jpeg, 95).unwrap();
        let exif: &[u8] = &[
            0xff, 0xe1, 0, 34, b'E', b'x', b'i', b'f', 0, 0, b'M', b'M', 0, 42, 0, 0, 0, 8, 0, 1, 0x01, 0x12,
            0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0,
        ];
        let mut b = j[..2].to_vec();
        b.extend(exif);
        b.extend(&j[2..]);
        let t = load_bytes(&b).unwrap();
        assert_eq!((t.width(), t.height()), (40, 80));
        assert!(
            t.to_rgb8().get_pixel(20, 5).0[0] > 200,
            "the left side is on top now"
        );
        let out = encode(
            &edit(
                t,
                &[Step::Crop {
                    x: 0.0,
                    y: 0.0,
                    w: 1.0,
                    h: 0.5,
                }],
            )
            .unwrap(),
            Type::Jpeg,
            90,
        )
        .unwrap();
        assert!(
            !out.windows(4).any(|w| w == b"Exif"),
            "no notes in what comes out"
        );
        assert_eq!(load_bytes(&out).unwrap().height(), 40);
    }

    /// A photo of an iPhone is sent to a friend without where it was taken, and stays as long as it was: a HEIC points into
    /// itself by numbers.
    #[test]
    fn a_heic_goes_without_its_place() {
        let mut tiff = b"MM\0*\0\0\0\x08".to_vec();
        // One entry for the turn mark, one that leads to the place.
        tiff.extend([0, 2, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0]);
        tiff.extend([0x88, 0x25, 0, 4, 0, 0, 0, 1, 0, 0, 0, 38, 0, 0, 0, 0]);
        // The side of the equator, and the latitude in three parts.
        tiff.extend([0, 2, 0, 1, 0, 2, 0, 0, 0, 2, b'N', 0, 0, 0]);
        tiff.extend([0, 2, 0, 5, 0, 0, 0, 3, 0, 0, 0, 68, 0, 0, 0, 0]);
        assert_eq!(tiff.len(), 68);
        let place = [
            0u8, 0, 0, 47, 0, 0, 0, 1, 0, 0, 0, 22, 0, 0, 0, 1, 0, 0, 0, 9, 0, 0, 0, 1,
        ];
        tiff.extend(place);
        let mut b = b"\0\0\0\x18ftypheic\0\0\0\0mif1heic".to_vec();
        b.extend(b"\0\0\0\x06Exif\0\0");
        b.extend(&tiff);
        b.extend(b"the picture itself <x:xmpmeta> exif:GPSLatitude=47 </x:xmpmeta> goes on");
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("a.heic");
        std::fs::write(&p, &b).unwrap();
        let out = without_place(&p).unwrap().unwrap();
        assert_eq!(out.len(), b.len());
        assert!(!out.windows(24).any(|w| w == place) && !out.windows(3).any(|w| w == b"GPS"));
        assert!(!out.windows(2).any(|w| w == b"N\0"));
        assert!(out.windows(4).any(|w| w == [0, 1, 0, 6]), "the turn mark stays");
        assert!(out.ends_with(b" goes on") && out.windows(18).any(|w| w == b"the picture itself"));
        std::fs::write(&p, &out).unwrap();
        assert!(
            without_place(&p).unwrap().is_none(),
            "nothing is left to take out"
        );
        // Cut anywhere, it is no reason to fall over.
        for n in 0..b.len() {
            std::fs::write(&p, &b[..n]).unwrap();
            without_place(&p).unwrap();
        }
    }
}
