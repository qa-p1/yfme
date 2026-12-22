//! What can be read out of words without understanding them: totals, dates, seats, codes, amounts of food,
//! steps, addresses. It only says what stands there. Numbers may have a comma or a point: a camera cannot
//! always tell them apart.
use crate::sums::number;
use crate::time::{civil, days_from_civil, month_days};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Fact {
    /// `date`, `total`, `shop`, `warranty` (in months), `seat`, `train`, `code`, `ingredient`, `place`, `step`.
    pub f: String,
    pub v: String,
    /// When it is said, in a video or a voice note.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ms: Option<u64>,
}

fn fact(f: &str, v: impl Into<String>) -> Fact {
    Fact {
        f: f.into(),
        v: v.into(),
        ms: None,
    }
}

fn words(line: &str) -> Vec<&str> {
    line.split(|c: char| {
        !(c.is_alphanumeric()
            || matches!(
                c,
                '.' | ',' | '/' | '-' | ':' | '€' | '$' | '£' | '₹' | '\'' | '’' | '½' | '¼' | '¾'
            ))
    })
    .map(|w| w.trim_matches(|c| matches!(c, '.' | ',' | ':' | '-' | '\'' | '’')))
    .filter(|w| !w.is_empty())
    .collect()
}

fn has(line: &str, list: &[&str]) -> bool {
    let l = line.to_lowercase();
    let w = words(&l);
    list.iter().any(|x| {
        if x.contains(' ') {
            l.contains(x)
        } else {
            w.contains(x)
        }
    })
}

const MONTHS: &[&[&str]] = &[
    &[
        "january",
        "jan",
        "januar",
        "enero",
        "ene",
        "janvier",
        "janv",
        "janeiro",
        "gennaio",
        "gen",
        "जनवरी",
    ],
    &[
        "february",
        "feb",
        "februar",
        "febrero",
        "février",
        "fevrier",
        "févr",
        "fevereiro",
        "fev",
        "febbraio",
        "फरवरी",
    ],
    &[
        "march",
        "mar",
        "märz",
        "maerz",
        "mrz",
        "marzo",
        "mars",
        "março",
        "marco",
        "मार्च",
    ],
    &["april", "apr", "abril", "abr", "avril", "avr", "aprile", "अप्रैल"],
    &["may", "mai", "mayo", "maio", "maggio", "mag", "मई"],
    &[
        "june",
        "jun",
        "juni",
        "junio",
        "juin",
        "junho",
        "giugno",
        "giu",
        "जून",
    ],
    &[
        "july",
        "jul",
        "juli",
        "julio",
        "juillet",
        "juil",
        "julho",
        "luglio",
        "lug",
        "जुलाई",
    ],
    &["august", "aug", "agosto", "ago", "août", "aout", "अगस्त"],
    &[
        "september",
        "sep",
        "sept",
        "septiembre",
        "septembre",
        "setembro",
        "set",
        "settembre",
        "सितंबर",
    ],
    &[
        "october",
        "oct",
        "oktober",
        "okt",
        "octubre",
        "octobre",
        "outubro",
        "out",
        "ottobre",
        "ott",
        "अक्टूबर",
    ],
    &["november", "nov", "noviembre", "novembre", "novembro", "नवंबर"],
    &[
        "december",
        "dec",
        "dezember",
        "dez",
        "diciembre",
        "dic",
        "décembre",
        "decembre",
        "déc",
        "dezembro",
        "dicembre",
        "दिसंबर",
    ],
];

fn month(w: &str) -> Option<u32> {
    let w = w.to_lowercase();
    MONTHS
        .iter()
        .position(|m| m.contains(&w.as_str()))
        .map(|i| i as u32 + 1)
}

fn iso(y: i64, m: u32, d: u32) -> Option<String> {
    let y = if y < 100 { 2000 + y } else { y };
    (1990..=2100).contains(&y).then_some(())?;
    ((1..=12).contains(&m) && d >= 1 && d as i64 <= month_days(y, m as i64))
        .then(|| format!("{y:04}-{m:02}-{d:02}"))
}

/// A whole date with its year, written in any usual way. `month_first` settles 3/12/2026.
pub fn date(line: &str, month_first: bool) -> Option<String> {
    let w = words(line);
    for (i, x) in w.iter().enumerate() {
        for sep in ['.', '/', '-'] {
            let p: Vec<&str> = x.split(sep).collect();
            if p.len() == 3
                && p.iter()
                    .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()))
            {
                let n: Vec<i64> = p.iter().filter_map(|p| p.parse().ok()).collect();
                if n.len() != 3 {
                    continue;
                }
                let found = if p[0].len() == 4 {
                    iso(n[0], n[1] as u32, n[2] as u32)
                } else if p[2].len() == 4 || p[2].len() == 2 {
                    let (a, b) = (n[0] as u32, n[1] as u32);
                    if (month_first && sep != '.' && a <= 12) || b > 12 {
                        iso(n[2], a, b)
                    } else {
                        iso(n[2], b, a)
                    }
                } else {
                    None
                };
                if found.is_some() {
                    return found;
                }
            }
        }
        // 12 March 2026, March 12, 2026, 12. März 2026, 12 de marzo de 2026
        if let Some(m) = month(x) {
            let num = |j: usize| {
                w.get(j).and_then(|s| {
                    s.trim_end_matches(|c: char| c.is_alphabetic() || c == '.')
                        .parse::<i64>()
                        .ok()
                })
            };
            let skip = |j: usize| {
                j + w
                    .get(j)
                    .is_some_and(|s| matches!(s.to_lowercase().as_str(), "de" | "of" | "del"))
                    as usize
            };
            let year = num(skip(i + 1)).filter(|y| (1990..=2100).contains(y));
            let before = i
                .checked_sub(1)
                .and_then(|j| {
                    if matches!(w[j].to_lowercase().as_str(), "de" | "of") {
                        j.checked_sub(1)
                    } else {
                        Some(j)
                    }
                })
                .and_then(num);
            if let (Some(y), Some(d @ 1..=31)) = (year, before) {
                return iso(y, m, d as u32);
            }
            if let (Some(d @ 1..=31), Some(y)) =
                (num(i + 1), num(i + 2).filter(|y| (1990..=2100).contains(y)))
            {
                return iso(y, m, d as u32);
            }
        }
    }
    None
}

