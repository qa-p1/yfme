# Requests

What one part asked of another and is still open. What the core and the app's start were asked for is done; how it answers stands in
`docs/architecture.md`, and `rust/core/tests/asked.rs` and `answers.rs` hold it to that.

What was asked of Android, iPhones and the installers is done too, see `A5.md`, `A1.md` and `Z3.md`.

## From B (the native side)

For the page Phone extras (`lib/more/extras.dart`):

- When Android refuses the permission for text messages, one line: "Android may ask you to allow restricted settings first: yfme's page in the settings, the
  three dots."

For whoever has the repository:

- The secrets `YFME_KEYSTORE_B64`, `YFME_KEYSTORE_PASSWORD`, `YFME_KEY_ALIAS` and `YFME_KEY_PASSWORD`, before the first release is published.
- Settings, Pages, Source: GitHub Actions. Then the workflow Site, by hand.
