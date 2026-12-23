# The core against the pages, and the real app

What was done after all pages stood: the core answers everything the pages ask, both cores are held to one shape, and the app was run for real on
Linux (Xvfb, software drawing, no window manager, no system bus, no key service, `YFME_OFFLINE=1`).

## How to do it again

- `YFME_WRITE=1 cargo test -p yfme_core --test answers` writes what the real core answers into `test/fixtures/real`. Without `YFME_WRITE` the
  test compares shapes. `test/core/real_answers_test.dart` compares the same with `FakeCore` and opens every page on these answers.
- `TOUR_DIR=<chat> TOUR_TO=<pictures> flutter test integration_test/tour.dart -d linux` opens every page and every thing of a chat in the real app
  and keeps a picture of each.
- `flutter test integration_test/app_test.dart -d linux --dart-define=YFME_CLI=<program yfme>` is the test in CI.
- `STORM_SECS=60 cargo test -p yfme_core --test storm -- --nocapture`: four devices, each a process of its own, really killed.
- `dart run tool/measure.dart`: the Speed table. Numbers in `Z2.md`.

## Found by running it, and put right

| What | Why |
|---|---|
| Links were never saved and videos had no picture where the system bus is missing | the question for the network never came back, and the saver waited behind it. One service holds up the next for 5 seconds at most now, and without a bus nothing is asked |
| A video dropped before that never got its picture | the core asks once. At each start the app looks for pictures that are missing |
| The chat stood a hand's breadth past its end | several things came at once and became smaller while the list was moving |
| A photographed receipt had no total | the reader gives the amounts as a column of their own. They go beside their words now, also when the paper lies crooked |
| "13.1 MB of your 13.3 MB is here" on the only device | the log itself was counted as something that is missing |
| "2 files, 1.1 KB" with a folder of 1.7 MB | folders were not counted |
| "That device cannot be reached" for a link without internet | other words for links |
| A pause button on a link that is being saved | it did nothing |
| A dropped sound said 0:00 | whoever reads it first writes its length down |
| After a device was removed from its chat, shortcuts were dead until the next start of the app | the thread that holds the keys had ended |
| The welcome cut its drawing at the top and the bottom on a computer | |

## Found by the storm, and put right

- Two devices often have two connections. When the one in use broke during a sync, the other stayed and nobody synced again until the next change.
- Killed after the last piece of a file and before it got its name: it stood as "moving" for ever.
- Things that were emptied on one device stood in Removed on the others for up to a minute.
- Before that, by `asked.rs`: a file could be swept while it was taken in; two files of one name at the same moment could become one.

## For `docs/findings.md`

- **Linux, serious:** `libflutter_linux_gtk.so` (debug, profile and release, 3.50.3) exports LLVM's `_Unwind_RaiseException` and nine others. The program names
  it before `libgcc_s.so.1`, so every C++ exception in a plugin and every panic in Rust uses the wrong one and ends the app with
  "terminate called recursively", also where it is caught. Seen with `flutter_secure_storage` on a desktop without a key service: yfme ended two
  seconds after its start. The way out is in `linux/runner/CMakeLists.txt`, before the libraries:
  `target_link_options(${BINARY_NAME} PRIVATE "-Wl,--push-state,--no-as-needed" "-lgcc_s" "-Wl,--pop-state")`. Tried: `readelf -d` shows `libgcc_s.so.1` first, and the
  same exceptions are caught.
- `connectivity_plus` on Linux throws where nobody can catch it when there is no system bus.
- `Future<Map>.timeout(onTimeout: () {})` behind a `FutureOr<void>` throws a `TypeError` at run time only.

## Not there on this machine

A window manager, a tray, a key service, a system bus, a microphone, a camera, sound. What needs them is in `docs/device-tests.md`.