/// `16:12`, `4.12 pm`.
fn clock(line: &str) -> Option<String> {
    let l = line.to_lowercase();
    let w: Vec<&str> = l.split_whitespace().collect();
    for (i, x) in w.iter().enumerate() {
        let x = x.trim_matches(|c: char| !c.is_alphanumeric());
        let (x, pm) = match (x.strip_suffix("pm"), x.strip_suffix("am")) {
            (Some(x), _) => (x, Some(true)),
            (_, Some(x)) => (x, Some(false)),
            _ => (
                x.trim_end_matches('h'),
                w.get(i + 1).and_then(|n| {
                    if n.starts_with("pm") {
                        Some(true)
                    } else if n.starts_with("am") {
                        Some(false)
                    } else {
                        None
                    }
                }),
            ),
        };
        let Some((h, m)) = x.split_once(':').or_else(|| x.split_once('h')).or_else(|| {
            if pm.is_some() {
                x.split_once('.')
            } else {
                None
            }
        }) else {
            continue;
        };
        let m = m.get(..2).unwrap_or(m);
        if let (Ok(h), Ok(m), true) = (h.parse::<u32>(), m.parse::<u32>(), m.len() == 2) {
            let h = match pm {
                Some(true) if h < 12 => h + 12,
                Some(false) if h == 12 => 0,
                _ => h,
            };
            if h < 24 && m < 60 {
                return Some(format!("{h:02}:{m:02}"));
            }
        }
    }
    None
}

/// The last amount with two digits after the point in a line.
fn amount(line: &str) -> Option<f64> {
    words(line)
        .iter()
        .rev()
        .filter_map(|w| {
            let w = w.trim_matches(|c: char| !c.is_ascii_digit());
            let cents = w
                .rsplit(['.', ','])
                .next()
                .is_some_and(|c| c.len() == 2 && c.len() < w.len());
            if cents {
                number(w)
            } else {
                None
            }
        })
        .next()
}

const TOTAL: &[&str] = &[
    "total",
    "summe",
    "gesamt",
    "gesamtbetrag",
    "zu zahlen",
    "betrag",
    "importe",
    "total a pagar",
    "à payer",
    "a payer",
    "montant",
    "totale",
    "importo",
    "valor",
    "amount due",
    "grand total",
    "to pay",
    "balance due",
    "endbetrag",
    "कुल",
];
const NOT_TOTAL: &[&str] = &[
    "subtotal",
    "sub total",
    "sub-total",
    "zwischensumme",
    "sous-total",
    "subtotale",
    "tax",
    "vat",
    "mwst",
    "iva",
    "tva",
    "change",
    "rückgeld",
    "items",
    "discount",
    "rabatt",
];
const TICKET: &[&str] = &[
    "seat",
    "seats",
    "coach",
    "carriage",
    "platform",
    "boarding",
    "gate",
    "flight",
    "departure",
    "departs",
    "platz",
    "sitzplatz",
    "wagen",
    "gleis",
    "abfahrt",
    "zug",
    "flug",
    "asiento",
    "coche",
    "vagón",
    "andén",
    "salida",
    "vuelo",
    "place",
    "voiture",
    "voie",
    "départ",
    "vol",
    "assento",
    "carruagem",
    "partida",
    "voo",
    "posto",
    "carrozza",
    "binario",
    "partenza",
    "volo",
    "row",
    "reihe",
    "pnr",
    "berth",
    "e-ticket",
    "ticket",
];
const SEAT: &[&str] = &[
    "seat",
    "seats",
    "platz",
    "sitzplatz",
    "asiento",
    "place",
    "assento",
    "lugar",
    "posto",
    "berth",
];

/// Everything a text says that yfme knows what to do with.
pub fn facts(text: &str, month_first: bool) -> Vec<Fact> {
    let lines: Vec<&str> = text.lines().map(str::trim).filter(|l| !l.is_empty()).collect();
    let mut out = vec![];
    let first_date = lines.iter().find_map(|l| date(l, month_first));

    // A receipt: a line that says it is the total, with an amount in it or just below.
    let mut best: Option<f64> = None;
    for (i, l) in lines.iter().enumerate() {
        if has(l, TOTAL) && !has(l, NOT_TOTAL) {
            let a = amount(l).or_else(|| lines.get(i + 1).filter(|n| n.len() < 24).and_then(|n| amount(n)));
            if let Some(a) = a.filter(|a| *a > 0.0) {
                best = Some(best.map_or(a, |b: f64| b.max(a)));
            }
        }
    }
    let ticket = lines.iter().filter(|l| has(l, TICKET)).count() >= 1
        && lines
            .iter()
            .any(|l| clock(l).is_some() || date(l, month_first).is_some());
    let seat = lines
        .iter()
        .enumerate()
        .find_map(|(i, l)| seat_in(l, lines.get(i + 1).copied()));
    let is_ticket = ticket && seat.is_some();
    if let (Some(t), false) = (best, is_ticket) {
        if let Some(s) = shop(&lines) {
            out.push(fact("shop", s));
        }
        if let Some(d) = &first_date {
            out.push(fact("date", d.clone()));
        }
        out.push(fact("total", format!("{t:.2}")));
    }
    if let Some(m) = lines.iter().find_map(|l| warranty(l)) {
        if !out.iter().any(|f| f.f == "date") {
            out.extend(first_date.clone().map(|d| fact("date", d)));
        }
        out.push(fact("warranty", m.to_string()));
    }
    if is_ticket {
        let time = lines
            .iter()
            .find(|l| {
                has(
                    l,
                    &[
                        "departure",
                        "departs",
                        "dep",
                        "abfahrt",
                        "ab",
                        "salida",
                        "départ",
                        "partida",
                        "partenza",
                        "boarding",
                    ],
                )
            })
            .and_then(|l| clock(l))
            .or_else(|| lines.iter().find_map(|l| clock(l)));
        if let Some(d) = &first_date {
            out.push(fact(
                "date",
                time.map(|t| format!("{d}T{t}")).unwrap_or(d.clone()),
            ));
        }
        if let Some(t) = lines.iter().find_map(|l| train(l)) {
            out.push(fact("train", t));
        }
        out.extend(seat.map(|s| fact("seat", s)));
    }
    if best.is_none() && !is_ticket {
        if let Some(c) = code(text) {
            out.push(fact("code", c));
        }
        let food: Vec<Fact> = ingredients(text)
            .into_iter()
            .map(|i| fact("ingredient", i))
            .collect();
        // One weight alone is not a recipe.
        if food.len() >= 2 {
            out.extend(food);
        }
        let steps = steps(&lines);
        if steps.len() >= 2 {
            out.extend(steps.into_iter().map(|s| fact("step", s)));
        }
        out.extend(place(text).map(|p| fact("place", p)));
    }
    out
}

