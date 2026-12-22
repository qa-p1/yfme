# Smart parts

Working examples of every model yfme uses. `cargo run --release` runs reading, meaning, pictures and speech;
`cargo run --release --bin translate` translates two sentences. What came out is in `docs/findings.md`.

Put these in `models/` first. The addresses are fixed to one revision; `jobs/models.rs` uses the same ones with these SHA-256 sums.

| File | From | SHA-256 | Licence |
|---|---|---|---|
| `models/w.bin` | https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base-q5_1.bin | `422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898` | MIT |
| `models/e5.onnx` | https://huggingface.co/Xenova/multilingual-e5-small/resolve/761b726dd34fb83930e26aab4e9ac3899aa1fa78/onnx/model_int8.onnx | `4d24e2bc01a447951524466ef533e52944bf48509e6552810bcee1a2711cb02c` | MIT |
| `models/e5tok.json` | https://huggingface.co/intfloat/multilingual-e5-small/resolve/614241f622f53c4eeff9890bdc4f31cfecc418b3/tokenizer.json | `0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39` | MIT |
| `models/clip_t.onnx` | https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/onnx/text_model_int8.onnx | `18845f2ccc35223bb7fec403383a131154b11ac0918df25cf51986df5efd3a21` | MIT |
| `models/clip_v.onnx` | https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/onnx/vision_model_int8.onnx | `0ab0c1b3ace708e539633af1744d5a95247fe4e14d3e08ff197ef82a6cb9bd93` | MIT |
| `models/cliptok.json` | https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/tokenizer.json | `f7f3b7af117d467b58374797691a6438d3e6b9e9cef800dfd5dced7f697a90cd` | MIT |
| `models/translate_encoder.onnx` | https://huggingface.co/Xenova/opus-mt-en-de/resolve/1ca130c44c4c5441ef16d48aae521a424ab644f7/onnx/encoder_model_quantized.onnx | `15834b45fabd2dfb8c6c029b3ca3e7289aeefd90ece798ce42bcf548d1bd3b8d` | CC-BY 4.0, name the Helsinki-NLP group in About |
| `models/translate_decoder.onnx` | https://huggingface.co/Xenova/opus-mt-en-de/resolve/1ca130c44c4c5441ef16d48aae521a424ab644f7/onnx/decoder_model_quantized.onnx | `75ef79aa9bde9e3dce9ca584c29507be5f464973f6c600c89ff419bc8de29ebc` | same |
| `models/translate_tokenizer.json` | https://huggingface.co/Xenova/opus-mt-en-de/resolve/1ca130c44c4c5441ef16d48aae521a424ab644f7/tokenizer.json | compute it when you add it | same |
| `models/text-detection.onnx` | in `assets/models/` | `a917b23dbd9524b465df7e922641b3ff2981623df4ded5a0234004ef2fee7cfe` | CC BY-SA 4.0, see `assets/models/LICENSE.md` |
| `models/text-recognition.onnx` | in `assets/models/` | `86c145c2edb96c8caed5b1ebb8f44d706408922211451c309c625157dd6061c5` | CC BY-SA 4.0, see `assets/models/LICENSE.md` |

It also reads `receipt.png`, `cat.jpg`, `car.jpg`, `bee.jpg` (any pictures of those) and `speech.f32` (16 kHz, one channel,
32-bit floats: `ffmpeg -i talk.wav -ar 16000 -ac 1 -f f32le speech.f32`).

**Worth knowing**

- `translate_tokenizer.json` has `"precompiled_charsmap": null`, which the tokenizer library refuses. Set `"normalizer"` to `null` when loading.
- Translate one sentence at a time. With two at once, one was left out.
- E5 wants `query: ` before what is searched and `passage: ` before what is kept.
- The two word-reading models are the ones `ocrs` publishes. Its author asks apps to ship their own copy, because the address may change. They read Latin letters only.
- The decoder here reads the whole sentence again for each word, which is fine for a paragraph. Use the `decoder_model_merged`
  file with its cache only if longer texts are too slow.
