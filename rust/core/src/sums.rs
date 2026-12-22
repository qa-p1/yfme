//! A line that is only a sum gets its answer: "18% of 129", "(3 + 4) * 2", "5 km in miles", "20 USD in EUR".
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// The European Central Bank's rates of one day: how much of each currency one euro is.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Rates {
    /// Like `2026-03-12`.
    pub date: String,
    pub per_euro: BTreeMap<String, f64>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Answer {
    /// As it is shown: `23.22`, `3.107 mi`, `18.40 EUR`.
    pub text: String,
    pub value: f64,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub unit: String,
    /// The day of the rates, when currencies were changed.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub date: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
enum T {
    Num(f64),
    Op(char),
    Unit(&'static U),
    /// A currency, by its code.
    Money(String),
    Of,
    In,
}

#[derive(Debug, PartialEq)]
struct U {
    names: &'static [&'static str],
    show: &'static str,
    kind: u8,
    by: f64,
}

const fn u(names: &'static [&'static str], show: &'static str, kind: u8, by: f64) -> U {
    U {
        names,
        show,
        kind,
        by,
    }
}

/// Everything in the first unit of its kind.
static UNITS: &[U] = &[
    u(
        &["mm", "millimetre", "millimetres", "millimeter", "millimeters"],
        "mm",
        0,
        0.001,
    ),
    u(
        &["cm", "centimetre", "centimetres", "centimeter", "centimeters"],
        "cm",
        0,
        0.01,
    ),
    u(&["m", "metre", "metres", "meter", "meters"], "m", 0, 1.0),
    u(
        &["km", "kilometre", "kilometres", "kilometer", "kilometers"],
        "km",
        0,
        1000.0,
    ),
    u(&["in", "inch", "inches"], "in", 0, 0.0254),
    u(&["ft", "foot", "feet"], "ft", 0, 0.3048),
    u(&["yd", "yard", "yards"], "yd", 0, 0.9144),
    u(&["mi", "mile", "miles"], "mi", 0, 1609.344),
    u(&["mg"], "mg", 1, 0.001),
    u(&["g", "gram", "grams", "gramm"], "g", 1, 1.0),
    u(&["kg", "kilo", "kilos", "kilogram", "kilograms"], "kg", 1, 1000.0),
    u(&["t", "tonne", "tonnes"], "t", 1, 1_000_000.0),
    u(&["oz", "ounce", "ounces"], "oz", 1, 28.349523125),
    u(&["lb", "lbs", "pound", "pounds"], "lb", 1, 453.59237),
    u(
        &["ml", "millilitre", "millilitres", "milliliter", "milliliters"],
        "ml",
        2,
        0.001,
    ),
    u(&["cl"], "cl", 2, 0.01),
    u(&["dl"], "dl", 2, 0.1),
    u(&["l", "litre", "litres", "liter", "liters"], "l", 2, 1.0),
    u(&["tsp", "teaspoon", "teaspoons"], "tsp", 2, 0.00492892159375),
    u(
        &["tbsp", "tablespoon", "tablespoons"],
        "tbsp",
        2,
        0.01478676478125,
    ),
    u(&["cup", "cups"], "cups", 2, 0.2365882365),
    u(&["pint", "pints"], "pints", 2, 0.473176473),
    u(&["gal", "gallon", "gallons"], "gal", 2, 3.785411784),
    u(&["c", "°c", "celsius"], "°C", 3, 1.0),
    u(&["f", "°f", "fahrenheit"], "°F", 3, 2.0),
    u(&["k", "kelvin"], "K", 3, 3.0),
    u(&["b", "byte", "bytes"], "B", 4, 1.0),
    u(&["kb"], "KB", 4, 1e3),
    u(&["mb"], "MB", 4, 1e6),
    u(&["gb"], "GB", 4, 1e9),
    u(&["tb"], "TB", 4, 1e12),
    u(&["s", "sec", "second", "seconds"], "s", 5, 1.0),
    u(&["min", "minute", "minutes"], "min", 5, 60.0),
    u(&["h", "hour", "hours"], "h", 5, 3600.0),
    u(&["day", "days"], "days", 5, 86400.0),
    u(&["week", "weeks"], "weeks", 5, 604800.0),
    u(&["km/h", "kmh", "kph"], "km/h", 6, 1.0),
    u(&["mph"], "mph", 6, 1.609344),
    u(&["m/s"], "m/s", 6, 3.6),
    u(&["m2", "m²", "sqm"], "m²", 7, 1.0),
    u(&["ft2", "ft²", "sqft"], "ft²", 7, 0.09290304),
    u(&["ha", "hectare", "hectares"], "ha", 7, 10_000.0),
    u(&["acre", "acres"], "acres", 7, 4046.8564224),
];