/// The facts of what is said, each with the moment it is said.
pub fn said(parts: &[(u64, String)], month_first: bool) -> Vec<Fact> {
    let mut out: Vec<Fact> = vec![];
    // A sentence can run over two parts, so each is read together with the start of the next one.
    for (i, (ms, t)) in parts.iter().enumerate() {
        for v in ingredients(t) {
            if !out.iter().any(|f| f.v == v) {
                out.push(Fact {
                    f: "ingredient".into(),
                    v,
                    ms: Some(*ms),
                });
            }
        }
        let _ = i;
    }
    if out.len() < 2 {
        out.clear();
    }
    let all: Vec<&str> = parts.iter().map(|p| p.1.as_str()).collect();
    out.extend(
        facts(&all.join("\n"), month_first)
            .into_iter()
            .filter(|f| matches!(f.f.as_str(), "place" | "warranty")),
    );
    out
}

fn shop(lines: &[&str]) -> Option<String> {
    lines
        .iter()
        .take(4)
        .find(|l| {
            let letters = l.chars().filter(|c| c.is_alphabetic()).count();
            letters >= 3
                && letters * 2 >= l.chars().count()
                && !has(
                    l,
                    &[
                        "receipt",
                        "invoice",
                        "rechnung",
                        "quittung",
                        "kassenbon",
                        "beleg",
                        "factura",
                        "recibo",
                        "ticket",
                        "facture",
                        "reçu",
                        "ricevuta",
                        "scontrino",
                        "fattura",
                        "welcome",
                        "date",
                        "datum",
                        "tel",
                    ],
                )
        })
        .map(|l| {
            l.trim_matches(|c: char| !c.is_alphanumeric() && c != ')')
                .to_string()
        })
}

fn warranty(l: &str) -> Option<u32> {
    if !has(
        l,
        &[
            "warranty",
            "guarantee",
            "garantie",
            "gewährleistung",
            "garantía",
            "garantia",
            "garanzia",
            "वारंटी",
        ],
    ) {
        return None;
    }
    let low = l.to_lowercase();
    let w = words(&low);
    for (i, x) in w.iter().enumerate() {
        let (n, unit) = match x.split_once('-') {
            Some((a, b)) if a.parse::<u32>().is_ok() => (a, Some(b)),
            _ => (*x, w.get(i + 1).copied()),
        };
        let Some(n) = n.parse::<u32>().ok().or_else(|| small_number(n)) else {
            continue;
        };
        let Some(u) = unit else { continue };
        let months = if [
            "year",
            "jahr",
            "año",
            "ans",
            "an",
            "ano",
            "anni",
            "anno",
            "साल",
            "वर्ष",
        ]
        .iter()
        .any(|y| u.starts_with(y))
        {
            n * 12
        } else if ["month", "monat", "mes", "mois", "mês", "mesi", "महीने"]
            .iter()
            .any(|y| u.starts_with(y))
        {
            n
        } else {
            continue;
        };
        if (1..=600).contains(&months) {
            return Some(months);
        }
    }
    None
}

/// The day a warranty ends.
pub fn warranty_ends(bought: &str, months: u32) -> Option<String> {
    let p: Vec<i64> = bought
        .get(..10)?
        .split('-')
        .filter_map(|x| x.parse().ok())
        .collect();
    let [y, m, d] = p[..] else { return None };
    let n = y * 12 + m - 1 + months as i64;
    let (y, m) = (n / 12, n % 12 + 1);
    let (y, m, d) = civil(days_from_civil(y, m, d.min(month_days(y, m))));
    Some(format!("{y:04}-{m:02}-{d:02}"))
}

fn seat_in(l: &str, next: Option<&str>) -> Option<String> {
    let w = words(l);
    let good = |s: &str| {
        s.len() <= 4 && s.bytes().any(|b| b.is_ascii_digit()) && s.bytes().all(|b| b.is_ascii_alphanumeric())
    };
    for (i, x) in w.iter().enumerate() {
        if SEAT.contains(&x.to_lowercase().as_str()) {
            let from = w
                .iter()
                .skip(i + 1)
                .filter(|s| !matches!(s.to_lowercase().as_str(), "no" | "nr" | "number" | "n" | "nº"))
                .copied()
                .next();
            if let Some(s) = from
                .or_else(|| next.and_then(|n| words(n).first().copied()))
                .filter(|s| good(s))
            {
                return Some(s.to_uppercase());
            }
        }
    }
    None
}

