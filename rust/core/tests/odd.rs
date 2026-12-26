//! Nothing that somebody writes, copies or brings in may stop yfme. Everything that reads words gets made-up ones: pieces of what it
//! knows, mixed with letters of other alphabets, signs that are longer than they look, and numbers that are too large.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::panic::{catch_unwind, AssertUnwindSafe};
use yfme_core::{bring, facts, page, query, remind, sums, time};

const PIECES: &[&str] = &[
    "tomorrow",
    "every",
    "month",
    "first of",
    "at",
    "in",
    "half",
    "quarter to",
    "past",
    "twenty",
    "-five",
    "5",
    "31",
    "99999",
    "0",
    "24:00",
    "7pm",
    "12.03.",
    "2026-02-30",
    "3/12",
    "9h30",
    "1.234,56",
    "€",
    "£12.50",
    "EUR",
    "USD",
    "total",
    "summe",
    "gate",
    "seat 12A",
    "code 482913",
    "%",
    "of",
    "+",
    "-",
    "*",
    "/",
    "(",
    ")",
    "^",
    "=",
    "km",
    "miles",
    "to",
    "kg",
    "1e308",
    "0.0000001",
    "9223372036854775807",
    "warranty",
    "2 years",
    "garantie",
    "200 g",
    "½",
    "¾ cup",
    "tbsp",
    "flour",
    "street",
    "Straße",
    "ß",
    "İ",
    "ı",
    "ﬃ",
    "é",
    "e\u{301}",
    "मंगलवार",
    "साढ़े",
    "५",
    "بعد غد",
    "明日",
    "3月",
    "👩‍👩‍👧",
    "🇬🇧",
    "\u{200f}",
    "\u{feff}",
    "\u{0}",
    "\u{7f}",
    "\n",
    "\t",
    " ",
    "  ",
    ",",
    ".",
    ":",
    ";",
    "'",
    "\"",
    "`",
    "#",
    "@",
    "\\",
    "<p>",
    "</p>",
    "<a href=",
    "<!--",
    "&amp;",
    "&#x110000;",
    "<table><tr><td>",
    "<DT>",
    "ADD_DATE=\"",
    "from",
    "last week",
    "pdf",
    "Desk PC",
    "never opened",
    "larger than",
    "MB",
    "mañana",
    "a las",
    "demain à",
    "morgen um",
    "halb",
    "domani",
    "alle",
    "wake me",
    "ſ",
    "K",
    "Å",
    "[12/03/26, 10:00:00]",
    "12.03.26, 10:00 - Ana: ",
    "<Media omitted>",
    "IMG-20260312-WA0001.jpg (file attached)",
    "https://a.b/c?d=e#f",
    "WIFI:S:a;P:b;;",
];

/// What is read, and how.
type Reads<'a> = Vec<(&'static str, Box<dyn Fn() + 'a>)>;

struct Dice(u64);
impl Dice {
    fn roll(&mut self, n: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 % n as u64) as usize
    }
    fn words(&mut self) -> String {
        let mut out = String::new();
        for _ in 0..1 + self.roll(9) {
            match self.roll(12) {
                0 => out.push(char::from_u32(self.roll(0x11_0000) as u32).unwrap_or('x')),
                1 => out.push_str(&self.roll(100_000).to_string()),
                _ => out.push_str(PIECES[self.roll(PIECES.len())]),
            }
            if self.roll(4) > 0 {
                out.push(' ');
            }
        }
        out
    }
}

fn all_of(s: &str) -> Reads<'_> {
    let z = time::Zone::fixed(60);
    let now = 1_773_306_000_000u64;
    let mut v: Reads<'_> = vec![];
    for l in [
        "en_GB", "en_US", "de_DE", "es_ES", "fr_FR", "pt_BR", "it_IT", "hi_IN",
    ] {
        let z = z.clone();
        v.push((
            l,
            Box::new(move || {
                if let Some(w) = time::when(s, now, &z, &time::Habits::of(l)) {
                    assert!(w.at > 0, "a time before all times");
                }
            }),
        ));
    }
    v.push((
        "facts",
        Box::new(|| drop((facts::facts(s, false), facts::facts(s, true)))),
    ));
    v.push((
        "said",
        Box::new(|| drop(facts::said(&[(0, s.to_string()), (900, s.to_string())], false))),
    ));
    v.push((
        "code",
        Box::new(|| drop((facts::code(s), facts::place(s), facts::ingredients(s)))),
    ));
    v.push((
        "date",
        Box::new(|| drop((facts::date(s, false), facts::warranty_ends(s, 24)))),
    ));
    v.push((
        "sum",
        Box::new(|| drop((sums::number(s), sums::sum(s, None), sums::needs_rates(s)))),
    ));
    v.push((
        "search",
        Box::new(move || {
            let ctx = query::Context {
                now,
                offset: 60,
                devices: vec![("desk pc".into(), "a".into())],
                collections: vec![("recipes".into(), "b".into())],
                sunday: false,
            };
            drop((
                query::words_of(s),
                query::understand(s, &yfme_core::thing::Query::default(), &ctx),
            ));
        }),
    ));
    v.push(("ticks", Box::new(|| drop(remind::ticks(s)))));
    v.push((
        "moment",
        Box::new(move || assert!(remind::moment(s, &z) != Some(0))),
    ));
    v.push(("page", Box::new(|| drop(page::read(s, "https://example.com/a")))));
    v.push(("bookmarks", Box::new(|| drop(bring::bookmarks(s)))));
    v.push((
        "whatsapp",
        Box::new(|| {
            drop(bring::whatsapp(
                s,
                std::path::Path::new("/nowhere"),
                &time::Zone::fixed(0),
                false,
            ))
        }),
    ));
    v
}

#[test]
fn nothing_written_stops_it() {
    let mut dice = Dice(
        std::env::var("YFME_DICE")
            .ok()
            .and_then(|x| x.parse().ok())
            .unwrap_or(20_260_312),
    );
    let rounds = std::env::var("YFME_ROUNDS")
        .ok()
        .and_then(|x| x.parse().ok())
        .unwrap_or(4_000);
    let mut bad = std::collections::BTreeMap::new();
    let quiet = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    for _ in 0..rounds {
        let s = dice.words();
        for (name, f) in all_of(&s) {
            if let Err(e) = catch_unwind(AssertUnwindSafe(f)) {
                let why = e
                    .downcast_ref::<String>()
                    .cloned()
                    .or_else(|| e.downcast_ref::<&str>().map(|x| x.to_string()))
                    .unwrap_or_default();
                bad.entry(name).or_insert_with(|| format!("{s:?}: {why}"));
            }
        }
    }
    std::panic::set_hook(quiet);
    assert!(bad.is_empty(), "{bad:#?}");
}
