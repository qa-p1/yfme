//! What needs the real models. They are large, so these run only when asked for, on GitHub's machines by
//! `.github/workflows/models.yml`: `cargo test -p yfme_core --test models -- --ignored --nocapture --test-threads 1`. The models are
//! downloaded once into the folder that `YFME_MODELS` names. `YFME_SAMPLE` is a recording of a voice, 16,000 samples a second.
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[path = "common/app.rs"]
mod common;
use common::*;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::{Duration, Instant};
use yfme_core::jobs::models::Models;
use yfme_core::jobs::quick::Quick;
use yfme_core::jobs::speech::{Ear, Expect};
use yfme_core::jobs::translate::Translator;
use yfme_core::jobs::words;

fn place() -> PathBuf {
    std::env::var_os("YFME_MODELS")
        .map(PathBuf::from)
        .unwrap_or_else(|| std::env::temp_dir().join("yfme-models"))
}

/// Warnings of the core go to the log of the machine.
struct Say;
impl log::Log for Say {
    fn enabled(&self, m: &log::Metadata) -> bool {
        m.level() <= log::Level::Warn && m.target().starts_with("yfme")
    }
    fn log(&self, r: &log::Record) {
        if self.enabled(r.metadata()) {
            println!("{} {}", r.level(), r.args());
        }
    }
    fn flush(&self) {}
}

async fn models(names: &[&str]) -> Models {
    if log::set_logger(&Say).is_ok() {
        log::set_max_level(log::LevelFilter::Warn);
    }
    let m = Models::new(place());
    for n in names {
        let mut out = m.get(n, &AtomicBool::new(false)).await;
        for _ in 0..3 {
            if out.is_ok() {
                break;
            }
            out = m.get(n, &AtomicBool::new(false)).await; // it goes on where it stopped
        }
        out.unwrap_or_else(|e| panic!("{n}: {}", e.code()));
        assert!(m.has(n));
    }
    m
}

// ---- words that are said ----

/// The samples of a WAV file with 16 bits and one channel.
fn samples(p: &Path) -> Vec<i16> {
    let b = std::fs::read(p).unwrap();
    let at = b.windows(4).position(|w| w == b"data").unwrap();
    let n = u32::from_le_bytes(b[at + 4..at + 8].try_into().unwrap()) as usize;
    b[at + 8..(at + 8 + n).min(b.len())]
        .as_chunks()
        .0
        .iter()
        .map(|c| i16::from_le_bytes(*c))
        .collect()
}

fn wav(p: &Path, s: &[i16]) {
    let mut b = b"RIFF".to_vec();
    b.extend((36 + s.len() as u32 * 2).to_le_bytes());
    b.extend(b"WAVEfmt ");
    b.extend(16u32.to_le_bytes());
    for x in [1u16, 1] {
        b.extend(x.to_le_bytes());
    }
    for x in [16_000u32, 32_000] {
        b.extend(x.to_le_bytes());
    }
    for x in [2u16, 16] {
        b.extend(x.to_le_bytes());
    }
    b.extend(b"data");
    b.extend((s.len() as u32 * 2).to_le_bytes());
    b.extend(s.iter().flat_map(|x| x.to_le_bytes()));
    std::fs::write(p, b).unwrap();
}

/// Where the voice begins, in samples: the first twentieth of a second that is a tenth as loud as the loudest.
fn begins(s: &[i16]) -> usize {
    let loud = |w: &[i16]| w.iter().map(|x| (*x as f64).powi(2)).sum::<f64>();
    let most = s.chunks(800).map(loud).fold(0.0, f64::max);
    s.chunks(800).position(|w| loud(w) > most / 100.0).unwrap() * 800
}

/// The small one alone, as it hears while the better one is on its way, both, and both as on a PC whose processor has no VNNI.
fn ears(m: &Models) -> [Ear; 3] {
    let small = || Ear::new(&m.path("speech.bin").unwrap()).unwrap();
    [
        small(),
        small().with(Some(Quick::new(&m.dir).unwrap())),
        small().with(Some(Quick::with(&m.dir, true).unwrap())),
    ]
}