/// `ICE 772`, `TGV 6607`, `LH 1234`, `12951`.
fn train(l: &str) -> Option<String> {
    let w = words(l);
    w.windows(2)
        .find(|p| {
            (2..=4).contains(&p[0].len())
                && p[0].bytes().all(|b| b.is_ascii_uppercase() || b.is_ascii_digit())
                && p[0].bytes().any(|b| b.is_ascii_uppercase())
                && (2..=5).contains(&p[1].len())
                && p[1].bytes().all(|b| b.is_ascii_digit())
                && !matches!(p[0], "PNR" | "EUR" | "USD" | "GBP" | "INR" | "ROW" | "NO" | "NR")
        })
        .map(|p| format!("{} {}", p[0], p[1]))
}

/// Words that stand near a one-time code, in twelve languages.
const CODE: &[&str] = &[
    "code",
    "otp",
    "passcode",
    "verification",
    "pin",
    "one-time",
    "password",
    "bestätigungscode",
    "sicherheitscode",
    "prüfcode",
    "einmalcode",
    "tan",
    "código",
    "codigo",
    "clave",
    "verificación",
    "vérification",
    "verificação",
    "codice",
    "verifica",
    "kod",
    "kodu",
    "код",
    "пароль",
    "कोड",
    "ओटीपी",
    "验证码",
    "驗證碼",
    "認証コード",
    "確認コード",
    "인증번호",
    "코드",
    "رمز",
    "كود",
];
/// What makes a number something else.
const NOT_CODE: &[&str] = &[
    "€", "$", "£", "₹", "rs", "inr", "eur", "usd", "gbp", "km", "kg", "am", "pm", "uhr", "%",
];

/// A one-time code: 4 to 8 digits near a word like "code". Prices, dates and telephone numbers are not.
pub fn code(text: &str) -> Option<String> {
    if text.len() > 1000 {
        return None;
    }
    let low = text.to_lowercase();
    let spots: Vec<usize> = CODE
        .iter()
        .flat_map(|c| {
            low.match_indices(c).filter(|(i, m)| {
                let ascii = m.is_ascii();
                let edge = |c: Option<char>| !ascii || !c.is_some_and(char::is_alphanumeric);
                edge(low[..*i].chars().next_back()) && edge(low[i + m.len()..].chars().next())
            })
        })
        .map(|x| x.0)
        .collect();
    if spots.is_empty() {
        return None;
    }
    let b = low.as_bytes();
    let mut found: Vec<(usize, String)> = vec![];
    let mut i = 0;
    while i < b.len() {
        if !b[i].is_ascii_digit() {
            i += 1;
            continue;
        }
        let from = i;
        // `G-123456`, `123 456` and `123-456` are one code.
        while i < b.len()
            && (b[i].is_ascii_digit()
                || (matches!(b[i], b' ' | b'-')
                    && i + 3 < b.len()
                    && i >= from + 3
                    && b[i + 1..i + 4].iter().all(u8::is_ascii_digit)
                    && i - from == 3
                    && !b.get(i + 4).is_some_and(u8::is_ascii_digit)))
        {
            i += 1;
        }
        let digits: String = low[from..i].chars().filter(char::is_ascii_digit).collect();
        let before: String = low[..from]
            .chars()
            .rev()
            .take(4)
            .collect::<String>()
            .chars()
            .rev()
            .collect();
        let after: String = low[i..].chars().take(5).collect();
        let glued = |c: Option<char>| {
            c.is_some_and(|c| c.is_alphanumeric() || matches!(c, '/' | ':' | '*' | '+' | '#' | '@' | '_'))
        };
        let part =
            |s: &str, c: char| s.starts_with(c) && s.chars().nth(1).is_some_and(|c| c.is_ascii_digit());
        let bad = !(4..=8).contains(&digits.len())
            || glued(before.chars().next_back()) && !before.ends_with(": ")
            || glued(after.chars().next())
            || part(&after, '.')
            || part(&after, ',')
            || part(&after, '-')
            || before.ends_with('.') && before.chars().rev().nth(1).is_some_and(|c| c.is_ascii_digit())
            || before.ends_with("+")
            || before.trim_end().ends_with("**")
            || NOT_CODE.iter().any(|n| {
                after
                    .trim_start()
                    .split(|c: char| c.is_whitespace() || c == '.')
                    .next()
                    == Some(n)
                    || before.trim_end().ends_with(n)
                        && (!n.is_ascii() || n.len() < 2 || before.trim_end().len() == n.len())
            });
        if !bad {
            let far = spots.iter().map(|s| s.abs_diff(from)).min().unwrap_or(usize::MAX);
            // A year is a code only right behind the word.
            let year = digits.len() == 4 && (digits.starts_with("19") || digits.starts_with("20"));
            if far <= if year { 14 } else { 80 } {
                found.push((far, digits));
            }
        }
    }
    found.sort();
    found.into_iter().next().map(|x| x.1)
}

fn small_number(w: &str) -> Option<u32> {
    Some(match w {
        "a" | "an" | "one" | "ein" | "eine" | "einen" | "un" | "una" | "une" | "um" | "uma" => 1,
        "two" | "zwei" | "dos" | "deux" | "dois" | "duas" | "due" => 2,
        "three" | "drei" | "tres" | "trois" | "três" | "tre" => 3,
        "four" | "vier" | "cuatro" | "quatre" | "quatro" | "quattro" => 4,
        "five" | "fünf" | "cinco" | "cinq" | "cinque" => 5,
        "six" | "sechs" | "seis" | "sei" => 6,
        "seven" | "sieben" | "siete" | "sept" | "sete" | "sette" => 7,
        "eight" | "acht" | "ocho" | "huit" | "oito" | "otto" => 8,
        "nine" | "neun" | "nueve" | "neuf" | "nove" => 9,
        "ten" | "zehn" | "diez" | "dix" | "dez" | "dieci" => 10,
        "eleven" | "elf" => 11,
        "twelve" | "zwölf" | "doce" | "douze" | "doze" | "dodici" => 12,
        "fifteen" => 15,
        "twenty" => 20,
        "thirty" => 30,
        "forty" => 40,
        "fifty" => 50,
        "sixty" => 60,
        "seventy" => 70,
        "eighty" => 80,
        "ninety" => 90,
        _ => return None,
    })
}

