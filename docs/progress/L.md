# L: log, link and files

What was built in this part, and what the next person must know.

## L1: the log and the files, whole

- `rust/core/src/{log,thing,query,files,settings,versions,lock,seal,time}.rs`, tests in `rust/core/tests/log.rs`.
- On this Linux machine with 100,000 things, debug build: first page under 1 ms, search 85 ms.
- The crash test starts itself again and is killed 200 times: 738 whole files, all right on the disk.
- A blanked op keeps its number and loses its value. `removed` and `until` keep theirs: a device that was off for a
  year learns from them that the thing is gone.

## L2, L3: the link and who keeps what

- `node.rs` is new around the parts of `reference/core` that were proven. `moves.rs` fetches files; `keep.rs` says which; `hidden.rs` seals.
- `rust/core/tests/link.rs`, 10 tests: pairing by QR and digits, a drop on three devices within a second, two chats become one (with hidden things),
  a removed device stays out, files from two devices, 30 stops while a file moves, through a relay in the test that saw no word of it, 10,000 broken
  frames, finding by the local network, folders with dates and the run mark.
- A thing's files are sealed with a key of their own, which lies in the thing's sealed value. So joining another chat seals small values again and
  no files.

## L4: the running core

- `engine.rs` is the one core, `api.rs` its JSON, `serve.rs` the addresses under 127.0.0.1. `rust/core/tests/engine.rs`, 5 tests.

- The rest of the core is in: `jobs/` (words, speech, meaning, pictures, translation, models), `clip/`, `rules.rs`, `remind.rs`, `gift.rs`,
  `backup.rs`, `bring.rs`, `take_out.rs`, `watch.rs`, `plugins/`, `page.rs`, `pdf_tools.rs`, `image_tools.rs`, `web.rs`, `tools.rs`, `local.rs`.
  `rust/core/tests/more.rs`, 9 tests, and 53 tests inside the modules pass on Linux.
- Not seen yet: the Windows and macOS parts of `clip/system.rs` were never compiled on those systems. The model tests need the download from
  Hugging Face, which this machine may not reach, so they run in the `Models` workflow only.
- The feature `desk` of the core holds everything that needs a screen (clipboard, shortcuts, typing). The bridge turns it on for
  computers, the command line leaves it off, so a Home device needs no screen libraries.

## L5: the command line and the Home device (in work)

- `rust/cli/src/{main,home}.rs`, `docs/home.md`. Tests in `rust/cli/tests/run.rs`: written, first run not finished yet.
