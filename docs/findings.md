# Findings

What real machines and libraries did, with the date, system version and steps. Facts here win over
the spec's platform lists.

## Already checked

- The Dart packages in `docs/architecture.md` resolve together on Flutter 3.50.3 and build together into a Linux app.
  It needed these system packages: `libgtk-3-dev ninja-build libmpv-dev libsecret-1-dev libayatana-appindicator3-dev
  libwebkit2gtk-4.1-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev`.
- The Rust libraries there compile on Rust 1.97 on Linux.
- `reference/core` passes its 8 tests: pairing by QR and by digits, syncing through a Home device, any order of changes, going on with a stopped
  file, one file from two devices, removing a device, search. All on one computer. Never tried between two networks or through a relay.
- `reference/saver` passes its 24 Rust and 6 Python tests on Linux. It comes from yfdm, whose builds use it on all five systems.
- `reference/smart` ran on Linux with a plain processor:
  - Words: a drawn receipt, turned 3 degrees, 6 of 6 lines found in 20 ms, with "2.40" read as "2,40". So numbers must accept both.
  - Speech: 13 seconds of an old recording in 1.6 seconds, every word right.
  - Meaning: "lease agreement" found the rent contract, "Zahnarzt" the dentist, "how do I get online there" the Wi-Fi note. "that
    pasta video" put the Wi-Fi note 0.002 above the pasta. So meaning only adds to word search and never replaces it.
  - Pictures: cat, bee and receipt found from words. "something to drive" put a receipt 0.002 above the car, and a search for something that
    is not there still gives a first place. So weak finds go under "Might fit too", or are left out.
  - Translate: English to German, right words, but given two sentences at once it left one out. So one sentence at a time.
- `pro_video_editor` edits on Android, iOS and macOS only. That is why Windows and Linux use `ffmpeg`.

## Seen while building

- 2026-12-22, freeing space. The plan's rule "answer `no` while your own question is open, if your own id is lower" can lose the last copy: A asks B, B
  says yes, then B asks A while A has not let go yet, and A, with the higher id, says yes too. A simulation showed it. So a device with an open
  question never says yes unless it gives that question up first. 20 runs of 10,000 random steps with 5 devices keep a whole copy.
- 2026-12-22, a file that got its name (a rename) while a player read it looked "gone" for a moment and its pieces were forgotten. It is read again
  from its new place now.
- Added Rust libraries, each because the core needs it: `fs4` (free space on a disk; MIT or Apache-2.0), `futures-core` (the type for a streamed answer in
  `axum`; MIT or Apache-2.0). For tests only: `tempfile`, `iroh-relay`, `reqwest`, `rustls`.
- `flutter_inappwebview` 6.1.5 still names a ProGuard file that Android's build tools 9 refuse. `android.r8.proguardAndroidTxt.disallowed=false` in
  `android/gradle.properties` lets it build.
- `androidx.core` 1.19 needs Android 37 to build against, so `compileSdk` is 37.
- `pro_video_editor` on Linux needs C++17, which clang 14 on Ubuntu 22.04 does not use by itself. It is set in `linux/CMakeLists.txt`.

