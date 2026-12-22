# L: log, link and files

## L1: the log and the files, whole

- `rust/core/src/{log,thing,query,files,settings,versions,lock,seal,time}.rs`, tests in `rust/core/tests/log.rs`.
- On this Linux machine with 100,000 things, debug build: first page under 1 ms, search 85 ms.
- The crash test starts itself again and is killed 200 times: 738 whole files, all right on the disk.
- A blanked op keeps its number and loses its value. `removed` and `until` keep theirs: a device that was off for a
  year learns from them that the thing is gone.