#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the models for speech, 697 MB"]
async fn words_come_with_their_times() {
    let m = models(&["speech", "ear"]).await;
    let voice = samples(Path::new(
        &std::env::var("YFME_SAMPLE").expect("YFME_SAMPLE names a recording"),
    ));
    let voice = &voice[begins(&voice)..];
    let d = tempfile::tempdir().unwrap();
    let stop = Arc::new(AtomicBool::new(false));

    // The same sentence twice, at places that are known: after 2 seconds, and after 20.
    let mut s = vec![0i16; 2 * 16_000];
    s.extend(voice);
    s.resize(20 * 16_000, 0);
    s.extend(voice);
    s.resize(s.len() + 16_000, 0);
    let p = d.path().join("twice.wav");
    wav(&p, &s);
    // Silence, and a tone, say nothing.
    let quiet = d.path().join("quiet.wav");
    wav(&quiet, &[0; 160_000]);
    let tone = d.path().join("tone.wav");
    let t: Vec<i16> = (0..160_000)
        .map(|i| ((i as f64 * 440.0 * std::f64::consts::TAU / 16_000.0).sin() * 9_000.0) as i16)
        .collect();
    wav(&tone, &t);
    for ear in ears(&m) {
        let said = ear.hear(&p, &stop, |_| {}).unwrap();
        println!("{said:#?}");
        let all: String = said
            .iter()
            .map(|x| x.text.to_lowercase())
            .collect::<Vec<_>>()
            .join(" ")
            .replace([',', '.', ';'], "");
        for words in [
            "fellow americans",
            "your country can do for you",
            "you can do for your country",
        ] {
            assert_eq!(all.matches(words).count(), 2, "{words}: {all}");
        }
        for want in [2_000i64, 20_000] {
            let near = said.iter().map(|x| (x.ms as i64 - want).abs()).min().unwrap();
            assert!(near <= 300, "nothing begins at {want} ms: {near} ms off");
        }
        for p in [&quiet, &tone] {
            assert_eq!(ear.hear(p, &stop, |_| {}).unwrap(), [], "{}", p.display());
        }
    }
}

/// Short commands from the folder that `YFME_COMMANDS` names, as they come from the microphone. What is said in `a.wav` stands in
/// `a.txt`. `tool/say_commands.sh` makes them.
#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the models for speech, 697 MB"]
async fn commands_are_heard_soon() {
    let m = models(&["speech", "ear"]).await;
    let dir = std::env::var("YFME_COMMANDS").expect("YFME_COMMANDS names a folder");
    let stop = Arc::new(AtomicBool::new(false));
    let phrases = include_str!("commands/phrases.txt").lines().map(str::to_string);
    let expect = Expect::of("en", include_str!("commands/hint.txt")).with(phrases.collect());
    let mut all: Vec<PathBuf> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|x| x == "wav"))
        .collect();
    all.sort();
    let bare = |s: &str| -> String {
        let s = s.to_lowercase().replace('-', "");
        s.chars().filter(|c| c.is_alphanumeric() || *c == ' ').collect()
    };
    // What is expected is not heard where nobody speaks.
    let mut x = 7u32;
    let hiss: Vec<f32> = (0..48_000)
        .map(|_| {
            x = x.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (x >> 16) as f32 / 65_536.0 * 0.01 - 0.005
        })
        .collect();
    for ear in ears(&m) {
        let mut right = 0;
        for p in &all {
            let pcm: Vec<f32> = samples(p).iter().map(|x| *x as f32 / 32768.0).collect();
            let t = Instant::now();
            let said = ear.hear_samples(&pcm, &expect, &stop).unwrap();
            let took = t.elapsed();
            let got = said.iter().map(|s| s.text.as_str()).collect::<Vec<_>>().join(" ");
            let want = std::fs::read_to_string(p.with_extension("txt")).unwrap();
            let ok = bare(&got).trim() == bare(&want).trim();
            right += usize::from(ok);
            println!(
                "{} {:>5} ms  {got:?}{}",
                if ok { "ok " } else { "NOT" },
                took.as_millis(),
                if ok {
                    String::new()
                } else {
                    format!("  <- {want:?}")
                }
            );
        }
        println!("{right} of {} word for word", all.len());
        assert!(right * 10 >= all.len() * 7, "{right} of {}", all.len());
        let said = ear.hear_samples(&hiss, &expect, &stop).unwrap();
        assert_eq!(said, [], "in a quiet room");
    }
}

