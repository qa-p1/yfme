# Requests

What one part asked of another and is still open. What the core and the app's start were asked for is done; how it answers stands in
`docs/architecture.md`, and `rust/core/tests/asked.rs` and `answers.rs` hold it to that.

For Android:

- `DropFile.uri`: read a file from Android's `content://` address, which "a folder" gives there. Solved natively, not in the core.
- A channel `io.github.qap1.yfme/screen` with `can`, `start {path}` and `stop`. The tile in Drop is hidden until it answers.
- Pictures on the clipboard, reading and putting. Only text can be used now.

For Android and iPhones:

- The channel `io.github.qap1.yfme/share`, and the Inbox of the share extension, as written in `lib/system/share_in.dart`.

For the native side:

- `docs/progress/native-windows.patch` (Linux, Windows, macOS) and `native-phones.patch` (Android, iOS). Written against this tree, not built.
- Windows and macOS installers: nothing registers the scheme `yfme` on Windows yet.
- iOS: ringing at a place while yfme is closed needs `CLCircularRegion` in Swift.