const MONEY: &[&str] = &[
    "eur", "usd", "gbp", "jpy", "inr", "chf", "cad", "aud", "nzd", "cny", "sek", "nok", "dkk", "pln", "czk",
    "huf", "ron", "bgn", "try", "brl", "mxn", "zar", "sgd", "hkd", "krw", "idr", "myr", "php", "thb", "ils",
    "isk",
];

fn money(w: &str) -> Option<String> {
    let c = match w {
        "€" | "euro" | "euros" => "eur",
        "$" | "dollar" | "dollars" | "us$" => "usd",
        "£" | "quid" => "gbp",
        "¥" | "yen" => "jpy",
        "₹" | "rs" | "rupee" | "rupees" => "inr",
        w if MONEY.contains(&w) => w,
        _ => return None,
    };
    Some(c.to_uppercase())
}

/// A number as people write it: `1,234.50`, `1.234,50`, `2,40`, `1 000`.
pub fn number(s: &str) -> Option<f64> {
    let s: String = s
        .chars()
        .filter(|c| !matches!(c, ' ' | '\u{a0}' | '\u{202f}' | '\''))
        .collect();
    if s.is_empty() || !s.starts_with(|c: char| c.is_ascii_digit() || c == '.' || c == ',') {
        return None;
    }
    let (dots, commas) = (s.matches('.').count(), s.matches(',').count());
    let groups = |c: char| {
        let mut p = s.split(c);
        p.next()
            .is_some_and(|f| !f.is_empty() && f.len() <= 3 && f != "0")
            && p.all(|g| g.len() == 3)
    };
    let plain = match (dots, commas) {
        (0, 0) | (1, 0) => s.clone(),
        (0, 1) => s.replace(',', if groups(',') && s.len() > 4 { "" } else { "." }),
        (0, _) if groups(',') => s.replace(',', ""),
        (_, 0) if groups('.') => s.replace('.', ""),
        (d, c) if d > 0 && c > 0 => {
            if s.rfind('.') > s.rfind(',') {
                if d > 1 {
                    return None;
                }
                s.replace(',', "")
            } else {
                if c > 1 {
                    return None;
                }
                s.replace('.', "").replace(',', ".")
            }
        }
        _ => return None,
    };
    plain.parse().ok()
}

fn split(text: &str) -> Option<Vec<T>> {
    let cs: Vec<char> = text.chars().collect();
    let mut out: Vec<T> = vec![];
    let mut i = 0;
    while i < cs.len() {
        let c = cs[i];
        if c.is_whitespace() {
            i += 1;
        } else if c.is_ascii_digit()
            || ((c == '.' || c == ',') && cs.get(i + 1).is_some_and(char::is_ascii_digit))
        {
            let from = i;
            while i < cs.len()
                && (cs[i].is_ascii_digit()
                    || (matches!(cs[i], '.' | ',') && cs.get(i + 1).is_some_and(char::is_ascii_digit)))
            {
                i += 1;
            }
            out.push(T::Num(number(&cs[from..i].iter().collect::<String>())?));
        } else if let Some(op) = match c {
            '+' | '(' | ')' | '%' | '^' | '=' => Some(c),
            '-' | '−' | '–' => Some('-'),
            '*' | '×' | '·' => Some('*'),
            '/' | '÷' | ':' => Some('/'),
            _ => None,
        } {
            out.push(T::Op(op));
            i += 1;
        } else {
            let from = i;
            let symbol = matches!(c, '€' | '$' | '£' | '¥' | '₹');
            i += 1;
            while !symbol && i < cs.len() && (cs[i].is_alphanumeric() || matches!(cs[i], '²' | '°' | '/')) {
                if cs[i] == '/'
                    && !matches!(
                        cs[from..i].iter().collect::<String>().to_lowercase().as_str(),
                        "km" | "m"
                    )
                {
                    break;
                }
                i += 1;
            }
            let w: String = cs[from..i].iter().collect::<String>().to_lowercase();
            let after = matches!(out.last(), Some(T::Num(_)));
            out.push(match w.as_str() {
                "x" if after => T::Op('*'),
                "times" => T::Op('*'),
                "plus" => T::Op('+'),
                "minus" => T::Op('-'),
                "of" | "von" | "de" | "di" => T::Of,
                "in" if !after => T::In,
                "in" if cs[i..].iter().any(|c| c.is_alphanumeric()) => T::In,
                "to" | "as" | "nach" | "en" => T::In,
                w => match UNITS.iter().find(|u| u.names.contains(&w)) {
                    Some(u) => T::Unit(u),
                    None => T::Money(money(w)?),
                },
            });
        }
    }
    Some(out)
}

