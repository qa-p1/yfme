//! The fixtures that Dart reads too, so that the two languages cannot drift apart: each decodes, and encodes to the same
//! JSON again, apart from what is null.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use serde::{de::DeserializeOwned, Serialize};
use serde_json::{json, Value};
use std::path::Path;
use yfme_core::commands::{Call, Command};
use yfme_core::remind::ticks;
use yfme_core::thing::{known_kind, Drop, Found, Page, Thing};

fn read(path: &Path) -> Value {
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}

fn folder(name: &str) -> Vec<(String, Value)> {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../test/fixtures")
        .join(name);
    let mut out: Vec<(String, Value)> = std::fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .map(|p| (p.file_stem().unwrap().to_string_lossy().to_string(), read(&p)))
        .collect();
    out.sort_by(|a, b| a.0.cmp(&b.0));
    assert!(!out.is_empty(), "{name}");
    out
}

/// Without what is null: one side leaves it out, the other writes it.
fn bare(v: &Value) -> Value {
    match v {
        Value::Object(m) => m
            .iter()
            .filter(|(_, v)| !v.is_null())
            .map(|(k, v)| (k.clone(), bare(v)))
            .collect(),
        Value::Array(a) => a.iter().map(bare).collect(),
        v => v.clone(),
    }
}

fn same<T: Serialize + DeserializeOwned>(name: &str, v: &Value) {
    let x: T = serde_json::from_value(v.clone()).unwrap_or_else(|e| panic!("{name}: {e}"));
    assert_eq!(bare(&serde_json::to_value(&x).unwrap()), bare(v), "{name}");
    let mut newer = v.clone();
    newer["from_the_future"] = json!({ "a": 1 });
    serde_json::from_value::<T>(newer).unwrap_or_else(|e| panic!("{name}, from a newer yfme: {e}"));
}

#[test]
fn every_command() {
    let all = folder("commands");
    for (name, v) in &all {
        assert_eq!(v["t"], json!(name));
        same::<Command>(name, v);
    }
    // Taking a field away, as Dart writes it.
    same::<Command>(
        "set",
        &json!({ "t": "set", "thing": "a", "field": "title", "value": null }),
    );
}

#[test]
fn every_question() {
    for (name, v) in folder("asks") {
        let v = json!({ "q": "ask", "name": v["name"], "args": v["args"] });
        same::<Call>(&name, &v);
    }
}

#[test]
fn every_kind_of_thing() {
    for (name, v) in folder("things") {
        same::<Thing>(&name, &v);
        let kind = v["kind"].as_str().unwrap();
        assert_eq!(known_kind(kind), if kind == "hologram" { "file" } else { kind });
    }
}

#[test]
fn pages_drops_and_what_was_found() {
    for (name, v) in folder("state") {
        match name.as_str() {
            "page" => same::<Page>(&name, &v),
            "found" => same::<Found>(&name, &v),
            "drop" => same::<Drop>(&name, &v),
            // The state is told only, never read.
            _ => {}
        }
    }
}

#[test]
fn ticks_have_the_same_names() {
    let file = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../test/fixtures/ticks.json");
    for c in read(&file).as_array().unwrap() {
        let got: Vec<Value> = ticks(c["text"].as_str().unwrap())
            .into_iter()
            .map(|(k, l)| json!([k, l]))
            .collect();
        assert_eq!(json!(got), c["lines"]);
    }
}
