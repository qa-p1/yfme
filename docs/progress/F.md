# F: foundation

What was built in this part, and what the next person must know.

## F1

- Project, Rust workspace, bridge, icons, permissions, checks and both workflows are in.
- The bridge is made with `flutter_rust_bridge_codegen generate` (2.13.0). It has four functions that carry JSON, so
  it has to be run again only when `rust/bridge/src/api.rs` changes. Give it its own `CARGO_TARGET_DIR`: it builds with
  other flags and would throw away your normal build.
- `tool/icons.py` draws every icon from the shapes in `assets/icon/icon.svg`.