/// A value and what it is of.
#[derive(Clone, Debug, PartialEq)]
struct V {
    n: f64,
    unit: Option<&'static U>,
    money: Option<String>,
    percent: bool,
}

struct P<'a> {
    t: &'a [T],
    i: usize,
    rates: Option<&'a Rates>,
    used: bool,
    /// Something was worked out: a number alone is not a sum.
    worked: bool,
    deep: usize,
}

impl P<'_> {
    fn op(&mut self, c: char) -> bool {
        let yes = self.t.get(self.i) == Some(&T::Op(c));
        self.i += yes as usize;
        yes
    }

    /// Brings the second to the unit of the first.
    fn join(&mut self, a: &V, b: V) -> Option<f64> {
        match (&a.unit, &b.unit, &a.money, &b.money) {
            (Some(x), Some(y), _, _) => change(b.n, y, x),
            (_, _, Some(x), Some(y)) if x != y => self.exchange(b.n, y, x),
            (Some(_), None, _, Some(_)) | (None, Some(_), Some(_), _) => None,
            (None, None, None, None) | (_, _, Some(_), Some(_)) => Some(b.n),
            // "5 km + 3" and "$5 + 3": the bare number is taken as the same.
            _ => Some(b.n),
        }
    }

    fn exchange(&mut self, n: f64, from: &str, to: &str) -> Option<f64> {
        let r = self.rates?;
        let per = |c: &str| {
            if c == "EUR" {
                Some(1.0)
            } else {
                r.per_euro.get(c).copied().filter(|x| *x > 0.0)
            }
        };
        self.used = true;
        Some(n / per(from)? * per(to)?)
    }

    fn sum(&mut self) -> Option<V> {
        self.deep += 1;
        if self.deep > 50 {
            return None;
        }
        let mut a = self.product()?;
        loop {
            let minus = if self.op('+') {
                false
            } else if self.op('-') {
                true
            } else {
                self.deep -= 1;
                return Some(a);
            };
            let b = self.product()?;
            // "129 + 19%": a part of what stands before.
            let n = if b.percent && !a.percent {
                a.n * b.n
            } else {
                self.join(&a, b.clone())?
            };
            if a.unit.is_none() && a.money.is_none() && !b.percent {
                (a.unit, a.money) = (b.unit, b.money);
            }
            a.n += if minus { -n } else { n };
            self.worked = true;
        }
    }

    fn product(&mut self) -> Option<V> {
        let mut a = self.power()?;
        loop {
            if self.t.get(self.i) == Some(&T::Of) {
                self.i += 1;
                if !a.percent {
                    return None;
                }
                let b = self.power()?;
                a = V { n: a.n * b.n, ..b };
                self.worked = true;
            } else if self.op('*') {
                let b = self.power()?;
                if (a.unit.is_some() || a.money.is_some()) && (b.unit.is_some() || b.money.is_some()) {
                    return None;
                }
                let percent = a.percent && b.percent;
                let n = a.n * b.n;
                a = if a.unit.is_some() || a.money.is_some() {
                    V { n, ..a }
                } else {
                    V { n, ..b }
                };
                a.percent = percent;
                self.worked = true;
            } else if self.op('/') {
                let b = self.power()?;
                let n = if b.unit.is_some() || b.money.is_some() {
                    self.join(&a, b.clone())?
                } else {
                    b.n
                };
                if n == 0.0 {
                    return None;
                }
                let same = (b.unit.is_some() && a.unit.is_some()) || (b.money.is_some() && a.money.is_some());
                if !same && (b.unit.is_some() || b.money.is_some()) {
                    return None;
                }
                a = if same {
                    V {
                        n: a.n / n,
                        unit: None,
                        money: None,
                        percent: false,
                    }
                } else {
                    V {
                        n: a.n / n,
                        percent: false,
                        ..a
                    }
                };
                self.worked = true;
            } else {
                return Some(a);
            }
        }
    }

    fn power(&mut self) -> Option<V> {
        let a = self.one()?;
        if self.op('^') {
            let b = self.power()?;
            self.worked = true;
            return Some(V {
                n: a.n.powf(b.n),
                ..a
            });
        }
        Some(a)
    }

    fn one(&mut self) -> Option<V> {
        let mut v = V {
            n: 0.0,
            unit: None,
            money: None,
            percent: false,
        };
        match self.t.get(self.i)? {
            T::Op('-') => {
                self.i += 1;
                let x = self.one()?;
                return Some(V { n: -x.n, ..x });
            }
            T::Op('+') => {
                self.i += 1;
                return self.one();
            }
            T::Op('(') => {
                self.i += 1;
                v = self.sum()?;
                if !self.op(')') {
                    return None;
                }
            }
            T::Money(c) => {
                v.money = Some(c.clone());
                self.i += 1;
                let T::Num(n) = self.t.get(self.i)? else {
                    return None;
                };
                v.n = *n;
                self.i += 1;
            }
            T::Num(n) => {
                v.n = *n;
                self.i += 1;
            }
            _ => return None,
        }
        match self.t.get(self.i) {
            Some(T::Op('%')) => {
                v.n /= 100.0;
                v.percent = true;
                self.i += 1;
            }
            Some(T::Unit(u)) if v.unit.is_none() && v.money.is_none() => {
                v.unit = Some(u);
                self.i += 1;
            }
            Some(T::Money(c)) if v.unit.is_none() && v.money.is_none() => {
                v.money = Some(c.clone());
                self.i += 1;
            }
            _ => {}
        }
        Some(v)
    }
}

