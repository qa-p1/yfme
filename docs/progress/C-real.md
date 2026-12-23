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
| The small windows (popup, picker, screenshot) were empty on X11 | GTK leaves its drawing context on the thread, and the new engine is refused its own. The app takes it off the thread right before it makes a window (`_freeThread` in `lib/app/windows.dart`) |
| The first screenshot after a start showed no picture to cut | the window was told which picture before its page stood. Whoever listens gets the last word now |
| A film said "It cannot be played" and played | the player reports a missing sound device as a failure of the film. Only a film that does not move for 3 seconds has failed |
| Now and then "a file is not there" from the reminders at the start | two plans were written at once. One after the other now |

## Found by measuring, and put right

- With 100,000 things, the counts and the reminders were read out of the whole table after every change, for a quarter of a second, and nothing
  else got at the chat meanwhile. The same for "was this copied before". Four more indexes; now a few milliseconds.
- Search weighed every row with a common word and cut a line of text for each. It looks at the newest 20,000 rows of a word now, and cuts 60.
- "zermatt lodge", one word in the title and one in the text, was not found when more than 3,000 other things had "lodge" in them.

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
- **Linux, several windows on X11:** the GDK GLX context of the window that was drawn last stays current on the thread, and `eglMakeCurrent` of the next
  Flutter engine is refused: "Failed to setup compositor shaders", and that window stays empty for good. `gdk_gl_context_clear_current()` right before
  `WindowController.create` is enough.
- `media_kit` sends mpv's complaints as `error`, also ones that stop nothing (no sound device).
- `connectivity_plus` on Linux throws where nobody can catch it when there is no system bus.
- `Future<Map>.timeout(onTimeout: () {})` behind a `FutureOr<void>` throws a `TypeError` at run time only.

## Not there on this machine

A window manager, a tray, a key service, a system bus, a microphone, a camera, sound. What needs them is in `docs/device-tests.md`.
