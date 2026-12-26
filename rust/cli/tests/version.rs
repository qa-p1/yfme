#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::process::Command;

#[test]
fn says_its_version() {
    let out = Command::new(env!("CARGO_BIN_EXE_yfme"))
        .arg("--version")
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), "yfme 1.1.0");
    assert!(out.status.success());
}
