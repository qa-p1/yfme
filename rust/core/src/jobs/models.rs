//! The models yfme can download: from Hugging Face, at one fixed revision, checked by their hash. Only when
//! the person switches a feature on. `tool/list_models.py` prints this list anew.
use crate::{hex, link, CoreError, Result};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

const HOST: &str = "https://huggingface.co";

const QUICK: &str = "csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8";
const QUICK_REV: &str = "1b9656b62082e659d631466eedad15e7fa75b2e0";

/// One file of a model.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct File {
    pub name: &'static str,
    pub repo: &'static str,
    pub rev: &'static str,
    pub path: &'static str,
    pub size: u64,
    pub sha256: &'static str,
}

/// A direction of translation.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pair {
    pub from: &'static str,
    pub to: &'static str,
    pub repo: &'static str,
    pub rev: &'static str,
    /// The word every answer starts with.
    pub start: i32,
    /// Put before each sentence, where one model knows several languages.
    pub first: &'static str,
    pub encoder: (u64, &'static str),
    pub decoder: (u64, &'static str),
    pub words: (u64, &'static str),
}

/// The first one hears every language. With it alone the words are read already, while the others come.
pub const SPEECH: &[File] = &[
    File {
        name: "speech.bin",
        repo: "ggerganov/whisper.cpp",
        rev: "5359861c739e955e79d9a303bcbc70fb988958b1",
        path: "ggml-base-q5_1.bin",
        size: 59_707_625,
        sha256: "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898",
    },
    File {
        name: "quick-words.txt",
        repo: QUICK,
        rev: QUICK_REV,
        path: "bpe.vocab",
        size: 117_408,
        sha256: "41d5e71b3591642eff088151efd7acd4e750124cc0054c8ba9fa3245187a4804",
    },
    File {
        name: "quick-choose.onnx",
        repo: QUICK,
        rev: QUICK_REV,
        path: "joiner.int8.onnx",
        size: 6_355_277,
        sha256: "cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98",
    },
    File {
        name: "quick-remember.onnx",
        repo: QUICK,
        rev: QUICK_REV,
        path: "decoder.int8.onnx",
        size: 11_845_274,
        sha256: "0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5",
    },
    File {
        name: "quick-listen.onnx",
        repo: QUICK,
        rev: QUICK_REV,
        path: "encoder.int8.onnx",
        size: 653_312_901,
        sha256: "75746d7d8c3c386eb12e4a853f97bc821c577f2635aba078777ed3466c5dfd2f",
    },
];

pub const MEANING: &[File] = &[
    File {
        name: "meaning.onnx",
        repo: "Xenova/multilingual-e5-small",
        rev: "761b726dd34fb83930e26aab4e9ac3899aa1fa78",
        path: "onnx/model_int8.onnx",
        size: 118_054_593,
        sha256: "4d24e2bc01a447951524466ef533e52944bf48509e6552810bcee1a2711cb02c",
    },
    File {
        name: "meaning.json",
        repo: "intfloat/multilingual-e5-small",
        rev: "614241f622f53c4eeff9890bdc4f31cfecc418b3",
        path: "tokenizer.json",
        size: 17_082_730,
        sha256: "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39",
    },
];

const CLIP: &str = "Xenova/clip-vit-base-patch32";
const CLIP_REV: &str = "6b7c523703ae26e39be4b03774966f8571c7f523";
pub const PICTURE: &[File] = &[
    File {
        name: "picture-words.onnx",
        repo: CLIP,
        rev: CLIP_REV,
        path: "onnx/text_model_int8.onnx",
        size: 64_070_791,
        sha256: "18845f2ccc35223bb7fec403383a131154b11ac0918df25cf51986df5efd3a21",
    },
    File {
        name: "picture.onnx",
        repo: CLIP,
        rev: CLIP_REV,
        path: "onnx/vision_model_int8.onnx",
        size: 88_648_877,
        sha256: "0ab0c1b3ace708e539633af1744d5a95247fe4e14d3e08ff197ef82a6cb9bd93",
    },
    File {
        name: "picture.json",
        repo: CLIP,
        rev: CLIP_REV,
        path: "tokenizer.json",
        size: 2_224_119,
        sha256: "f7f3b7af117d467b58374797691a6438d3e6b9e9cef800dfd5dced7f697a90cd",
    },
];

/// English to Japanese is left out: the only free model was made from the Bible and translates badly.
#[rustfmt::skip]
pub const PAIRS: &[Pair] = &[
    Pair { from: "en", to: "de", repo: "Xenova/opus-mt-en-de", rev: "1ca130c44c4c5441ef16d48aae521a424ab644f7", start: 58100, first: "", encoder: (49366942, "15834b45fabd2dfb8c6c029b3ca3e7289aeefd90ece798ce42bcf548d1bd3b8d"), decoder: (56281702, "75ef79aa9bde9e3dce9ca584c29507be5f464973f6c600c89ff419bc8de29ebc"), words: (5498450, "8e0fcf45621ea87fa680c7f9969c37a7f819c1f4c7658a2e6e0879b866a14b17") },
    Pair { from: "de", to: "en", repo: "Xenova/opus-mt-de-en", rev: "399dfd68706739fffd503f876093e455ae268a06", start: 58100, first: "", encoder: (49366942, "4cedda8f8c89b72a42b3c6cd1e7a27f2de24457093e3bf80cb3e46829641fcd8"), decoder: (56281702, "e44c1c4b50e8f51e49d4d5e54a9af1550dc74763d4023644a38af62611e6efc9"), words: (5498450, "8e0fcf45621ea87fa680c7f9969c37a7f819c1f4c7658a2e6e0879b866a14b17") },
    Pair { from: "en", to: "es", repo: "Xenova/opus-mt-en-es", rev: "4b002a4c7edd54a7ced58877258b87f7efd3f892", start: 65000, first: "", encoder: (52899742, "03434edd1147e6c49e22066e9dc5888235e99cc35a6711d1c4ea5b06455d5da9"), decoder: (59842102, "2b45074cc819f1d901e40510d7bc0781d99327d16c7eca04518c4ee0c3d6ba10"), words: (6262682, "285eb29e7155ee48851a77960797813f86a125f70d2c1a124f613f1fbd2b19c3") },
    Pair { from: "es", to: "en", repo: "Xenova/opus-mt-es-en", rev: "eadfd7c658a9d8929ac3b8e996b68a68e2c7d480", start: 65000, first: "", encoder: (52899742, "c01e70f8455efc350831aa2af7ed187b16829241f0018ba07d1ba643a391bc18"), decoder: (59842102, "d518f1f0041b2831f0aeb5a087cf899742cd9d4b574f6b98ad9f816b8c06925b"), words: (6262682, "285eb29e7155ee48851a77960797813f86a125f70d2c1a124f613f1fbd2b19c3") },
    Pair { from: "en", to: "fr", repo: "Xenova/opus-mt-en-fr", rev: "28726206f80896b90035bd99cccd5cc1e151f916", start: 59513, first: "", encoder: (50090398, "0a81bdba62f53223740a8c6c6f58e716eba8ea1f92dfa569caf27ed5e3b6a0f7"), decoder: (57010810, "bdacc5f38e4d2b805a2fc9f38cf43844cdea56666e735137dbacf2a54a785257"), words: (5637839, "8391785c1a2139e7af4678571ccd8dc654ecbb72e4be186940f65d7c604f0246") },
    Pair { from: "fr", to: "en", repo: "Xenova/opus-mt-fr-en", rev: "6b166a182780e118c997879d0ad5be4b53671644", start: 59513, first: "", encoder: (50090398, "e727cb26ac6bf816394c49671af69c9ae5798868fed1e40849872415dffc1772"), decoder: (57010810, "8c5a0c5d113a1c4c5ae46e014aacf770f3bff2109fe8b74ead6aae5c5f408ffc"), words: (5637839, "8391785c1a2139e7af4678571ccd8dc654ecbb72e4be186940f65d7c604f0246") },
    Pair { from: "en", to: "it", repo: "Xenova/opus-mt-en-it", rev: "075406e3c8c2c30634d4a1bd8f00c21d9e162011", start: 80034, first: "", encoder: (60597150, "b51c5110c7ba356ef01ee400d427afe162e657de1d7a2e9a40deedd811b49e6f"), decoder: (67599646, "d5c77fd7f60eebdf81d3f6f6fecd8e6804529cbcbecc2bb742fd60f225e2cf3e"), words: (7904597, "fb93411d5198eb85753bbd68e9ac24ccb42071003214851b2f37c81f2ea50416") },
    Pair { from: "it", to: "en", repo: "Xenova/opus-mt-it-en", rev: "fd0b89b9c052adc1f2f64152f555aa17353728be", start: 80378, first: "", encoder: (60773278, "a025d2d85c90da23880116b67175e43e71921d8d2bf446b9f1eacdc86015aa4c"), decoder: (67777150, "203bac7b98e438e65e1ddfcbec254ffb6811e6a8f4f71e93517ca9550323bf6e"), words: (7942314, "c19e1dac8287ec5c5d47a0d81be5e0fd11755666b996c764ef4d13bb8117e3a2") },
    Pair { from: "en", to: "pt", repo: "Xenova/opus-mt-en-ROMANCE", rev: "9d2ba69ac80c8e8453c3d9a1e2323a0e7b8ca3cd", start: 65000, first: ">>pt<<", encoder: (52899742, "b4ddfd9338ba3d7c6b9c2d1410ed94fb7e06741226918cef6148031101bbd019"), decoder: (59842102, "ec98bfea479f392987bc0eb5696dbf9b042556144c9da249688b54b462a068bc"), words: (6117691, "31cabbd7e3857f21bcde266b0e84585ef3282133acce42d3765e8f31cb5f4040") },
    Pair { from: "pt", to: "en", repo: "Xenova/opus-mt-ROMANCE-en", rev: "f60feaabe8bb435a5871e7702b25f53a01e770f8", start: 65000, first: "", encoder: (52899741, "13750ba31ee80c88f6bbb28aa03320674c50394efb95f791d5c4f5c8894232bf"), decoder: (59842101, "955cc7be5a942ddef39e9721b7abd888837f41ba65983a86eb428b1bbf23e05c"), words: (6120151, "34979cc78f4dfa92f7b39ad8f0d4068dc7d1be61940f09db5ac77818e013bd99") },
    Pair { from: "en", to: "ru", repo: "Xenova/opus-mt-en-ru", rev: "e050376e960175e8ddc5cff85025dc8436cddd68", start: 62517, first: "", encoder: (51628446, "97f28d8295d231b7da721ded06fa8c034787df2122cd8f85b904abdc4d15bd53"), decoder: (58560874, "7e4e602c31130176b086cd4bf31d6d08d44a6a367617e910870e0ea3e5408574"), words: (7205388, "981cd3d9fef6bb4dda8082afda716b65deb6717cb3ef35ac0b57002c09dec2bb") },
    Pair { from: "ru", to: "en", repo: "Xenova/opus-mt-ru-en", rev: "afe8c6c738ec81b6d033fd8f44f9678a639a7c67", start: 62517, first: "", encoder: (51628446, "c10df0466540534bb70c4402d539c349b8bfa9968184cad89f51408cf13e7eb7"), decoder: (58560874, "d880abf58612013815554ef55c98d0f28b68190b2cb6f65c39d6e834f51dda8c"), words: (7205388, "981cd3d9fef6bb4dda8082afda716b65deb6717cb3ef35ac0b57002c09dec2bb") },
    Pair { from: "en", to: "zh", repo: "Xenova/opus-mt-en-zh", rev: "046f55aec303cdee3e0318604406d4df20f1e8ea", start: 65000, first: ">>cmn_Hans<<", encoder: (52899742, "d3b7912bf6a9bd27e4c074c2df91d4ff3d5b4bc5f7f6c8d7cc9c805c98fbafee"), decoder: (59842102, "2c66a3981099b40edbb3a0d65e015d05964d42fecb9780f8422776eff5939112"), words: (6380952, "d0c7da27056e8f42adce9e76d8e792e5daa64e15f5acd2e7aabf0121877dd4c1") },
    Pair { from: "zh", to: "en", repo: "Xenova/opus-mt-zh-en", rev: "39d480d52a9ea3065a1f117adfe4dbc55de10e6f", start: 65000, first: "", encoder: (52899742, "84d5e171b626bc8b6b220d022ac58696e9528c25deeacca62b5cbf4364547a99"), decoder: (59842102, "debcc3054b9ff9aaed972bd6e251a459abe1e2f1402da1efa63163dc2f46ef73"), words: (6381339, "b306d0301cf280bfd647d7067b5ade2a97b987e6d678df110703c002433643ff") },
    Pair { from: "ja", to: "en", repo: "Xenova/opus-mt-ja-en", rev: "1a906cfaaf7c8f4193f67f5885c082aa6dbd9d16", start: 60715, first: "", encoder: (50705822, "345262b16bcdda1468b0f3380c112b7ce79f731176b4b1d21f6edd5b2ae0d25c"), decoder: (57631042, "ec639efdbb8dd9a5c458ab3aeeaee34402b21200eb9c24a95a32a16f0bb22d66"), words: (5991485, "770ff2855437cf44f1f110550c5a9dca773253a167aeac36076b2073d259aa3b") },
    Pair { from: "en", to: "ar", repo: "Xenova/opus-mt-en-ar", rev: "034a684356c19021a187cda4d7f823298b913921", start: 62801, first: "", encoder: (51773854, "53c354d87ced44b39085fe8a46a25f09ea4578d442dbce9663f3977228f8a04e"), decoder: (58707418, "94e6bdf90866151787d014b7b77be0adb0f036418ee04d235ec01238aa8426b9"), words: (6748848, "109bb62e1c598287f5960616c869e15be54785a3c2906903dafe044241d50b61") },
    Pair { from: "ar", to: "en", repo: "Xenova/opus-mt-ar-en", rev: "09c7556866400dcc53562ba8d7035119e7d9a2c1", start: 62833, first: "", encoder: (51790238, "d9b0d612acff86cf87634b49bda566d1ef39b312837de549786ea18fecefc708"), decoder: (58723930, "66f2be0af1ad3d875315f7e8ad2de4f8248fba75dc7173b1a93bf48023041e80"), words: (6734647, "86c78b55d2428e4479e21ce4c27266f7c5e1d52bcabcadff29bfda77f6ad3200") },
];

impl Pair {
    pub fn name(&self) -> String {
        format!("translate:{}-{}", self.from, self.to)
    }
    pub fn files(&self) -> Vec<(String, String, u64, &'static str)> {
        let url = |p: &str| format!("{HOST}/{}/resolve/{}/{p}", self.repo, self.rev);
        let n = |p: &str| format!("{}-{}-{p}", self.from, self.to);
        vec![
            (
                n("encoder.onnx"),
                url("onnx/encoder_model_quantized.onnx"),
                self.encoder.0,
                self.encoder.1,
            ),
            (
                n("decoder.onnx"),
                url("onnx/decoder_model_quantized.onnx"),
                self.decoder.0,
                self.decoder.1,
            ),
            (n("words.json"), url("tokenizer.json"), self.words.0, self.words.1),
        ]
    }
}

pub fn pair(from: &str, to: &str) -> Option<&'static Pair> {
    PAIRS.iter().find(|p| p.from == from && p.to == to)
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Size {
    pub all: u64,
    pub here: u64,
}

/// What a feature needs on the disk: name, address, size, hash.
pub type Need = (String, String, u64, &'static str);

pub struct Models {
    pub dir: PathBuf,
    /// Another address in place of Hugging Face. Tests set it.
    host: Option<String>,
}

impl Models {
    pub fn new(dir: PathBuf) -> Models {
        Models { dir, host: None }
    }

    pub fn at(dir: PathBuf, host: &str) -> Models {
        Models {
            dir,
            host: Some(host.into()),
        }
    }

    /// `speech`, `meaning`, `picture`, `translate:de-en`.
    pub fn needs(name: &str) -> Vec<Need> {
        let list = |f: &[File]| {
            f.iter()
                .map(|f| {
                    (
                        f.name.to_string(),
                        format!("{HOST}/{}/resolve/{}/{}", f.repo, f.rev, f.path),
                        f.size,
                        f.sha256,
                    )
                })
                .collect()
        };
        match name {
            "speech" => list(SPEECH),
            "meaning" => list(MEANING),
            "picture" => list(PICTURE),
            n => n
                .strip_prefix("translate:")
                .and_then(|p| p.split_once('-'))
                .and_then(|(a, b)| pair(a, b))
                .map(Pair::files)
                .unwrap_or_default(),
        }
    }

    pub fn size(&self, name: &str) -> Size {
        let mut s = Size::default();
        for (n, _, size, _) in Self::needs(name) {
            s.all += size;
            s.here += match (
                self.dir.join(&n).metadata(),
                self.dir.join(format!("{n}.part")).metadata(),
            ) {
                (Ok(m), _) => m.len(),
                (_, Ok(m)) => m.len().min(size.saturating_sub(1)),
                _ => 0,
            };
        }
        s
    }

    pub fn has(&self, name: &str) -> bool {
        let n = Self::needs(name);
        !n.is_empty()
            && n.iter()
                .all(|(n, _, size, _)| self.dir.join(n).metadata().is_ok_and(|m| m.len() == *size))
    }

    /// Whether a feature can be used, also while a better model for it is still on its way.
    pub fn works(&self, name: &str) -> bool {
        self.has(name) || name == "speech" && self.dir.join(SPEECH[0].name).exists()
    }

    /// Somebody asked for it, and yfme was closed before all of it came.
    pub fn begun(&self, name: &str) -> bool {
        let here = |f: String| self.dir.join(f).exists();
        !self.has(name)
            && Self::needs(name).into_iter().enumerate().any(|(i, (n, ..))| {
                // The first one for speech may be from an earlier yfme, which had no more. The rest is only fetched when somebody says so.
                here(format!("{n}.part")) || here(n) && (name != "speech" || i > 0)
            })
    }

    /// The better ear, once all of it is here.
    pub fn quick(&self) -> bool {
        self.has("speech")
    }

    pub fn path(&self, file: &str) -> Result<PathBuf> {
        let p = self.dir.join(file);
        if p.exists() {
            Ok(p)
        } else {
            Err(CoreError::NoModel)
        }
    }

    pub fn remove(&self, name: &str) -> Result<()> {
        for (n, ..) in Self::needs(name) {
            for f in [n.clone(), format!("{n}.part")] {
                match std::fs::remove_file(self.dir.join(f)) {
                    Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(e.into()),
                    _ => {}
                }
            }
        }
        Ok(())
    }

    /// Downloads what is missing, going on where it stopped, and checks each file before it counts.
    pub async fn get(&self, name: &str, stop: &AtomicBool) -> Result<()> {
        let needs = Self::needs(name);
        if needs.is_empty() {
            return Err(CoreError::NotSupported("model"));
        }
        std::fs::create_dir_all(&self.dir)?;
        for (n, url, size, sha) in needs {
            let to = self.dir.join(&n);
            if to.metadata().is_ok_and(|m| m.len() == size) {
                continue;
            }
            let url = match &self.host {
                Some(h) => url.replace(HOST, h),
                None if crate::node::offline() => return Err(CoreError::Link("offline".into())),
                None => url,
            };
            fetch(&url, &to, size, sha, stop).await?;
        }
        Ok(())
    }
}

pub fn sha256(path: &Path) -> Result<String> {
    let mut f = std::fs::File::open(path)?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            return Ok(hex(&h.finalize()));
        }
        h.update(&buf[..n]);
    }
}

async fn fetch(url: &str, to: &Path, size: u64, sha: &str, stop: &AtomicBool) -> Result<()> {
    let part = to.with_file_name(format!(
        "{}.part",
        to.file_name().and_then(|n| n.to_str()).unwrap_or("model")
    ));
    let client = crate::web::client()?;
    for round in 0..2 {
        let mut have = part.metadata().map(|m| m.len()).unwrap_or(0);
        if have > size {
            std::fs::remove_file(&part)?;
            have = 0;
        }
        if have < size {
            let mut r = client
                .get(url)
                .header("range", format!("bytes={have}-"))
                .send()
                .await
                .map_err(link)?;
            if !r.status().is_success() {
                return Err(CoreError::Link(format!("answer {}", r.status().as_u16())));
            }
            let mut f = if r.status().as_u16() == 206 {
                std::fs::OpenOptions::new()
                    .append(true)
                    .create(true)
                    .open(&part)?
            } else {
                have = 0;
                std::fs::File::create(&part)?
            };
            while let Some(b) = r.chunk().await.map_err(link)? {
                have += b.len() as u64;
                if have > size {
                    break;
                }
                f.write_all(&b)?;
                if stop.load(Ordering::Relaxed) {
                    return Err(CoreError::Refused("stopped"));
                }
            }
            f.sync_all()?;
        }
        let p = part.clone();
        let got = tokio::task::spawn_blocking(move || sha256(&p))
            .await
            .map_err(link)??;
        if have == size && got == sha {
            std::fs::rename(&part, to)?;
            return Ok(());
        }
        if have < size {
            return Err(CoreError::Link("cut off".into())); // what came stays, the next try goes on from there
        }
        std::fs::remove_file(&part)?;
        if round == 1 {
            break;
        }
    }
    Err(CoreError::Damaged)
}
