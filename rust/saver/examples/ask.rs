//! The saver as a program, for tests from other languages: `{"n": 1, "q": {question}}` a line in, and
//! `{"n": 1, "a": {answer}}` for each answer out. See `src/api` for the questions.
use serde_json::{json, Value};
use std::io::{BufRead, Write};

fn main() {
    for line in std::io::stdin().lock().lines() {
        let Ok(line) = line else { return };
        let Ok(ask) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let n = ask["n"].clone();
        let _ = yfme_saver::api::call(&ask["q"].to_string(), move |a| {
            let a: Value = serde_json::from_str(&a).unwrap_or(Value::Null);
            let mut out = std::io::stdout().lock();
            let _ = writeln!(out, "{}", json!({ "n": n, "a": a }));
            let _ = out.flush();
        });
    }
}
