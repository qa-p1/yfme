"""Prints the fixed revision, size and SHA-256 of each file of the models yfme can download, from Hugging Face's own
list. `rust/core/src/jobs/models.rs` is filled from this. Nothing is downloaded but small text files."""
import hashlib
import json
import sys
import urllib.request

PAIRS = ["en-de", "de-en", "en-es", "es-en", "en-fr", "fr-en", "en-it", "it-en", "en-pt", "pt-en", "en-ROMANCE", "ROMANCE-en",
         "en-hi", "hi-en", "en-ru", "ru-en", "en-zh", "zh-en", "en-jap", "jap-en", "en-ja", "ja-en", "en-ar", "ar-en", "tc-big-en-pt",
         "tc-big-en-ar", "tc-big-en-it", "en-mul", "mul-en"]


def get(url):
    with urllib.request.urlopen(url, timeout=60) as r:
        return r.read()


FIXED = [("ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1", ["ggml-base-q5_1.bin"]),
         ("csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8", "1b9656b62082e659d631466eedad15e7fa75b2e0",
          ["tokens.txt", "joiner.int8.onnx", "decoder.int8.onnx", "encoder.int8.onnx"]),
         ("Xenova/multilingual-e5-small", "761b726dd34fb83930e26aab4e9ac3899aa1fa78", ["onnx/model_int8.onnx"]),
         ("intfloat/multilingual-e5-small", "614241f622f53c4eeff9890bdc4f31cfecc418b3", ["tokenizer.json"]),
         ("Xenova/clip-vit-base-patch32", "6b7c523703ae26e39be4b03774966f8571c7f523",
          ["onnx/text_model_int8.onnx", "onnx/vision_model_int8.onnx", "tokenizer.json"])]


def main():
    for repo, rev, paths in FIXED:
        for p in paths:
            folder = "/" + p.rsplit("/", 1)[0] if "/" in p else ""
            for f in json.loads(get(f"https://huggingface.co/api/models/{repo}/tree/{rev}{folder}")):
                if f["path"] == p:
                    sha = f.get("lfs", {}).get("oid") or hashlib.sha256(get(f"https://huggingface.co/{repo}/resolve/{rev}/{p}")).hexdigest()
                    print("FIXED", repo, p, f["size"], sha)
    for pair in PAIRS:
        for owner in ("Xenova", "onnx-community"):
            repo = f"{owner}/opus-mt-{pair}"
            try:
                info = json.loads(get(f"https://huggingface.co/api/models/{repo}"))
                rev = info["sha"]
                files = json.loads(get(f"https://huggingface.co/api/models/{repo}/tree/{rev}/onnx")) + json.loads(
                    get(f"https://huggingface.co/api/models/{repo}/tree/{rev}"))
            except Exception as e:
                print(f"- {repo}: {e}")
                continue
            out = {}
            for f in files:
                name = f["path"].split("/")[-1]
                if name in ("encoder_model_quantized.onnx", "decoder_model_quantized.onnx", "decoder_model_merged_quantized.onnx"):
                    out[name] = [f["size"], f.get("lfs", {}).get("oid", "")]
                if name in ("tokenizer.json", "config.json", "generation_config.json"):
                    b = get(f"https://huggingface.co/{repo}/resolve/{rev}/{f['path']}")
                    out[name] = [len(b), hashlib.sha256(b).hexdigest()]
                    if name == "config.json":
                        c = json.loads(b)
                        out["ids"] = [c.get("decoder_start_token_id"), c.get("eos_token_id"), c.get("pad_token_id"), c.get("vocab_size")]
                    if name == "tokenizer.json":
                        t = json.loads(b)
                        out["tok"] = [t["model"]["type"], len(t["model"]["vocab"]), str(t.get("normalizer"))[:80]]
            print("MODEL", json.dumps({"repo": repo, "rev": rev, "licence": info.get("cardData", {}).get("license"), "files": out}))
            break
    return 0


if __name__ == "__main__":
    sys.exit(main())