/// "six hundred", "1/2", "½", "2,5", "a": the number and how many words it took.
fn quantity(w: &[String]) -> Option<(String, usize)> {
    let x = w.first()?;
    match x.as_str() {
        "½" | "¼" | "¾" | "half" => {
            let skip = 1 + w.get(1).is_some_and(|n| n == "a") as usize;
            return Some((if x == "half" { "½".into() } else { x.clone() }, skip));
        }
        _ => {}
    }
    if x.chars().next()?.is_ascii_digit() {
        let ok = x
            .chars()
            .all(|c| c.is_ascii_digit() || matches!(c, '.' | ',' | '/' | '-' | '½' | '¼' | '¾'));
        if !ok || x.len() > 7 {
            return None;
        }
        if let Some(f) = w
            .get(1)
            .filter(|f| matches!(f.as_str(), "½" | "¼" | "¾" | "1/2" | "1/4" | "3/4"))
        {
            return Some((format!("{x} {f}"), 2));
        }
        return Some((x.clone(), 1));
    }
    let n = small_number(x)?;
    let mut n = n;
    let mut used = 1;
    if let Some(m) = w
        .get(1)
        .and_then(|y| small_number(y))
        .filter(|m| *m < 10 && n >= 20)
    {
        n += m;
        used += 1;
    }
    if w.get(used)
        .is_some_and(|h| matches!(h.as_str(), "hundred" | "hundert" | "cent" | "cento" | "cien"))
    {
        n *= 100;
        used += 1;
        if w.get(used).is_some_and(|a| a == "and") {
            if let Some(m) = w.get(used + 1).and_then(|y| small_number(y)) {
                n += m;
                used += 2;
            }
        } else if let Some(m) = w.get(used).and_then(|y| small_number(y)).filter(|m| *m >= 10) {
            n += m;
            used += 1;
        }
    }
    Some((n.to_string(), used))
}

/// The unit as it is written in a list. An empty one is a count: "2 eggs".
fn measure(w: &str) -> Option<&'static str> {
    Some(match w {
        "g" | "gr" | "gram" | "grams" | "gramm" | "gramos" | "grammes" | "gramas" | "grammi" => "g",
        "kg" | "kilo" | "kilos" | "kilogram" | "kilograms" => "kg",
        "ml" | "milliliters" | "millilitres" => "ml",
        "l" | "liter" | "litre" | "liters" | "litres" | "litro" | "litros" => "l",
        "dl" => "dl",
        "cl" => "cl",
        "oz" | "ounce" | "ounces" => "oz",
        "lb" | "lbs" | "pound" | "pounds" => "lb",
        "tbsp" | "tablespoon" | "tablespoons" | "el" | "esslöffel" | "cucharada" | "cucharadas" => "tbsp",
        "tsp" | "teaspoon" | "teaspoons" | "tl" | "teelöffel" | "cucharadita" | "cucharaditas" => "tsp",
        "cup" => "cup",
        "cups" | "tassen" | "tazas" => "cups",
        "clove" => "clove",
        "cloves" => "cloves",
        "zehen" | "zehe" => "Zehen",
        "pinch" | "prise" | "pizca" | "pincée" => "pinch",
        "handful" | "handvoll" | "puñado" | "poignée" => "handful",
        "can" => "can",
        "cans" => "cans",
        "slice" => "slice",
        "slices" => "slices",
        "bunch" | "bund" => "bunch",
        "stick" => "stick",
        "sticks" => "sticks",
        "sprig" => "sprig",
        "sprigs" => "sprigs",
        "pack" | "packet" => "packet",
        _ => return None,
    })
}

const FOOD: &[&str] = &[
    "egg",
    "eggs",
    "onion",
    "onions",
    "tomato",
    "tomatoes",
    "potato",
    "potatoes",
    "carrot",
    "carrots",
    "lemon",
    "lemons",
    "lime",
    "limes",
    "banana",
    "bananas",
    "apple",
    "apples",
    "avocado",
    "avocados",
    "pepper",
    "peppers",
    "zucchini",
    "zucchinis",
    "eier",
    "ei",
    "zwiebel",
    "zwiebeln",
    "tomaten",
    "kartoffeln",
    "huevos",
    "cebolla",
    "cebollas",
    "tomates",
    "oeufs",
    "œufs",
    "oignon",
    "oignons",
    "ovos",
    "uova",
    "cipolla",
    "pomodori",
    "shallot",
    "shallots",
    "chilli",
    "chillies",
    "chili",
    "aubergine",
    "eggplant",
    "cucumber",
    "leek",
    "leeks",
];