fn change(n: f64, from: &U, to: &U) -> Option<f64> {
    if from.kind != to.kind {
        return None;
    }
    if from.kind == 3 {
        let c = match from.show {
            "°F" => (n - 32.0) / 1.8,
            "K" => n - 273.15,
            _ => n,
        };
        return Some(match to.show {
            "°F" => c * 1.8 + 32.0,
            "K" => c + 273.15,
            _ => c,
        });
    }
    Some(n * from.by / to.by)
}

/// Without the noise of binary fractions, and without zeros at the end.
pub fn show(n: f64) -> String {
    if n == 0.0 {
        return "0".into();
    }
    let digits = (10 - n.abs().log10().floor() as i32 - 1).clamp(0, 12) as usize;
    let s = format!("{n:.digits$}");
    let s = if s.contains('.') {
        s.trim_end_matches('0').trim_end_matches('.').to_string()
    } else {
        s
    };
    if s == "-0" {
        "0".into()
    } else {
        s
    }
}

/// True when two currencies stand in it: only then are the day's rates needed.
pub fn needs_rates(text: &str) -> bool {
    let t = text.trim();
    t.len() < 200
        && split(t).is_some_and(|t| {
            let mut c: Vec<&String> = t
                .iter()
                .filter_map(|x| if let T::Money(c) = x { Some(c) } else { None })
                .collect();
            c.sort();
            c.dedup();
            c.len() > 1 && t.iter().any(|x| matches!(x, T::Num(_)))
        })
}