// ---- meaning ----

#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the model for meaning, 135 MB"]
async fn sixty_things_and_forty_searches() {
    models(&["meaning"]).await;
    let list: Value = serde_json::from_str(include_str!("searches.json")).unwrap();
    let things = list["things"].as_array().unwrap();
    let searches = list["searches"].as_array().unwrap();
    let nothing = list["nothing"].as_array().unwrap();
    assert_eq!((things.len(), searches.len(), nothing.len()), (60, 40, 10));

    let a = app("Desk PC").await;
    let to = a.core.dir.join("models");
    std::fs::create_dir_all(&to).unwrap();
    for (n, ..) in Models::needs("meaning") {
        std::fs::copy(place().join(&n), to.join(&n)).unwrap();
    }
    let mut ids = vec![];
    for t in things {
        ids.push(a.drop(json!({ "kind": "text", "text": t })).await);
    }
    a.run(json!({ "t": "job.on", "job": "meaning", "on": true }))
        .await
        .unwrap();
    let t = Instant::now();
    loop {
        let n: u64 = a
            .core
            .log
            .lock_for_tests()
            .query_row(
                "SELECT COUNT(DISTINCT thing) FROM vectors WHERE kind='meaning'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        if n >= 60 {
            break;
        }
        assert!(t.elapsed() < Duration::from_secs(300), "{n} of 60 were read");
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
    let find = |s: String| {
        let a = &a;
        async move {
            let f = a
                .call(json!({ "q": "find", "text": s, "query": {}, "limit": 10 }))
                .await
                .unwrap();
            f["words"]
                .as_array()
                .unwrap()
                .iter()
                .chain(f["meaning"].as_array().unwrap())
                .map(|h| h["thing"]["id"].as_str().unwrap().to_string())
                .collect::<Vec<_>>()
        }
    };
    let mut right = 0;
    for s in searches {
        let (q, n) = (s[0].as_str().unwrap(), s[1].as_u64().unwrap() as usize);
        let got = find(q.into()).await;
        let ok = got.first() == Some(&ids[n]);
        right += ok as u32;
        if !ok {
            let what = |i: &String| things[ids.iter().position(|x| x == i).unwrap()].clone();
            println!(
                "\"{q}\" should give {} and gives {:?}",
                things[n],
                got.iter().take(3).map(what).collect::<Vec<_>>()
            );
        }
    }
    let mut wrong = vec![];
    for s in nothing {
        let got = find(s.as_str().unwrap().into()).await;
        if !got.is_empty() {
            wrong.push((s.clone(), got.len()));
        }
    }
    println!("{right} of 40 are first. Something was shown for nothing: {wrong:?}");
    assert!(right >= 32, "{right} of 40");
    assert_eq!(wrong, []);
}

/// The numbers themselves, to look at another rule without the model: 8 bits each, one line a text. Only with `YFME_DUMP`.
#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the model for meaning, 135 MB"]
async fn numbers_of_the_searches() {
    if std::env::var_os("YFME_DUMP").is_none() {
        return;
    }
    let m = models(&["meaning"]).await;
    let list: Value = serde_json::from_str(include_str!("searches.json")).unwrap();
    let meaning = yfme_core::jobs::meaning::Meaning::open(&m).unwrap();
    let say = |what: &str, v: Vec<f32>| {
        let b: String = v
            .iter()
            .map(|x| format!("{:02x}", (x * 400.0).round().clamp(-127.0, 127.0) as i8))
            .collect();
        println!("DUMP {what} {b}");
    };
    for t in list["things"].as_array().unwrap() {
        say("thing", meaning.kept(t.as_str().unwrap()).unwrap());
        say("thing_as_query", meaning.asked(t.as_str().unwrap()).unwrap());
    }
    for q in list["searches"].as_array().unwrap() {
        say("search", meaning.asked(q[0].as_str().unwrap()).unwrap());
    }
    for q in list["nothing"].as_array().unwrap() {
        say("nothing", meaning.asked(q.as_str().unwrap()).unwrap());
    }
}

// ---- translating ----

/// What has to be there afterwards: numbers, and a name.
const SENTENCES: [(&str, &[&str], &str); 10] = [
    (
        "The train to Berlin leaves at 14:35 from platform 12.",
        &["14", "35", "12"],
        "Berlin",
    ),
    ("Anna paid 250 euros for the bicycle.", &["250"], "Anna"),
    ("Peter was born on 17 March 1984.", &["17", "1984"], "Peter"),
    ("Please bring 45 chairs to the hall.", &["45"], ""),
    ("Our flight to Madrid has the number 4821.", &["4821"], "Madrid"),
    ("The code for the door is 7319.", &["7319"], ""),
    ("Maria lives at number 68, on the third floor.", &["68"], "Maria"),
    (
        "The invoice of 1250 dollars is due in 30 days.",
        &["1250", "30"],
        "",
    ),
    ("David ran 42 kilometres in Paris.", &["42"], "Paris"),
    ("The warranty ends in 2029.", &["2029"], ""),
];

/// Digits of every script as ours, and nothing between thousands.
fn digits(s: &str) -> String {
    let s: Vec<char> = s
        .chars()
        .map(|c| match c {
            '०'..='९' => char::from(b'0' + (c as u32 - '०' as u32) as u8),
            '٠'..='٩' => char::from(b'0' + (c as u32 - '٠' as u32) as u8),
            '０'..='９' => char::from(b'0' + (c as u32 - '０' as u32) as u8),
            c => c,
        })
        .collect();
    let digit = |i: Option<&char>| i.is_some_and(char::is_ascii_digit);
    s.iter()
        .enumerate()
        .filter(|(i, c)| {
            let three = (1..=3).all(|n| digit(s.get(i + n))) && !digit(s.get(i + 4));
            !(matches!(c, '.' | ',' | ' ' | '\u{a0}' | '\u{202f}') && *i > 0 && digit(s.get(i - 1)) && three)
        })
        .map(|(_, c)| *c)
        .collect()
}

#[test]
fn digits_of_every_script() {
    assert_eq!(
        digits("1.250 Dollar, 14:35, ٤٥, ६८"),
        "1250 Dollar, 14:35, 45, 68"
    );
    assert_eq!(digits("in 2029, 12."), "in 2029, 12.");
}

#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the models for translating, about 100 MB for each direction"]
async fn ten_sentences_keep_their_numbers_and_names() {
    let all = std::env::var("YFME_LANGUAGES").unwrap_or_else(|_| "de es fr it pt ru zh ar ja".into());
    let mut bad: Vec<String> = vec![];
    for lang in all.split_whitespace() {
        // Only into English: the other way is bad and not listed.
        if lang == "ja" {
            let m = models(&["translate:ja-en"]).await;
            let ret = Translator::open(&m, "ja", "en").unwrap();
            for (s, number, word) in [
                ("ドアの暗証番号は7319です。", "7319", "code"),
                ("保証は2029年に終わります。", "2029", "guarantee"),
                ("ベルリン行きの列車は12番線から出発します。", "12", "berlin"),
                ("椅子を45脚持ってきてください。", "45", "please"),
            ] {
                let y = ret.text(s, |_| true).unwrap();
                println!("ja: {s}\n    {y}");
                let low = y
                    .to_lowercase()
                    .replace("warranty", "guarantee")
                    .replace("password", "code");
                if !digits(&y).contains(number) || !low.contains(word) {
                    bad.push(format!("ja: {s} -> {y}"));
                }
            }
            continue;
        }
        let (there, back) = (format!("translate:en-{lang}"), format!("translate:{lang}-en"));
        let m = models(&[&there, &back]).await;
        let go = Translator::open(&m, "en", lang).unwrap();
        let ret = Translator::open(&m, lang, "en").unwrap();
        for (s, numbers, name) in SENTENCES {
            let x = go.text(s, |_| true).unwrap();
            let y = ret.text(&x, |_| true).unwrap();
            println!("{lang}: {s}\n    {x}\n    {y}");
            // Other alphabets write a name their own way, so there it is looked for in the way back.
            let latin = matches!(lang, "de" | "es" | "fr" | "it" | "pt");
            if numbers.iter().any(|n| !digits(&x).contains(n)) {
                bad.push(format!("{lang}, a number: {s} -> {x}"));
            }
            // 2:35 in the afternoon is the same time.
            let y_ = y
                .to_lowercase()
                .replace("2:35 pm", "14:35")
                .replace("2:35 p.m.", "14:35");
            if numbers.iter().any(|n| !digits(&y_).contains(n)) {
                bad.push(format!("{lang} and back, a number: {x} -> {y}"));
            }
            // María, París, Parigi, Berlim.
            let stem: String = name.chars().take(3).collect();
            if latin && !x.contains(&stem) {
                bad.push(format!("{lang}, a name: {s} -> {x}"));
            }
            if x.trim() == s {
                bad.push(format!("{lang}: not translated: {s}"));
            }
        }
        // Two sentences give two, and an empty line stays.
        let two = go
            .text("I am here. You are there.\n\nGood night.", |_| true)
            .unwrap();
        if two.lines().count() != 3 || !two.lines().nth(1).unwrap().is_empty() {
            bad.push(format!("{lang}: lines: {two:?}"));
        }
        // 200 MB for each language: the machine has room for a few only.
        for n in [there, back] {
            m.remove(&n).unwrap();
        }
    }
    assert!(bad.is_empty(), "{} are wrong:\n{}", bad.len(), bad.join("\n"));
}

// ---- pictures ----

#[tokio::test(flavor = "multi_thread")]
#[ignore = "needs the models for pictures, 155 MB"]
async fn a_picture_is_found_by_what_it_shows() {
    use yfme_core::jobs::meaning::Eye;
    let m = models(&["picture"]).await;
    let (see, read) = (Eye::open(&m, true).unwrap(), Eye::open(&m, false).unwrap());
    let red =
        image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(400, 300, image::Rgb([220, 20, 20])));
    let sky = image::DynamicImage::ImageRgb8(image::RgbImage::from_fn(400, 300, |_, y| {
        image::Rgb(if y < 180 {
            [110, 170, 235]
        } else {
            [40, 130 + (y % 20) as u8, 40]
        })
    }));
    let dot = |a: &[f32], b: &[f32]| a.iter().zip(b).map(|(x, y)| x * y).sum::<f32>();
    let pictures = [see.look(&red).unwrap(), see.look(&sky).unwrap()];
    for (words, right) in [("a plain red surface", 0), ("a green meadow under a blue sky", 1)] {
        let q = read.words(words).unwrap();
        let s = pictures.each_ref().map(|p| dot(p, &q));
        println!("{words}: {s:?}");
        assert!(s[right] > s[1 - right], "{words}");
    }
}

/// The models for words lie in the app, so this one needs a picture only: `YFME_PAGE`, a photo or a scan, and `YFME_PAGE_WORDS`,
/// words that stand on it.
#[test]
#[ignore = "needs a picture with words"]
fn words_in_a_picture() {
    let p = std::env::var("YFME_PAGE").expect("YFME_PAGE names a picture");
    let want = std::env::var("YFME_PAGE_WORDS").expect("YFME_PAGE_WORDS says what stands on it");
    let i = image::open(p).unwrap();
    for turn in [0, 90, 270] {
        let i = match turn {
            0 => i.clone(),
            90 => i.rotate90(),
            _ => i.rotate270(),
        };
        let got = words::text_of(&words::read(&i).unwrap()).to_lowercase();
        println!("{turn} degrees: {got}");
        let all: Vec<&str> = want.split_whitespace().collect();
        let there = all.iter().filter(|w| got.contains(&w.to_lowercase())).count();
        assert!(there * 10 >= all.len() * 9, "{there} of {} words", all.len());
    }
}