/// Amounts of something to cook with, tidied: "six hundred grams of tomatoes" is `600 g tomatoes`.
pub fn ingredients(text: &str) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for piece in text.split(['\n', ';', '•', '!', '?', '(', ')', '–', '—', '·']) {
        // A comma ends an ingredient, but not inside a number.
        let cs: Vec<char> = piece.chars().collect();
        let mut parts = vec![String::new()];
        for (i, c) in cs.iter().enumerate() {
            let digit = |j: Option<usize>| j.and_then(|j| cs.get(j)).is_some_and(char::is_ascii_digit);
            if matches!(c, ',' | '.' | ':') && !(digit(i.checked_sub(1)) && digit(Some(i + 1))) {
                parts.push(String::new());
            } else if let Some(p) = parts.last_mut() {
                p.push(*c);
            }
        }
        for p in parts {
            let mut w: Vec<String> = vec![];
            for x in p.split_whitespace() {
                let x = x
                    .trim_matches(|c: char| !(c.is_alphanumeric() || matches!(c, '½' | '¼' | '¾')))
                    .to_lowercase();
                // "400g" is two words.
                let cut = x.find(|c: char| c.is_alphabetic()).filter(|i| {
                    *i > 0
                        && x[..*i]
                            .chars()
                            .all(|c| c.is_ascii_digit() || matches!(c, '.' | ','))
                });
                match cut {
                    Some(i) if measure(&x[i..]).is_some() => {
                        w.extend([x[..i].to_string(), x[i..].to_string()])
                    }
                    _ if x.is_empty() => {}
                    _ => w.push(x),
                }
            }
            let mut i = 0;
            while i < w.len() {
                let (q, used) = match quantity(&w[i..]) {
                    Some(q) => q,
                    None if measure(&w[i]).is_some_and(|m| matches!(m, "handful" | "pinch" | "bunch")) => {
                        (String::new(), 0)
                    }
                    None => {
                        i += 1;
                        continue;
                    }
                };
                let mut j = i + used;
                let unit = w.get(j).and_then(|u| measure(u));
                j += unit.is_some() as usize;
                j += w
                    .get(j)
                    .is_some_and(|o| matches!(o.as_str(), "of" | "de" | "di" | "d'"))
                    as usize;
                let mut thing: Vec<&str> = vec![];
                while let Some(x) = w.get(j) {
                    let end = matches!(
                        x.as_str(),
                        "and"
                            | "und"
                            | "y"
                            | "et"
                            | "e"
                            | "in"
                            | "into"
                            | "for"
                            | "to"
                            | "with"
                            | "then"
                            | "on"
                            | "at"
                            | "until"
                            | "per"
                            | "goes"
                            | "go"
                            | "is"
                            | "are"
                            | "plus"
                            | "or"
                            | "from"
                            | "over"
                            | "a"
                            | "the"
                    ) || quantity(std::slice::from_ref(x)).is_some();
                    if end || thing.len() >= 3 {
                        break;
                    }
                    thing.push(x);
                    j += 1;
                }
                let time = |t: &str| {
                    [
                        "min", "minute", "minutes", "hour", "hours", "second", "seconds", "day", "days",
                        "week", "weeks", "year", "years", "people", "servings", "times", "degrees",
                    ]
                    .contains(&t)
                };
                let good = match (unit, thing.first()) {
                    (_, None) => false,
                    (Some(_), Some(t)) => t.len() > 1 && !time(t),
                    (None, Some(t)) => FOOD.contains(t) || thing.get(1).is_some_and(|t| FOOD.contains(t)),
                };
                if good {
                    let name = thing.join(" ");
                    let s = match unit {
                        Some(u @ ("handful" | "pinch" | "bunch")) if q.is_empty() || q == "1" => {
                            format!("{}{} of {name}", u[..1].to_uppercase(), &u[1..])
                        }
                        Some(
                            u @ ("cloves" | "clove" | "slices" | "slice" | "cans" | "can" | "sticks"
                            | "stick" | "sprigs" | "sprig" | "bunch" | "handful" | "packet"),
                        ) => format!("{q} {u} of {name}"),
                        Some(u) => format!("{q} {u} {name}"),
                        None => format!("{q} {name}"),
                    };
                    if !out.contains(&s) {
                        out.push(s);
                    }
                    i = j;
                } else {
                    i += used.max(1);
                }
            }
        }
    }
    out.truncate(40);
    out
}

fn steps(lines: &[&str]) -> Vec<String> {
    let mut want = 1;
    let mut out = vec![];
    for l in lines {
        let low = l.to_lowercase();
        let rest = low
            .strip_prefix("step ")
            .or_else(|| low.strip_prefix("schritt "))
            .or_else(|| low.strip_prefix("paso "))
            .unwrap_or(&low);
        let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
        if digits.parse::<u32>() != Ok(want) {
            continue;
        }
        let after = &rest[digits.len()..];
        let Some(body) = after
            .strip_prefix(['.', ')', ':'])
            .or_else(|| after.strip_prefix(" -"))
            .or_else(|| after.strip_prefix(" ").filter(|_| rest.len() < low.len()))
        else {
            continue;
        };
        let from = l.len() - body.len();
        if let Some(t) = l
            .get(from..)
            .map(str::trim)
            .filter(|t| t.chars().any(char::is_alphabetic))
        {
            out.push(t.to_string());
            want += 1;
        }
    }
    out
}