/// The answer, when the whole line is a sum.
pub fn sum(text: &str, rates: Option<&Rates>) -> Option<Answer> {
    let line = text
        .trim()
        .trim_end_matches('=')
        .trim_end()
        .trim_end_matches('?')
        .trim_end();
    if line.is_empty()
        || line.len() > 200
        || line.contains('\n')
        || !line.contains(|c: char| c.is_ascii_digit())
    {
        return None;
    }
    // Dates, ranges, times, telephone numbers and versions: digits held together by one sign, without a gap.
    let tight = !line.contains(char::is_whitespace)
        && !line.contains(['+', '*', '×', '÷', '%', '^', '(', '€', '$', '£', '¥', '₹']);
    if tight && line.contains(['-', '–', '/', ':', '.']) && !line.contains(|c: char| c.is_alphabetic()) {
        return None;
    }
    if line.starts_with('+') || line.starts_with('0') && line.len() > 1 && line.as_bytes()[1].is_ascii_digit()
    {
        return None; // a telephone number
    }
    let t = split(line)?;
    let mut p = P {
        t: &t,
        i: 0,
        rates,
        used: false,
        worked: false,
        deep: 0,
    };
    let mut v = p.sum()?;
    if p.t.get(p.i) == Some(&T::In) {
        p.i += 1;
        match p.t.get(p.i)? {
            T::Unit(u) => {
                v.n = change(v.n, v.unit?, u)?;
                v.unit = Some(u);
            }
            T::Money(c) => {
                let from = v.money.clone()?;
                v.n = p.exchange(v.n, &from, c)?;
                v.money = Some(c.clone());
            }
            _ => return None,
        }
        p.i += 1;
        p.worked = true;
    }
    if p.i != t.len() || !p.worked || !v.n.is_finite() || v.n.abs() >= 1e15 {
        return None;
    }
    if v.percent {
        v.n *= 100.0;
    }
    let (unit, n) = match (&v.unit, &v.money) {
        (Some(u), _) => (
            u.show.to_string(),
            if u.kind == 3 {
                format!("{:.1}", v.n).trim_end_matches(".0").to_string()
            } else {
                short(v.n)
            },
        ),
        (_, Some(c)) => (c.clone(), format!("{:.2}", v.n)),
        _ if v.percent => ("%".into(), show(v.n)),
        _ => (String::new(), show(v.n)),
    };
    let text = match unit.as_str() {
        "" => n,
        "%" => format!("{n}%"),
        u => format!("{n} {u}"),
    };
    Some(Answer {
        text,
        value: v.n,
        unit,
        date: p.used.then(|| rates.map(|r| r.date.clone())).flatten(),
    })
}

/// Measures need fewer digits than sums.
fn short(n: f64) -> String {
    let digits = (4 - n.abs().max(1e-9).log10().floor() as i32).clamp(0, 9) as usize;
    let s = format!("{n:.digits$}");
    if s.contains('.') {
        s.trim_end_matches('0').trim_end_matches('.').to_string()
    } else {
        s
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sums() {
        let r = Rates {
            date: "2026-03-12".into(),
            per_euro: [("USD".to_string(), 1.25), ("INR".to_string(), 100.0)].into(),
        };
        for (q, a) in [
            ("18% of 129", "23.22"),
            ("(3 + 4) * 2", "14"),
            ("3 + 4 * 2 =", "11"),
            ("2^10", "1024"),
            ("129 + 19%", "153.51"),
            ("200 - 10%", "180"),
            ("0.1 + 0.2", "0.3"),
            ("2,40 + 1,10", "3.5"),
            ("1,234.50 * 2", "2469"),
            ("1.234,50 * 2", "2469"),
            ("10 / 4", "2.5"),
            ("12 x 12", "144"),
            ("12×3", "36"),
            ("-5 + 3", "-2"),
            ("5 km in miles", "3.1069 mi"),
            ("180 cm in ft", "5.9055 ft"),
            ("72 f in c", "22.2 °C"),
            ("3 cups to ml", "709.76 ml"),
            ("2 h + 30 min", "2.5 h"),
            ("1.5 GB / 3 MB", "500"),
            ("$20 in EUR", "16.00 EUR"),
            ("20 EUR in rupees", "2000.00 INR"),
            ("€3.50 * 4", "14.00 EUR"),
            ("15% of $80", "12.00 USD"),
            ("100 km/h in mph", "62.137 mph"),
            ("1/3 + 1/3", "0.6666666667"),
        ] {
            assert_eq!(sum(q, Some(&r)).map(|x| x.text).as_deref(), Some(a), "{q}");
        }
        assert_eq!(
            sum("$20 in EUR", Some(&r)).unwrap().date.as_deref(),
            Some("2026-03-12")
        );
        for q in [
            "1/0",
            "129",
            "12.03.2026",
            "12-14",
            "3/12",
            "555-1234",
            "+49 30 1234",
            "030 123 + 4",
            "10:30",
            "Buy 3 + 4 eggs",
            "call 5",
            "5 km",
            "$20",
            "2 kg + 3 m",
            "() + 1",
            "1 +",
            "",
            "a + b",
            "20 EUR in kg",
            "((((((((((((((((((((((((((((((((((((((((((((((((((((((1))",
            "1.0.2 + 3",
            "50%",
        ] {
            assert_eq!(sum(q, Some(&r)), None, "{q}");
        }
        assert_eq!(sum("$20 in EUR", None), None, "without rates it does not guess");
        assert!(needs_rates("20 usd in eur") && !needs_rates("$20 * 3") && !needs_rates("see you in usd"));
    }
}
