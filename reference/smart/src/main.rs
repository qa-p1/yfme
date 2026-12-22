use rten::{Model, Value, ValueOrView};
use rten_tensor::{prelude::*, NdTensor};
use std::time::Instant;
type R<T> = Result<T, Box<dyn std::error::Error>>;
fn norm(v: Vec<f32>) -> Vec<f32> {
    let n = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    v.into_iter().map(|x| x / n).collect()
}
fn dot(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
fn ids(t: &tokenizers::Tokenizer, s: &str) -> R<(NdTensor<i32, 2>, NdTensor<i32, 2>)> {
    let e = t.encode(s, true).map_err(|e| e.to_string())?;
    let v: Vec<i32> = e.get_ids().iter().map(|x| *x as i32).collect();
    let n = v.len();
    Ok((
        NdTensor::from_data([1, n], v),
        NdTensor::from_data([1, n], vec![1i32; n]),
    ))
}
fn ocr() -> R<()> {
    let t = Instant::now();
    let e = ocrs::OcrEngine::new(ocrs::OcrEngineParams {
        detection_model: Some(Model::load_file("models/text-detection.onnx")?),
        recognition_model: Some(Model::load_file("models/text-recognition.onnx")?),
        ..Default::default()
    })?;
    let i = image::open("models/receipt.png")?.into_rgb8();
    let inp = e.prepare_input(ocrs::ImageSource::from_bytes(i.as_raw(), i.dimensions())?)?;
    println!("OCR {:?}\n{}", t.elapsed(), e.get_text(&inp)?);
    Ok(())
}
fn e5() -> R<()> {
    let t = Instant::now();
    let m = Model::load_file("models/e5.onnx")?;
    for n in m.input_ids() {
        println!("e5 in {:?}", m.node_info(*n).map(|i| i.name().map(String::from)));
    }
    let tk = tokenizers::Tokenizer::from_file("models/e5tok.json").map_err(|e| e.to_string())?;
    let emb = |s: &str| -> R<Vec<f32>> {
        let (a, b) = ids(&tk, s)?;
        let ty = NdTensor::from_data(a.shape(), vec![0i32; a.len()]);
        let mut inp: Vec<(rten::NodeId, ValueOrView)> = vec![
            (m.node_id("input_ids")?, a.view().into()),
            (m.node_id("attention_mask")?, b.view().into()),
        ];
        if let Ok(id) = m.node_id("token_type_ids") {
            inp.push((id, ty.view().into()));
        }
        let [o] = m.run_n(inp, [m.output_ids()[0]], None)?;
        let o: NdTensor<f32, 3> = o.try_into()?;
        let [_, n, d] = o.shape();
        Ok(norm(
            (0..d)
                .map(|k| (0..n).map(|j| o[[0, j, k]]).sum::<f32>() / n as f32)
                .collect(),
        ))
    };
    let docs = [
        "Sunday sauce, Mum's way: simmer with garlic and basil",
        "Rent contract for the flat",
        "Dentist on Friday at 9:30",
        "Balcony plants need six hours of sun",
        "Wi-Fi password for the cabin",
    ];
    let v: Vec<_> = docs
        .iter()
        .map(|d| emb(&format!("passage: {d}")))
        .collect::<R<_>>()?;
    for q in [
        "that pasta video",
        "lease agreement",
        "Zahnarzt",
        "how do I get online there",
    ] {
        let e = emb(&format!("query: {q}"))?;
        let mut s: Vec<_> = v.iter().zip(docs).map(|(x, d)| (dot(x, &e), d)).collect();
        s.sort_by(|a, b| b.0.total_cmp(&a.0));
        println!("{q:28} -> {:.3} {} | {:.3} {}", s[0].0, s[0].1, s[1].0, s[1].1);
    }
    println!("E5 {:?}", t.elapsed());
    Ok(())
}
fn clip() -> R<()> {
    let t = Instant::now();
    let (v, x) = (
        Model::load_file("models/clip_v.onnx")?,
        Model::load_file("models/clip_t.onnx")?,
    );
    let tk = tokenizers::Tokenizer::from_file("models/cliptok.json").map_err(|e| e.to_string())?;
    let mut pics = vec![];
    for f in ["cat", "rocket", "car", "bee", "receipt"] {
        let Ok(i) = image::open(format!(
            "models/{f}.{}",
            if f == "receipt" { "png" } else { "jpg" }
        )) else {
            println!("skip {f}");
            continue;
        };
        let i = i
            .resize_to_fill(224, 224, image::imageops::FilterType::CatmullRom)
            .into_rgb8();
        let (mean, sd) = (
            [0.48145466f32, 0.4578275, 0.40821073],
            [0.26862954f32, 0.26130258, 0.27577711],
        );
        let mut d = vec![0f32; 3 * 224 * 224];
        for (px, py, p) in i.enumerate_pixels() {
            for c in 0..3 {
                d[c * 224 * 224 + py as usize * 224 + px as usize] = (p[c] as f32 / 255. - mean[c]) / sd[c];
            }
        }
        let a = NdTensor::from_data([1, 3, 224, 224], d);
        let s = Instant::now();
        let id = m_out(&v, "image_embeds")?;
        let [o]: [Value; 1] = v.run_n(vec![(v.input_ids()[0], a.view().into())], [id], None)?;
        let o: NdTensor<f32, 2> = o.try_into()?;
        pics.push((f, norm(o.iter().copied().collect())));
        println!("  {f} {:?}", s.elapsed());
    }
    for q in [
        "a cat",
        "a rocket launch",
        "something to drive",
        "insect on a flower",
        "a receipt from a shop",
    ] {
        let (a, b) = ids(&tk, q)?;
        let mut inp: Vec<(rten::NodeId, ValueOrView)> = vec![(x.node_id("input_ids")?, a.view().into())];
        if let Ok(id) = x.node_id("attention_mask") {
            inp.push((id, b.view().into()));
        }
        let id = m_out(&x, "text_embeds")?;
        let [o]: [Value; 1] = x.run_n(inp, [id], None)?;
        let o: NdTensor<f32, 2> = o.try_into()?;
        let e = norm(o.iter().copied().collect());
        let mut s: Vec<_> = pics.iter().map(|(f, p)| (dot(p, &e), *f)).collect();
        s.sort_by(|a, b| b.0.total_cmp(&a.0));
        println!("{q:24} -> {:?}", s);
    }
    println!("CLIP {:?}", t.elapsed());
    Ok(())
}
fn m_out(m: &Model, n: &str) -> R<rten::NodeId> {
    Ok(m.node_id(n)?)
}
fn speech() -> R<()> {
    use whisper_rs::*;
    let b = std::fs::read("models/speech.f32")?;
    let pcm: Vec<f32> = b
        .chunks_exact(4)
        .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
        .collect();
    let t = Instant::now();
    let c = WhisperContext::new_with_params("models/w.bin", WhisperContextParameters::default())?;
    let mut s = c.create_state()?;
    let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
    p.set_print_progress(false);
    p.set_print_realtime(false);
    p.set_n_threads(4);
    s.full(p, &pcm)?;
    for g in s.as_iter() {
        println!("{:>5} {}", g.start_timestamp(), g);
    }
    println!(
        "SPEECH {:.1}s of sound in {:?}",
        pcm.len() as f32 / 16000.,
        t.elapsed()
    );
    Ok(())
}
fn main() {
    for (n, r) in [
        ("ocr", ocr()),
        ("e5", e5()),
        ("clip", clip()),
        ("speech", speech()),
    ] {
        if let Err(e) = r {
            println!("{n} FAILED {e}");
        }
    }
}