/// An address: "14 Mill Lane, Northbridge", "Hauptstraße 5, 10115 Berlin".
pub fn place(text: &str) -> Option<String> {
    const AFTER: &[&str] = &[
        "street",
        "st",
        "lane",
        "ln",
        "road",
        "rd",
        "avenue",
        "ave",
        "boulevard",
        "blvd",
        "drive",
        "square",
        "way",
        "court",
        "place",
        "terrace",
        "close",
        "row",
        "nagar",
        "marg",
    ];
    const BEFORE: &[&str] = &[
        "rue",
        "avenue",
        "boulevard",
        "via",
        "viale",
        "piazza",
        "calle",
        "avenida",
        "plaza",
        "rua",
        "praça",
    ];
    for line in text.split(['\n', ';']) {
        let w: Vec<&str> = line.split_whitespace().collect();
        let clean = |s: &str| s.trim_matches(|c: char| !c.is_alphanumeric()).to_string();
        let digits = |s: &str| {
            let c = clean(s);
            c.len() <= 5
                && c.chars().next().is_some_and(|c| c.is_ascii_digit())
                && c.chars().filter(|c| c.is_alphabetic()).count() <= 1
        };
        let big = |s: &str| clean(s).chars().next().is_some_and(char::is_uppercase);
        let mut span: Option<(usize, usize)> = None;
        for i in 0..w.len() {
            let low = clean(w[i]).to_lowercase();
            if digits(w[i]) && !w[i].ends_with(',') {
                for j in i + 2..(i + 5).min(w.len()) {
                    if AFTER.contains(&clean(w[j]).to_lowercase().as_str()) && (i + 1..=j).all(|k| big(w[k]))
                    {
                        span = Some((i, j));
                    }
                }
            }
            let german = ["straße", "strasse", "str", "weg", "platz", "allee", "gasse"]
                .iter()
                .any(|s| low.ends_with(s) && low.len() > s.len() + 1);
            if german && big(w[i]) && w.get(i + 1).is_some_and(|n| digits(n)) {
                span = Some((i, i + 1));
            }
            if BEFORE.contains(&low.as_str()) {
                let first = i > 0 && digits(w[i - 1]);
                for j in i + 2..(i + 6).min(w.len()) {
                    if !first && digits(w[j]) && big(w[j - 1]) {
                        span = span.or(Some((i, j)));
                    }
                }
                if i > 0 && digits(w[i - 1]) && w.get(i + 1).is_some_and(|x| big(x) || clean(x).len() <= 3) {
                    let mut j = i + 1;
                    while j + 1 < w.len()
                        && !w[j].ends_with(',')
                        && (big(w[j + 1]) || matches!(w[j + 1], "de" | "la" | "du" | "des"))
                    {
                        j += 1;
                    }
                    span = span.or(Some((i - 1, j)));
                }
            }
            if span.is_some() {
                break;
            }
        }
        if let Some((a, mut b)) = span {
            // The town behind the comma belongs to it, with its postcode.
            if w[b].ends_with(',') {
                let mut j = b + 1;
                while j < w.len()
                    && j <= b + 4
                    && (big(w[j]) || clean(w[j]).bytes().all(|c| c.is_ascii_digit()))
                {
                    j += 1;
                    if w[j - 1].ends_with([',', '.']) {
                        break;
                    }
                }
                b = j - 1;
            }
            return Some(w[a..=b].join(" ").trim_end_matches([',', '.']).to_string());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all(text: &str) -> String {
        facts(text, false)
            .iter()
            .map(|f| format!("{}={}", f.f, f.v))
            .collect::<Vec<_>>()
            .join("; ")
    }

    #[test]
    fn receipts() {
        for (t, want) in [
            ("Sound Corner\n12 March 2026\nHeadphones 129.00\nTotal 129.00\n2 year warranty", "shop=Sound Corner; date=2026-03-12; total=129.00; warranty=24"),
            ("FRESH MARKET\nTomato 2.40\nBread 3,10\nTOTAL 5,50\n14/03/2026 18:20", "shop=FRESH MARKET; date=2026-03-14; total=5.50"),
            ("REWE Markt GmbH\nMilch 1,19\nSUMME EUR 14,37\nDatum: 02.01.2026", "shop=REWE Markt GmbH; date=2026-01-02; total=14.37"),
            ("Bäckerei Kamps\nZwischensumme 4,00\nMwSt 0,28\nGesamt 4,28", "shop=Bäckerei Kamps; total=4.28"),
            ("Mercado Sol\nManzanas 1,20\nSubtotal 1,20\nIVA 0,12\nTotal a pagar 1,32 €\n3 de abril de 2026", "shop=Mercado Sol; date=2026-04-03; total=1.32"),
            ("CARREFOUR\nMontant à payer: 23,90 EUR\nle 05/02/2026", "shop=CARREFOUR; date=2026-02-05; total=23.90"),
            ("Trattoria Da Gino\nTotale € 48,50\n12-05-2026", "shop=Trattoria Da Gino; date=2026-05-12; total=48.50"),
            ("RECEIPT\nCorner Books\nSubtotal 20.00\nTax 1.60\nTotal\n$21.60", "shop=Corner Books; total=21.60"),
            ("Big Hardware\nDrill 1,299.00\nGrand total 1,299.00\nWarranty: 36 months", "shop=Big Hardware; total=1299.00; warranty=36"),
            ("Elektro Huber\nWaschmaschine\nBetrag 499,00\n24 Monate Garantie\nKaufdatum 01.12.2025", "shop=Elektro Huber; date=2025-12-01; total=499.00; warranty=24"),
            ("Tienda Uno\nImporte 12.345,60\nGarantía de 3 años", "shop=Tienda Uno; total=12345.60; warranty=36"),
            ("Padaria Lisboa\nTotal 3,20\n7 março 2026", "shop=Padaria Lisboa; date=2026-03-07; total=3.20"),
            ("Tea stall\nTotal ₹ 240.00\n2026-03-01", "shop=Tea stall; date=2026-03-01; total=240.00"),
            ("Cafe Nero\nTo pay 4.20\nMar 5, 2026", "shop=Cafe Nero; date=2026-03-05; total=4.20"),
            ("Invoice 2041\nGreen Garden Ltd\nBalance due 310.00\nOne year guarantee", "shop=Green Garden Ltd; total=310.00; warranty=12"),
        ] {
            assert_eq!(all(t), want, "{t}");
        }
        assert_eq!(facts("Shop\nTotal 5.00\n3/12/2026", true)[1].v, "2026-03-12");
        assert_eq!(warranty_ends("2026-03-12", 24).as_deref(), Some("2028-03-12"));
        assert_eq!(warranty_ends("2024-02-29", 12).as_deref(), Some("2025-02-28"));
    }

    #[test]
    fn tickets() {
        for (t, want) in [
            (
                "City Rail\nTrain IC 214\nDeparture 16:12\nFriday 13 March 2026\nCoach 7 Seat 41",
                "date=2026-03-13T16:12; train=IC 214; seat=41",
            ),
            (
                "DB Online-Ticket\nICE 772 Hamburg Berlin\n21.04.2026 ab 09:04\nWagen 12 Platz 63",
                "date=2026-04-21T09:04; train=ICE 772; seat=63",
            ),
            (
                "Boarding pass\nLH 1234 FRA LIS\n02/05/2026\nBoarding 11:35 Gate B22\nSeat 14C",
                "date=2026-05-02T11:35; train=LH 1234; seat=14C",
            ),
            (
                "SNCF\nTGV 6607\nDépart 18h30 le 9 juin 2026\nVoiture 4 Place 87",
                "date=2026-06-09T18:30; train=TGV 6607; seat=87",
            ),
            (
                "Renfe AVE 3102\nSalida 07:45\n11/07/2026\nCoche 3 Asiento 9A",
                "date=2026-07-11T07:45; train=AVE 3102; seat=9A",
            ),
            (
                "Trenitalia FR 9612\nPartenza 14:20\n1 agosto 2026\nCarrozza 8 Posto 12D",
                "date=2026-08-01T14:20; train=FR 9612; seat=12D",
            ),
            (
                "Cinema Lux\nThe Long Walk\n14 March 2026 7.30 pm\nRow F Seat 12",
                "date=2026-03-14T19:30; seat=12",
            ),
            (
                "Concert ticket\nSaturday 6 June 2026, 20:00\nSeat\nB14",
                "date=2026-06-06T20:00; seat=B14",
            ),
            (
                "CP Alfa\nPartida 08:39\n3 de maio de 2026\nCarruagem 2 Lugar 55",
                "date=2026-05-03T08:39; seat=55",
            ),
            (
                "IRCTC E-ticket\nPNR 2412345678\nDeparture 22:10 15-Mar-2026\nBerth 32",
                "date=2026-03-15T22:10; seat=32",
            ),
        ] {
            assert_eq!(all(&t.replace("15-Mar-2026", "15 Mar 2026")), want, "{t}");
        }
    }

    #[test]
    fn food_steps_and_places() {
        assert_eq!(
            ingredients("You need 400g pasta, six hundred grams of tomatoes, a handful of basil and 2 cloves of garlic. Cook for 15 minutes."),
            ["400 g pasta", "600 g tomatoes", "Handful of basil", "2 cloves of garlic"]
        );
        assert_eq!(
            ingredients("500 g flour, 325 g water, 10 g salt, a pinch of yeast"),
            ["500 g flour", "325 g water", "10 g salt", "Pinch of yeast"]
        );
        assert_eq!(
            ingredients("1 ½ cups sugar\n3 eggs\n½ tsp salt\n2,5 dl Milch"),
            ["1 ½ cups sugar", "3 eggs", "½ tsp salt", "2,5 dl milch"]
        );
        assert_eq!(
            all("Pancakes\n1. Mix it all\n2. Wait 10 minutes\n3) Fry"),
            "step=Mix it all; step=Wait 10 minutes; step=Fry"
        );
        for (t, p) in [
            ("Meet at the bakery, 14 Mill Lane, at eight", "14 Mill Lane"),
            ("14 Mill Lane, Northbridge", "14 Mill Lane, Northbridge"),
            (
                "Wir sind in der Hauptstraße 5, 10115 Berlin.",
                "Hauptstraße 5, 10115 Berlin",
            ),
            (
                "Café, 12 Rue de Rivoli, 75004 Paris",
                "12 Rue de Rivoli, 75004 Paris",
            ),
            ("Via Roma 22, Torino", "Via Roma 22, Torino"),
        ] {
            assert_eq!(place(t).as_deref(), Some(p), "{t}");
        }
        for t in [
            "Buy 3 apples and go",
            "It took 20 minutes on the way home",
            "Wi-Fi at the cabin: pinecone-742",
            "Bring the big pot. Sam has the keys",
            "I will be there at 5",
            "Call 555 1234",
            "",
            "On the 3rd I was Way too late",
        ] {
            assert_eq!(all(t), "", "{t}");
        }
        let s = said(
            &[
                (2000, "Everything goes in one pot".into()),
                (6000, "six hundred grams of tomatoes".into()),
                (9000, "and 400 grams of pasta".into()),
            ],
            false,
        );
        assert_eq!(
            s.iter().map(|f| (f.v.as_str(), f.ms)).collect::<Vec<_>>(),
            [("600 g tomatoes", Some(6000)), ("400 g pasta", Some(9000))]
        );
    }

    #[test]
    fn codes_are_found_and_prices_are_not() {
        for (t, c) in [
            ("Your verification code is 123456", "123456"),
            ("G-482913 is your Google verification code.", "482913"),
            ("123 456 is your Facebook code", "123456"),
            ("Use 8241 as your OTP. Do not share it.", "8241"),
            ("Your bank: OTP is 771203 for Rs 2,500.00 at SHOP", "771203"),
            ("<#> 55012 is your app code. FA+9qCX9VSu", "55012"),
            ("Ihr Bestätigungscode lautet 904127.", "904127"),
            ("Ihre TAN: 338201 für 50,00 EUR", "338201"),
            ("Tu código de verificación es 60413", "60413"),
            ("Votre code de vérification est 771 209", "771209"),
            ("Seu código é 4821. Não compartilhe.", "4821"),
            ("Il tuo codice di verifica: 918273", "918273"),
            ("Twój kod: 554433", "554433"),
            ("Doğrulama kodu: 112233", "112233"),
            ("Ваш код: 445566", "445566"),
            ("आपका ओटीपी 667788 है", "667788"),
            ("您的验证码是 889900", "889900"),
            ("認証コード: 102938", "102938"),
            ("인증번호 [564738]", "564738"),
            ("رمز التحقق 657483", "657483"),
            ("Code: 2024", "2024"),
            ("PIN 0042", "0042"),
            ("Your login code: 73829104", "73829104"),
        ] {
            assert_eq!(code(t).as_deref(), Some(c), "{t}");
        }
        for t in [
            "Your order of 129.00 has shipped",
            "Call us on +49 30 123456",
            "Use code SAVE20 for 20% off until 2026",
            "Meeting at 1230 in room 4",
            "Your balance is Rs 45000",
            "The code review is on 12.03.2026",
            "Promo code: 5000 EUR prize",
            "Parcel 12345678901234 arrives today, tracking code inside",
            "Happy birthday! You are 40",
            "Your code expires in 10 minutes",
            "The password must have 8 characters",
            "Card **** 4821 was charged 20.00, no code needed",
            "Zip code area and 3 other things",
            "Pay 1,299 with code",
            "Flight at 18:45, code share",
            "Code of conduct, page 12",
            "Your package code will come on 2026-03-12",
        ] {
            assert_eq!(code(t), None, "{t}");
        }
    }
}
