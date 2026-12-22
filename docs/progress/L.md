# L: log, link and files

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