- Added Dart packages, both already there as parts of others: `dbus` (the desktop portal's screenshot on Wayland; MPL-2.0) and `nativeapi`
  (dragging things out of the chat to the desktop; MIT).
- `xcap` and `arboard` are not used. They need screen libraries that a Home device does not have, and `ffmpeg`, `screencapture` and the
  portal take pictures of the screen already; `clipboard-rs` covers the clipboard.
- More Rust libraries: `encoding_rs` (pages in old alphabets; MIT or Apache-2.0, BSD-3), `sha2` (checks of downloads; MIT or Apache-2.0), `x11rb` (the
  window in front and resting on X11; MIT or Apache-2.0), `objc2-app-kit` (the clipboard on macOS; MIT), `qrcode` (the terminal's code; MIT or Apache-2.0).
- `symphonia` 0.5 reads no Opus. Sounds of that kind are read by the app's own player and by `ffmpeg` where there is one, and get no words else.
- whisper's bindings are made for 64 bits unless bindgen finds the phone's headers: cargokit hands it the NDK's folder (for 32-bit ARM).
- `pro_video_editor` 2.65 needs Xcode 26 to build for iOS and macOS.
- The lint of `camera_android_camerax` falls over a bug of its own in release builds, so the packages are not linted.

- **Linux, serious:** `libflutter_linux_gtk.so` (debug, profile and release, 3.50.3) exports LLVM's `_Unwind_RaiseException` and nine others. The program names
  it before `libgcc_s.so.1`, so every C++ exception in a plugin and every panic in Rust uses the wrong one and ends the app with
  "terminate called recursively", also where it is caught. Seen with `flutter_secure_storage` on a desktop without a key service: yfme ended two
  seconds after its start. The way out stands in `linux/runner/CMakeLists.txt`, before the libraries:
  `target_link_options(${BINARY_NAME} PRIVATE "-Wl,--push-state,--no-as-needed" "-lgcc_s" "-Wl,--pop-state")`. Tried: `readelf -d` shows `libgcc_s.so.1` first, and the
  same exceptions are caught.
- **Linux, several windows on X11:** the GDK GLX context of the window that was drawn last stays current on the thread, and `eglMakeCurrent` of the next
  Flutter engine is refused: "Failed to setup compositor shaders", and that window stays empty for good. `gdk_gl_context_clear_current()` right before
  `WindowController.create` is enough.
- **Windows, serious:** Flutter 3.50 draws all engines of a program through one graphics state (ANGLE), and one engine that starts to draw takes it away
  from another in the middle of its frame. With an engine for each small window yfme ended a few seconds after its start, on every machine tried
  (`rx::StateManager11::updateState`, flutter/flutter issue 197347, open on 2026-12-23). So on Windows the small windows are more **views of one engine**:
  `windows/runner/small_windows.cpp` makes them with `FlutterDesktopEngineCreateViewController`, which `flutter_windows.dll` exports but no public header names, and
  `lib/app/run.dart` starts with `runWidget`. `desktop_drop` knows only the first view, so drops on a small window come from `nativeapi`, whose
  list of all windows leaves out hidden ones, so the frame is asked for by its handle. When Flutter is
  updated: look first whether the function is still there; the build fails if not.
- `media_kit` sends mpv's complaints as `error`, also ones that stop nothing (no sound device).
- `connectivity_plus` on Linux throws where nobody can catch it when there is no system bus.
- `Future<Map>.timeout(onTimeout: () {})` behind a `FutureOr<void>` throws a `TypeError` at run time only.
- `libmpv` is `.so.1` on Ubuntu 22.04 and `.so.2` on newer systems. The packages bring their own.
- Android: the share sheet and the app take turns on one Flutter engine, so that one core runs.

- 2026-12-23, "Where it connects" in the spec leaves out one thing the plan asks for: a plugin with the permission `net:<host>`, like the example for
  Notion. It connects only to hosts that it names and the person allowed, over `https`. About shows it as a line of its own.

- 2026-12-23, the real models on GitHub's machines (`models.yml`):
  - `whisper-rs` 0.16: `set_abort_callback_safe` reads its closure as another type than it wrote, so hearing stopped at random with an error. The plain
    `set_abort_callback` with a pointer to the flag is used instead.
  - The `opus-mt` models for Hindi say other things than the text ("euros" became dollars, "the warranty ends" became "the reason ends"), both ways. The plan
    does not list a bad pair, so Hindi is not among the languages of Translate. It still is for times and for finding.
  - Any of the models may change a number. One that is not in the translation stands behind it in brackets, as it was written.
  - "Means the same" by the plan's first rule (0.02 above the middle) put the right thing first for 31 of 40 searches and showed something for all ten that
    fit nothing. With what all texts have in common taken away it is 35 first; with the rule in the architecture 33 are shown and none of the ten. The
    two numbers in it were found with these same searches, so another chat may do a little worse.
  - A page on its side: read on its head it gives more letters than read sideways, so both ways are tried and the better one counts.

- 2026-12-23, speed on GitHub's machines (`docs/progress/Z2.md` has all numbers), what was over its target:
  - macOS: the app took 3.3 s to its chat with 100,000 things, the target is 1 s. Measured once on a virtual Mac, where Linux took 1.05 s and Windows 0.52 s. The core
    was 0.32 s of it, the cause of the rest is not known. Look at it first on a real Mac: number 46 of `docs/device-tests.md`.
  - macOS, search 144 ms and 88 MB/s between two devices: another machine of the same kind gave 63 ms and 187 MB/s with the same core.
  - Linux, 1.23 % of a core with nothing to do, against 0.5 % and 0.9 % on other machines.

## To prove first

- iroh between two real networks, and an iPhone coming back from the background (L6).
- Putting a copy on the Android clipboard while another app is in front (A5). Google's own texts do not agree on whether it is allowed. If it is not:
  a notification with "Copy".
- The app group shared by the iPhone app, share sheet, keyboard and widgets after sideloading with a free Apple ID (A1).
  Tools may give the group another name: look for `ALTAppGroups` in the app's Info.plist first. If no group exists: the share sheet hands text and links
  over through a `yfme://` link, as in `reference/saver/ios`, and files say "Open yfme and drop it there".
- Watching the clipboard on GNOME with Wayland (A4). No sign of support for it was found.

- 2026-12-23, `whisper.cpp` is made for exactly the processor of the machine that builds it (`GGML_NATIVE`), which on GitHub can be a server with AVX-512: on most
  PCs the app would have ended with "illegal instruction" at the first voice note. `.cargo/config.toml` turns that off. It now needs AVX2, FMA, F16C and BMI2
  (Intel since 2013, AMD since 2015), and `speech::can_hear` looks for them, so that an older computer says it cannot do that instead of ending.

- 2026-12-26, the version. The rules say "No 1.1". Version 1.0.0 was published on 25 December 2026, and `build.yml` never replaces what people already have. The
  maker asked for a new draft after that, so it is 1.1.0, with build number 2, which Android needs to install it over the first.

- 2026-12-26, `open_filex` refuses files in Documents without the right to all files, also those that yfme wrote itself. On Android yfme opens files through its own
  `FileProvider` now (`Clip.view`), which needs no right.
- 2026-12-26, the rule of the spec that big files stay where they were dropped lost chats: a phone that was deleted took its big files along, though a computer was
  paired. Computers keep everything by themselves now.
- 2026-12-26, the packages of 1.0.0 for Android had no `libc++_shared.so`, which `whisper-rs` links to, so Android refused to load the core ("yfme could not start"). It was
  seen on an emulator with Android 14, in the first test that ran the whole app on one; none of the four packages had the file. Cargokit takes it from the NDK now.
  `.github/apk_libs.py` looks in each package for what its libraries need, and `.github/apk_start.sh` starts the package that people get.
- 2026-12-26, speech. On 25 real recordings of people telling a device what to do, Whisper base got 32 of 100 words wrong, Whisper small 19, and Parakeet TDT 0.6B v3
  12, and Parakeet was also the fastest. Its licence is Creative Commons Attribution 4.0, and About names it. It runs in `rten`, which was there already, so there is no new
  dependency; `rten` has the feature `mmap` now, so that a phone does not hold 671 MB in memory twice.
- 2026-12-26, Parakeet says "Yeah." or "Thank you." to a hiss when nobody speaks. `noise` in `speech.rs` drops such words where the sound has no voice in it.
- 2026-12-27, folders on an iPhone. `file_picker` gives the path of a picked folder and never asks the iPhone to be let in, so nothing could be read or written there.
  yfme has a picker of its own (`Outside` in `Phone.swift`) that asks, and keeps a bookmark for the next start.
- 2026-12-27, the page that picks files works for the app whose name it is told. Where yfme was signed anew under another name, or runs inside LiveContainer, that name does
  not match its signature, and "Open" does nothing. `RealName` in `Phone.swift` tells it the signed name. It uses a private class of iOS, does nothing where that is
  missing, and was not tried on a phone.
- 2026-12-27, widgets, the share sheet and the keyboard cannot work inside LiveContainer. It runs an app without installing it, and iOS only knows the extensions of apps that
  are installed. Nothing in yfme can change that.
- 2026-12-27, a phone where yfme was deleted and installed again was one more device, and had to be paired again. Its id cannot be used a second time, because changes are
  numbered per device. It signs its place over to the new id now: "The same phone after a new install" in `docs/architecture.md`.
- 2026-12-27, there were two backups on a phone, one with a switch and one with a password, side by side. Who made the second saw the switch of the first stay off. The
  one with a password has a page of its own now, and the switch is the backup.
- 2026-12-27, whether an iPhone lets yfme into the folder again after a new install with the bookmark from its safe is not known. Where it does not, yfme asks for the
  folder and opens Files at that place.
- 2026-12-27, Parakeet heard nothing on a build machine and everything on others. Its weights have 8 bits, and processors for PCs without VNNI (AVX-512) add two products
  into 16 bits, which overflows. That is most PCs people have; phones and Macs with Apple's processor are not concerned. `halve.rs` halves the weights in memory while the
  model is opened there. On 20 commands it hears as well as before: 16 word for word, against 15. The test runs both ways on every machine.
