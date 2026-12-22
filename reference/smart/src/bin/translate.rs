use rten::{Model, ValueOrView};
use rten_tensor::{prelude::*, NdTensor};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let t = std::time::Instant::now();
    let (e, d) = (
        Model::load_file("models/translate_encoder.onnx")?,
        Model::load_file("models/translate_decoder.onnx")?,
    );
    let tk = tokenizers::Tokenizer::from_file("models/translate_tokenizer.json").map_err(|e| e.to_string())?;
    for s in [
        "Bring the big pot. Sam has the keys, meet at the bakery at eight.",
        "The warranty ends in March.",
    ] {
        let v: Vec<i32> = tk
            .encode(s, true)
            .map_err(|e| e.to_string())?
            .get_ids()
            .iter()
            .map(|x| *x as i32)
            .collect();
        let n = v.len();
        let (a, m) = (
            NdTensor::from_data([1, n], v),
            NdTensor::from_data([1, n], vec![1i32; n]),
        );
        let [h] = e.run_n(
            vec![
                (e.node_id("input_ids")?, a.view().into()),
                (e.node_id("attention_mask")?, m.view().into()),
            ],
            [e.output_ids()[0]],
            None,
        )?;
        let h: NdTensor<f32, 3> = h.try_into()?;
        let mut out = vec![58100i32];
        while out.len() < 80 {
            let o = NdTensor::from_data([1, out.len()], out.clone());
            let inp: Vec<(rten::NodeId, ValueOrView)> = vec![
                (d.node_id("input_ids")?, o.view().into()),
                (d.node_id("encoder_attention_mask")?, m.view().into()),
                (d.node_id("encoder_hidden_states")?, h.view().into()),
            ];
            let [l] = d.run_n(inp, [d.output_ids()[0]], None)?;
            let l: NdTensor<f32, 3> = l.try_into()?;
            let [_, r, k] = l.shape();
            let best = (0..k)
                .filter(|i| *i != 58100)
                .max_by(|x, y| l[[0, r - 1, *x]].total_cmp(&l[[0, r - 1, *y]]))
                .unwrap() as i32;
            if best == 0 {
                break;
            }
            out.push(best);
        }
        println!(
            "{}",
            tk.decode(&out[1..].iter().map(|x| *x as u32).collect::<Vec<_>>(), true)
                .map_err(|e| e.to_string())?
        );
    }
    println!("{:?}", t.elapsed());
    Ok(())
}
