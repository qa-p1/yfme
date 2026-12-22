# Reference code

Tested code that yfme starts from. Move it into the app as `docs/plan.md` says, then this folder can go.

| Folder | What | Goes to | Task |
|---|---|---|---|
| `core` | The log, pairing, syncing, files in pieces, search | `rust/core` | L1, L2 |
| `saver` | Saves the real video behind a link, from yfdm | `rust/saver`, `python/`, `lib/saver` | A2 |
| `smart` | Reads pictures, hears speech, finds by meaning and by picture, translates | `rust/core/src/jobs` | W1, W2, W5, T3 |

`cargo test` in `core`: 8 tests. `cargo test` in `saver/rust`: 24 tests.
