//! Runs a script from stdin in the embedded JS engine; prints what it logged.
//! Used by the end-to-end checks to solve YouTube challenges like the app does.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::io::Read;

fn main() {
    let mut s = String::new();
    std::io::stdin().read_to_string(&mut s).expect("stdin");
    match yfme_saver::core::js::eval(&s) {
        Ok(out) => print!("{out}"),
        Err(e) => {
            eprintln!("{e:#}");
            std::process::exit(1);
        }
    }
}
