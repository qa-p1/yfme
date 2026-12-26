# yfme: the plan

**Goal:** everything in `docs/spec.md`, on all five systems, in **one release**.

**Read first:** `AGENTS.md`, `docs/spec.md`, `docs/architecture.md`, `docs/design.md`, and the READMEs in `reference/`.

**The result:** a draft GitHub release `v1.0.0` with a build for every system and every feature in it. There
is no smaller first version and no list of things for next time.

**A task has** Files (make these), Needs (what comes first), Gives (names others use, so keep them exact),
Tests (write first), and Done when (seen to work). Tick a box when everything under "What done means" in
`AGENTS.md` is true.

**True for every task**
- Names, fields, messages, folders and versions are the ones in `docs/architecture.md`. A new command, field or
  message is added there in the same commit as its code, with a fixture.
- Free only. No servers. Connections only as listed under "Where it connects" in the spec.
- Android 24+, iOS 15+, Windows 10 22H2+, macOS 13+, Ubuntu 22.04 or like it.
- Every screen in any group follows the rules at the top of group S.

**Order.** F first, then the groups as written. After F, these can be done side by side: L, and S. After L: A, W, R, T
and P, in any order, but in number order inside a group, and with the screens they name built first. W1 comes before A6 and
W3 before R1. Z is last.

## Easy to miss

Each needs a test in the task named.

1. The app is stopped, or the disk is full, in the middle of writing a file: nothing half shows as whole (L1).
2. Two devices free the same file at the same moment: one copy stays (L3).
3. A device's clock is years wrong: a change made after seeing its changes still wins, and its things do not sit at the end of the chat for ever (L1).
4. A folder with 100,000 small files, names Windows refuses, links that go in circles (L3).
5. A device that was off for a year comes back: it catches up, and what was removed long ago does not come back (P2).
6. Copying the same text again and again between devices must not go round in a loop (A4).
7. A password copied from a password app is never kept, sent, logged or shown (A4).
8. Sharing a 6 GB video from the phone's gallery: it is not read into memory, and the share sheet closes at once (A1).
9. A page or a video title with strange characters, very long, or trying to be a path or a script (A2, A3).
10. "Friday" written on a Friday, midnight, the day the clocks change, travelling to another time zone (W3, R1).
11. A hidden thing: not in search, widgets, notifications, thumbnails on disk, the log file or a plain backup (P1).
12. A full copy arrives while the person uses mobile data: big things wait (L6).

---

## F: foundation

### [x] F1: Project, checks and builds

**Files:** the Flutter project; `rust/` workspace with `core`, `bridge`, `saver`, `cli`; `rust_builder/`; `python/`;
`.github/workflows/{test,build}.yml`; `tool/{check_imports,fetch_tools}.dart`; `lib/main.dart`, `lib/core/log.dart`; `CHANGELOG.md`; `LICENSE`

**Gives:** an app that opens on all five systems and shows the version that Rust gives it.

- [x] Run `flutter create --org io.github.qap1 --platforms android,ios,windows,macos,linux --project-name yfme .`
      and keep this pack's files. Set the lowest systems. Formatter width 100. Keep `rust_builder/cargokit/**`, `build/**`,
      `packages/**` and `reference/**` out of the analyser.
- [x] Add the Dart packages from the architecture with exactly those versions.
- [x] Make the Rust workspace from `reference/core` and `reference/saver/rust`. `core` has `pub const PROTOCOL: u32 = 1;`. The program `yfme --version`
      prints `yfme 1.0.0`. `flutter_rust_bridge_codegen integrate` with the crate `rust/bridge`, built for all five systems.
- [x] `tool/fetch_tools.dart` gets the LGPL `ffmpeg` for Windows and Linux with a fixed SHA-256 and puts it and the `yfme` program next to the built app.
- [x] `tool/check_imports.dart` enforces "Who may import whom" and no `print` outside `log.dart`. Exit code 1 with file and line on a break.
- [x] Icons for every system from `assets/icon/icon.svg`, as `design.md` says.
- [x] `test.yml` runs every command from "Before every commit" on Ubuntu, `cargo test` for `core` on Windows, macOS and Ubuntu, and the saver's
      Python tests. `build.yml` starts from `reference/saver/ci/build.yml` and makes the APK (arm64, arm32, x86_64 and universal), the
      unsigned IPA, Windows zip and installer, macOS dmg (`codesign --force --deep --sign -`) and Linux tar.gz. System packages for Linux are in `findings.md`.

**Tests:** `test/tool/check_imports_test.dart`: a file in `lib/ui` importing `lib/chat` fails; a clean tree passes. `rust/cli/tests/version.rs`.
**Done when:** both workflows are green and the app opens from each build.

### [x] F2: Models, commands and messages

**Files:** `lib/core/{models,commands,failure,core_api}.dart`, `rust/core/src/{thing,query,api}.rs`, `test/core/{models,commands}_test.dart`, `test/fixtures/*.json`
**Needs:** F1
**Gives:** everything under "The log", "The link" and "CoreApi" in the architecture, in Dart and Rust, plus:

```dart
class Drop { String kind; String? text, note, to; List<DropFile> files; List<String> collections; Remind? remind;
  bool hidden; Duration? until; String? title; }
class DropFile { String? path; String? uri; String? name; bool folder; }     // uri: Android content://
class Remind { DateTime? at; String? every; Place? place; String? on; String text; }
class Place { double lat, lon; int metres; String name; bool leaving; }
class Rule { String id; Map<String, Object?> when; List<Map<String, Object?>> then; bool on; }
class Page { List<Thing> things; String? before; }
```

- [x] One JSON fixture per command, question, event and kind of thing. The same files are read by Dart and Rust tests, so the two sides
      cannot drift apart.

**Tests:** every fixture decodes and encodes to the same JSON in both languages; an unknown field is ignored; an unknown kind shows as a file.
**Leave alone:** screens.

### [x] F3: App frame and FakeCore

**Files:** `lib/app/{app,router,boot}.dart`, `lib/core/fake_core.dart`, `lib/ui/` (empty parts file), `test/support/{shots,pump}.dart`, `test/app/{router,fake_core}_test.dart`
**Needs:** F2
**Gives:**

```dart
Future<CoreApi> bootCore();       // YFME_FAKE=1 → FakeCore, else RealCore
class FakeCore implements CoreApi { FakeCore({CoreState? start}); static FakeCore full(); static FakeCore empty(); }
Future<void> pumpScreen(WidgetTester t, Widget screen, {CoreApi? core, Size size = const Size(390, 844), bool dark = false, double text = 1});
Future<void> shoot(WidgetTester t, String name, Widget screen, {CoreApi? core, Size size});  // build/shots/<name>-<light|dark>.png
```

Routes: `/welcome /first /chat /thing/:id /edit/:id /share /drop /scan /menu /search /library /collections /collections/:id /days /clipboard
/remember /remind /transfers /devices /devices/:id /pair /storage /friend/:id /rules /hidden /history /settings /sites /backup /extras`, and the
small windows `/popup` and `/picker`. From 860 wide, pages show inside `YfShell`.

- [x] `FakeCore.full()` holds the prototype's story, day by day: every card in Chat and Kinds, the devices "This phone", "Desk PC", "Home server"
      and "iPad", the transfers, clipboard, reminders and collections with the same numbers. Pictures are drawn in code. Commands change it the
      way the real one would, after 200 ms.
- [x] `shoot` loads the kit fonts the way `packages/yf_kit/test/kit_test.dart` does, and writes light and dark pictures at double size.

**Tests:** an empty core opens `/welcome`; one with things opens `/chat`; every route builds without an error on 320×568, 390×844, 1024×768 and 1280×800.
**Done when:** `YFME_FAKE=1 flutter run` shows a page for every route.

---

## L: log, link and files

### [x] L1: The log and the files, whole

**Files:** `rust/core/src/{log,thing,query,files,settings,versions,lock}.rs`
**Needs:** F2. Start from `reference/core`.
**Gives:**

```rust
impl Log { pub fn drop(&self, d: Drop) -> Result<Thing>; pub fn set(..); pub fn apply(..); pub fn have(..); pub fn missing(..);
  pub fn things(&self, q: &Query, before: Option<&str>, limit: usize) -> Result<Page>; pub fn rebuild(&self) -> Result<()>;
  pub fn blank(&self, now: u64) -> Result<usize>; }
impl Files { pub fn keep(&self, path: &Path, how: Keep) -> Result<Got>; pub fn put_piece(..); pub fn piece(..); pub fn wanted(..); pub fn finish(..); }
```

- [x] Keep the 8 tests passing while the code moves. Add the `things` table, days, counts, `ver/`, names on disk, cloning where the disk can.
- [x] Wrong clocks: a new change is always later than everything this device has seen, so it wins over an op from the future. A thing whose `at` lies in the future is
      placed at the time it arrived. When two devices connect and their clocks differ by over 5 minutes, both pages in Devices say which one looks wrong.
- [x] Disk full, no rights, file in use: nothing is counted, the thing says why, and it goes on by itself when there is room.
- [x] A crash test: a helper program is killed at random moments while it writes, 200 times.

**Tests:** easy-to-miss 1 and 3; paging gives every thing once while new ones arrive; `rebuild` gives the same `things`; 100,000 things: a page in under 10 ms,
a search in under 100 ms; a file of 0 bytes, of exactly 4 MiB, and one that grows while it is read.

### [x] L2: The link, whole

**Files:** `rust/core/src/{node,pair,near}.rs`, `lib/system/nearby.dart`
**Needs:** L1. Start from `reference/core`.
**Gives:** `Node::{start, show_offer, join, join_code, answer_join, sync, ask, connect_all, resume, pause}` and the state behind Devices and Transfers.

- [x] Every question in the architecture. The chat's key. Joining two chats. `gone` wipes. `nudge` after each change. Coming back after a loss.
- [x] Nearby with `mdns-sd` on computers and `bonsoir` on phones; Android needs `CHANGE_WIFI_MULTICAST_STATE` and a multicast lock while searching; iOS needs `NSLocalNetworkUsageDescription`
      and `NSBonjourServices` = `_yfme._udp`. Away from home on, off, and with an own relay.
- [x] Limits: 32 streams from one device, 32 MB for one message, 30 seconds of silence ends a stream. Pairing connections: 4 at once, 10 seconds each.

**Tests:** three nodes in one process: a drop on one is on the others in a second; joining two chats keeps both; `gone` wipes the third and it cannot come back with its old key;
a relay run inside the test (`iroh-relay` as a test dependency) carries a file and sees none of its bytes in the clear; broken frames never panic (10,000 random ones).

### [x] L3: Who keeps what

**Files:** `rust/core/src/{keep,folder}.rs`
**Needs:** L2
**Gives:** `Keep { mode, up_to, limit }`, `keep::wanted(&self) -> Vec<Want>` in the order to fetch, `keep::free_up(&self) -> Freed`, `folder::{pack, unpack, list}`

- [x] Fetch order: what a person tapped, then thumbnails, then newest first. Fair between devices. The limit holds.
- [x] Freeing exactly as the four steps in the architecture. "Free up" says what it would free before it does.
- [x] Folders: every rule in the architecture. A folder dropped twice sends only what changed.
- [x] Pause at 20% battery, Wi-Fi only over 50 MB, each and all, from settings.

**Tests:** easy-to-miss 2: 5 nodes, random freeing, coming and going for 10,000 steps, and every file always has a whole copy; easy-to-miss 4 on Windows, macOS and Linux;
an unpacked folder is the same as the one packed, with dates and the run mark; a list with `../x` is refused.

### [x] L4: Bridge and opening files

**Files:** `rust/bridge/src/api.rs`, `rust/core/src/serve.rs`, `lib/core/real_core.dart`
**Needs:** L3
**Gives:** `RealCore`, and `CoreApi.file(root, name)` as an address that plays before everything is here

- [x] One core per process, `core.lock`, second start shows the first window. Start to first page under 300 ms with 100,000 things.
- [x] `serve.rs`: ranges, `HEAD`, right types, only 127.0.0.1, 403 without the token, no listing.

**Tests:** a range at the end of a file that is not here asks for those pieces first; a stopped reader stops the asking; every fixture goes through `call` and back;
a wrong token gets nothing; two cores on one folder: the second gets `locked`.
**Done when:** two copies with `YFME_DIR` on one computer pair, and a video dropped in one plays in the other while it arrives.

### [x] L5: The command line and the Home device

**Files:** `rust/cli/src/{main,home}.rs`, `rust/core/src/local.rs`, `docs/home.md`
**Needs:** L4
**Gives:** `yfme send|find|list|get|paste|home|devices|pair|--json`

- [x] Through the running app if there is one. `yfme send -` reads a pipe; `yfme get` writes to a file or `-`.
- [x] `yfme home`: shows a QR in the terminal and the digits, then keeps everything. `--dir`, `--limit`. `docs/home.md` shows how to start it with the machine on Linux (a
      systemd unit), Windows (task scheduler) and macOS (launchd), and says how to run an own relay with the iroh project's `iroh-relay`.

**Tests:** `echo hi | yfme send -` then `yfme find hi --json`; exit codes; `home` pairs with a node and gets everything; it stops cleanly on Ctrl C.

### [x] L6: Phones in the background

**Files:** `lib/system/background.dart`, `android/…/{MainActivity,YfmeService}.kt`, `ios/Runner/`
**Needs:** L4
- [x] Android: a foreground service of type `connectedDevice` with a quiet notification that says what it does and has "Stop". It starts with the phone if "Keep up in the background" is on. It holds no
      wake lock while nothing moves. If it is off: catch up with `workmanager` every 15 minutes, and when opened.
- [x] iPhone: `pause` when it goes to the back, finishing the piece on its way; `resume` with new connections when it comes back; a refresh task for what the system allows. Nothing promises more than that.
- [x] Easy-to-miss 12, and mobile data limits from Settings.

**Tests:** `pause` and `resume` 100 times while a file moves: nothing sent twice, nothing lost. Battery: with nothing to do, at most 4 messages a minute to each device.
**Done when:** checks for a real phone are in `device-tests.md`: a night in the background, between home Wi-Fi and mobile data, through a relay.

---

## A: everything that arrives

### [x] A1: Drop, paste and share

**Files:** `lib/chat/`, `lib/thing/share/`, `lib/system/share_in.dart`, `android/…/ShareActivity.kt`, `ios/ShareExtension/`, `lib/app/windows.dart`
**Needs:** L4, S2
**Gives:** `ShareIn.take(items) → Drop`, used by every way in

- [x] Paste (text, pictures, files), drag onto the window with folders, camera, pickers, "Send to yfme" on right-click (Windows registry, macOS service, a script for
      Nautilus and Dolphin). Several at once with one note.
- [x] Android: `ShareActivity` for one, several and `PROCESS_TEXT`. It copies streams in 1 MB blocks in the core, not in memory, and keeps the address readable until done.
- [x] iPhone: the share sheet writes into the app group's `Inbox`, then the app takes it. How the group is found is in `findings.md`. It uses under 60 MB of memory whatever the size.
- [x] A shared link shows Share at once; the title and picture fill in when known. "Keep it" works before that.

**Tests:** each kind of share gives the right `Drop`; easy-to-miss 8 with a 6 GB sparse file and a memory limit; text with a link in the middle; closing Share keeps nothing.

### [x] A2: Reels, videos and posts

**Files:** `rust/saver/`, `python/`, `lib/saver/`, `lib/more/sites/`
**Needs:** A1. Start from `reference/saver`.
**Gives:** `Saver.save(thing, url) → Saved`, `SignIns`

- [x] Everything under "Saving from links". Groups for posts with several. "Try again", and trying on a computer.
- [x] Settings: best size, 1080p, 720p, sound only for songs. Captions, creator, sound name, date, original link are kept.
- [x] Sites: sign in, sign out, state. Updating the saver, with going back if the new one does not start.
- [x] CI: the saver's own tests, and `e2e_sites.py` against real public links once a day, not on each commit.

**Tests:** recorded answers for a reel, a carousel, a song, a private post, a removed post, a very long title (easy-to-miss 9); a stop at 50% goes on; cookies are never in the log, the ops or a backup;
a wheel with a wrong hash is refused.
**Done when:** on each computer system in CI a public video is saved with sound and plays.

### [x] A3: Pages

**Files:** `rust/core/src/page.rs`, `lib/ui/page_blocks.dart`
**Needs:** A1
- [x] Article, pictures (at most 60, each at most 10 MB), reading time, marks and notes next to paragraphs, open live page. Pages without an article keep title, picture and text.
**Tests:** 12 saved pages of different kinds give the expected blocks; easy-to-miss 9; scripts, forms and `javascript:` links are gone; a page of 40 MB is stopped; other alphabets and right-to-left.

### [x] A4: The clipboard on computers

**Files:** `rust/core/src/clip/`, `lib/desk/picker/`, `lib/system/`
**Needs:** L4, S12
**Gives:** `Clip::{watch, put, paste_in_front}`

- [x] Text, styled text, pictures, files, colours, links. History with days to keep, pins, ignored apps, secrets skipped as listed in the architecture.
- [x] The picker: opens in under 150 ms over full-screen windows, on the screen with the pointer, and gives the keys back to the app it came from. Paste, plain, several in order.
- [x] Shortcuts, changeable, with a message if another app has the key. macOS permission with a button to the right settings page. Wayland as in the spec.

**Tests:** easy-to-miss 6 with three nodes and 1,000 copies; easy-to-miss 7 for each mark; the newest copy wins; a picture stays the same pixels; order of several pastes.
On CI machines: a real copy in one process is seen, and pasted text arrives in a real text field, on Windows, macOS and X11.

### [x] A5: The clipboard on phones, and Android's extras

**Files:** `lib/system/{clipboard_phone,keyboard}.dart`, `android/…/{ClipActivity,YfmeKeyboard,Bubble,PasteTile,CodesReceiver}.kt`, `ios/KeyboardExtension/`, `lib/more/{clipboard,extras}/`
**Needs:** A4, L6
- [x] Android: tile, bubble and notification open an invisible activity for a moment, which may read. The keyboard reads while in use. Copies from elsewhere go onto the clipboard.
- [x] Both keyboards as in the picture, light and dark, showing the last 50 copies from a small file written for them, never hidden ones. They keep nothing typed.
- [x] iPhone: the system's own paste button when yfme opens, so that no question pops up.
- [x] Codes: `RECEIVE_SMS`, asked for with its reason. Finds 4 to 8 digits near words like "code" in 12 languages, puts them on the computer's clipboard, and removes them after a minute there and an hour in the chat.
**Tests:** 40 real-looking messages: codes found, prices and phone numbers not; the keyboard's file never holds a hidden thing or a secret; the bubble goes away when switched off.

### [x] A6: Made here: voice, scan, drawing, recording, place, contact

**Files:** `lib/thing/{voice,scan,draw}/`, `lib/system/places.dart`, `rust/core/src/image_tools.rs`
**Needs:** S5, W1
**Gives:** `find_paper(&Image) -> Option<[Point; 4]>`, `straighten(..)`, `clean(.., Look)`

- [x] Voice with the screen off and through a call coming in; long recordings are written as they go. Drawings keep their lines, so they can be changed later, with a picture beside them.
- [x] Scan: edges by the strongest four lines, steady for 0.6 s takes it, corners can be dragged, pages into a PDF with invisible words from W1.
- [x] Screen recording: Android `MediaProjection`; macOS `screencapture -v`; Windows `ffmpeg` with `gdigrab`; X11 `x11grab`; Wayland opens the system's recorder. It shows while it records, with Stop. iPhone as in the spec.
- [x] Screenshot to yfme (Ctrl Shift S) with an area picked by dragging. Place with a name. Contact as a card.
**Tests:** paper found in 20 drawn scenes within 2% of the edges, none in 5 without paper; a recording cut off by a crash still opens; words in the PDF are selectable.

### [x] A7: Folders that send themselves

**Files:** `rust/core/src/watch.rs`, `lib/system/camera_roll.dart`, `lib/more/rules/`
**Needs:** A1
- [x] Computers: watched folders, waiting until a file stops growing, leaving out `.part`, `.crdownload`, `~$` and the like. "Changes go to" keeps older versions. Phones: new photos and videos, albums to pick, one time each, also when started late.
**Tests:** a file written slowly comes once; renamed: once; 5,000 files at once; a folder yfme itself writes into cannot be watched; photos deleted on the phone stay in the chat.

---

## W: words, and finding

### [x] W1: Words in pictures and PDFs

**Files:** `rust/core/src/jobs/{mod,words}.rs`, `lib/system/words_*.dart`, small system code for iOS, macOS and Windows
**Needs:** L4. Start from `reference/smart`.
**Gives:** `Jobs::{add, on, state}`, `words::read(&Image) -> Vec<Line { text, box }>`

- [x] The job rules in the architecture: once per thing, taken over, asking another device, low priority. Turning by 90° if little is found. PDFs page by page.
**Tests:** a drawn receipt, a dark screenshot, one turned sideways, an empty wall (no words); two nodes: read once; a phone asks the Home device; stopped in the middle and taken over.

### [x] W2: Words that are said

**Files:** `rust/core/src/jobs/{speech,models}.rs`
**Needs:** W1
**Gives:** `speech::hear(&Path) -> Vec<Said { ms, text }>`, `Models::{size, get, check, remove}`
- [x] Models: size first, resumable, checked, removable. The language is found by itself. Silence and music give nothing: drop a part whose no-speech score is above 0.6, and one line repeated 3 times.
**Tests:** a recorded sentence gives its words within 300 ms of their times; 10 seconds of silence and of a tone give nothing; a broken download is refused and starts again.

### [x] W3: Times and facts

**Files:** `rust/core/src/{time,facts,sums}.rs`
**Needs:** F2
**Gives:**

```rust
pub fn when(text: &str, now: DateTime, zone: Zone, lang: Lang) -> Option<When { at, every, text_without, sure }>;
pub fn facts(text: &str, now: DateTime) -> Vec<Fact>;
pub fn sum(text: &str) -> Option<Answer>;
```

- [x] `when`: "tomorrow at half nine", "in 20 minutes", "next Friday", "every weekday at 7", "12.03.", "3/12" by the device's region. English, German, Spanish, French, Portuguese, Italian, Hindi in Latin and its own letters. Unsure: shows what it took.
- [x] `facts`: receipts (shop, date, total, warranty), tickets (train, seat, time), ingredients (an amount, a unit, a thing), steps, codes, places. Reads `2,40` and `2.40`.
- [x] `sum`: brackets, percent, units, currencies with the rates of the day.
**Tests:** a table of 200 phrases for `when`, with easy-to-miss 10; 30 receipts and tickets; "18% of 129" is 23.22; `1/0` gives no answer; plain text gives no facts.

### [x] W4: Find

**Files:** `rust/core/src/query.rs`, `lib/find/search/`
**Needs:** W1, W2, W3, S4
**Gives:** `find(text, q) -> Found`
- [x] Words first, with why and where: field, text before and after, time in a video. Plain sentences become filters, shown as chips. Searches are remembered here only, and can be cleared.
**Tests:** searching for "tomato" as in `prototype/screens/Search.png` gives the five rows in that order on the FakeCore story in a real log; "pdf from last week"; "things I never opened"; quotes, stars and brackets never fail; hidden things never come.

### [x] W5: Meaning and pictures

**Files:** `rust/core/src/jobs/{meaning,picture}.rs`, `tool/measure.dart`
**Needs:** W4. Start from `reference/smart`.
- [x] Vectors, made in the background, 8 bits, compared in one pass. "Means the same" and "Might fit too" by the rule in the architecture. The same models give "Put new recipes here" for a collection: near the middle of what is in it, shown as a suggestion until 3 were accepted.
**Tests:** 60 things and 40 searches in a file: the right one is first in at least 32, and nothing is shown for 10 searches that fit nothing; 100,000 vectors in under 100 ms; without the model, search works as before.

---

## S: screens

**For every screen:** it is its picture in `prototype/screens/`, with the same words. Read its source for sizes. Use kit parts. Build it on `FakeCore` with loading, empty, full and
error states. Test: `shoot` in light and dark (or dark only, as `design.md` says), 320 wide, 1.6 text size, every control has a label and does its command. Compare the pictures side by side.

### [x] S1: Shared parts
**Files:** `lib/ui/`
**Gives:** every part listed under "Parts yfme adds" in `design.md`
**Tests:** `ThingCard` for each kind and state (here, coming, not here, failed); `ThingList` with 100,000 things scrolls and builds only what is seen; "Show yesterday".

### [x] S2: Main, First, Chat, Kinds
**Files:** `lib/chat/`
**Tests:** Main shows until set up; First's cards go when done; writing and Enter drops at once and stays in view; scrolling up loads without a jump; ticking a list line in the chat.

### [x] S3: Drop, Hold, Menu
**Files:** `lib/chat/`
**Tests:** every tile opens its way in; "Send it to", "Hide it" and "Remove it after a day" are in the `Drop`; picking several things and acting on all; what cannot be done with a kind is not shown.

### [x] S4: Search, Library, Collections, Collection, Days
**Files:** `lib/find/`
**Tests:** results change while typing without flicker; tapping "said at 0:06" opens there; five library tabs; a week that starts on Sunday or Monday by region; March 2026 as in the picture.

### [x] S5: Share, Reel, Photo, Link, Voice, Note, File
**Files:** `lib/thing/`
**Tests:** Share is ready under a second with a slow core; the reel's words follow the time and jump; words on the photo sit on their places after zoom; the note's editor: lists, ticks, undo, two devices at once; File with 1,204 files.

### [x] S6: Edit and Scan
**Files:** `lib/thing/{edit,scan}/`
**Tests:** each tool changes only its own part; sizes shown are those the tool gives; dragging corners; leaving with changes asks once.

### [x] S7: Clipboard, Keyboard, Extras
**Files:** `lib/more/{clipboard,extras}/`, the two keyboards' views
**Tests:** filters, pins, several in order; Extras shows only this system's tab on a real phone; each switch says what is missing when it cannot be turned on.

### [x] S8: Remember, Remind
**Files:** `lib/more/{remember,remind}/`
**Tests:** the time below follows typing within 50 ms; every chip; ticking moves a thing to done; the empty page.

### [x] S9: Pair, Devices, Device, Transfers, Storage
**Files:** `lib/more/`
**Tests:** a wrong, an old and a foreign code each say so; three wrong ones; camera refused opens Type code; numbers add up on Storage; removing a device asks once and names it.

### [x] S10: Friend, Rules, Hidden, History, Sites, Backup, Settings
**Files:** `lib/more/`
**Tests:** a rule's sentence reads right for each `when` and `then`; Hidden shows nothing before unlocking, also in the app switcher; every setting is kept after a restart; About lists every licence and "Where it connects".

### [x] S11: Computer frame, PCPair, PCChat, PCLibrary, PCDrop, Tablet
**Files:** `lib/desk/`
**Tests:** sidebar counts; everything by keyboard with visible focus; Ctrl K; dragging in shows PCDrop and Esc leaves it; from 860 to 1920 wide nothing jumps; the pen draws with pressure and the palm does not.

### [x] S12: PCPopup, PCPicker, tray
**Files:** `lib/desk/{popup,picker,tray}/`, `lib/app/windows.dart`
**Tests:** the small windows share the one core; Esc closes; closing the main window keeps the tray with one hint; Quit ends everything, and says so if something is still moving.

### [x] S13: PCDevices, PCRules, PCRemember, PCSettings
**Files:** `lib/desk/`, wide layouts in `lib/more/`
**Tests:** changing a shortcut by pressing it, a key already taken; moving the folder of files and going on after a stop; the Home device text and its QR.

---

## R: remember

### [x] R1: Reminders
**Files:** `rust/core/src/remind.rs`, `lib/system/notify.dart`
**Needs:** W3, S8
**Gives:** `remind::next(&Remind, now) -> Option<DateTime>`, `Notify.plan(list)`
- [x] Every device plans its own notifications, so they ring without a connection. The device used last (`using`) rings at the time, the others after 60 seconds unless `remind_done` came. iPhone allows 64 planned ones: plan the
      next 50, and again when opened. Android 12 and later: exact times need a permission; without it say "may ring some minutes late".
- [x] Snooze, repeats, "waits until you sit down at Desk PC": first key or pointer after 5 minutes of rest.
**Tests:** easy-to-miss 10; done on one is quiet on all; a repeat after a missed week rings once; the 31st in short months.

### [x] R2: Places
**Files:** `lib/system/places.dart`, `android/…/Places.kt`, `ios/Runner/Places.swift`, `lib/more/remind/`
- [x] Android `addProximityAlert`, iOS region monitoring (20 at most: the nearest 20). Places have names, picked on the map, by "Here", or from a dropped place. An unknown name ("the market") asks once where that is. Positions are used on this device and kept nowhere else.
- [x] The map: `flutter_map` with OpenStreetMap's own pictures, its credit shown, and pictures kept for offline.
**Tests:** near and leaving with made-up positions; the 21st place; permission taken away says so.

### [x] R3: To do, for later, old things
**Files:** `lib/more/remember/`, `rust/core/src/remind.rs`
- [x] To-dos from ticked lists and from reminders without a time. "For later" stays closed until its day. One old thing a day: from this day in other years, or never opened, or pinned long ago; never something hidden or let go.
**Tests:** a note for 1 January does not show its text before, not in search either; the same old thing does not come back for 60 days.

---

## T: doing things

### [x] T1: Pictures and PDFs
**Files:** `rust/core/src/{image_tools,pdf_tools}.rs`, `lib/thing/edit/`
**Gives:** `edit_image(root, steps) -> Got`, `edit_pdf(root, steps) -> Got`
- [x] Crop, turn, straighten, blur, draw, shrink, change type (JPEG, PNG, WebP, GIF; HEIC in where the system or `ffmpeg` reads it). PDFs: sign, draw, order, remove, join, to pictures, pictures to PDF. The result is a new thing or a new version. Location is taken out of pictures sent to a friend.
**Tests:** turning keeps what the camera's own turn mark says; blurred parts are gone from the file; a signed PDF opens in PDFium with the same number of pages; a locked PDF says so.

### [x] T2: Videos
**Files:** `lib/system/video_tools.dart`
**Gives:** `VideoTools.{trim, shrink, gif, sound}` with progress and stop
- [x] Android, iOS, macOS: `pro_video_editor`. Windows, Linux: `ffmpeg` as its own program with arguments as a list, never through a shell. Trim without re-encoding when the cut is on a key picture. The size shown is worked out from the bit rate.
**Tests:** a 5-second test video on each CI system: length within 0.1 s, sound in step, real size within 15% of the one shown; stopping leaves no file; a name with quotes and spaces.

### [x] T3: Translate
**Files:** `rust/core/src/jobs/translate.rs`, `lib/thing/`
**Needs:** W2. Start from `reference/smart`.
- [x] Languages: German, Spanish, French, Italian, Portuguese, Hindi, Russian, Chinese, Japanese and Arabic to and from English where `opus-mt` has the pair, two steps for the others. A pair that is missing or bad is not listed. For notes, pages, words in pictures and what is said.
**Tests:** two sentences give two; an empty line stays; the ten test sentences for each language keep their numbers and names; nothing connects while it works.

### [x] T4: Send to a friend
**Files:** `rust/core/src/gift.rs`, `site/`, `lib/more/friend/`
**Gives:** `Gift::{start_near, start_far, stop}`
- [x] Near: `axum` on the local network, a random 128-bit path, one page in yfme's look, one file with ranges or a folder as a zip made while sending (no compression, over 4 GB works), progress on both sides, stops with the screen. The page says who on this Wi-Fi could get it.
- [x] Far: `https://qa-p1.github.io/yfme/#g=<data>` with id, relay and a secret; ALPN `yfme/1/gift`; only that thing, once, for a day. Without yfme the page offers the download and "Open it again after installing".
**Tests:** a wrong path gets 404 with nothing in it; the zip of a 5 GB folder opens; after `stop` nothing is served; a far guest can ask for nothing else, tried with every question.

### [x] T5: Rules
**Files:** `rust/core/src/rules.rs`
**Gives:** `rules::on_arrival(&Thing) -> Vec<Act>`
- [x] `when`: kind, from device, name has, larger than, in collection, from a site, has a fact. `then`: put in a folder on a device, collection, tag, pin, remove after a time unless pinned, send a smaller copy, print, remind, run a plugin.
- [x] One device runs it: the one it names, else the one where the thing arrived. Runs once per thing. A rule never sets off a rule. "Try it" shows what it would do to the last 50 things.
**Tests:** each `when` and `then`; two devices at once: once; a target folder that is gone says so; a name that is taken gets a number.

### [x] T6: Plugins
**Files:** `rust/core/src/plugins/`, `docs/plugins.md`, `examples/plugins/`
**Gives:** a folder with `plugin.json` (`id, name, version, icon, permissions[], main`) and one Lua file run by `mlua`
- [x] A plugin can add buttons to Hold, `then` steps to rules, and take a thing and give back one. No files, programs or network except what `permissions` names and the person allowed. 200 ms and 64 MB for a call. Added from a folder or a zip; no store.
- [x] Two examples: print, and Notion export with the person's own key, kept in the system's safe storage.
**Tests:** an endless loop is stopped; reading a file without permission fails; a new permission asks again; removing one leaves nothing behind.

---

## P: private and safe

### [x] P1: Lock and hidden
**Files:** `rust/core/src/seal.rs`, `lib/system/unlock.dart`, `lib/more/hidden/`
**Gives:** `Seal::{open(pin|key), close, seal, unseal}`
- [x] Everything under "Privacy on the disk". Hiding a thing blanks its plain ops and writes them sealed, on every device. Lock all of yfme, blur in the switcher (`FLAG_SECURE` on Android), locking after a time.
**Tests:** easy-to-miss 11: after hiding, a search of every file in the data folder for its words and name finds nothing; 5 wrong PINs wait; a device that joins gets it sealed; Share and the keyboard while locked.

### [x] P2: Removed, versions, going by itself
**Files:** `rust/core/src/versions.rs`, `lib/more/history/`
- [x] 30 days, days left, bring back, empty now. `until`. Older versions of notes and of watched files, comparing two notes line by line. Blanking as in the architecture.
**Tests:** easy-to-miss 5 with a clock moved a year; pinned things stay when a rule removes; two devices, one brings back while the other empties: the later wins; blanking makes the file on disk smaller (`incremental_vacuum`).

### [x] P3: Backup and recovery
**Files:** `rust/core/src/backup.rs`, `lib/more/backup/`
**Gives:** `Backup::{make, check, open_with_password, open_with_words, restore}`
- [x] As in the architecture. Every night on the device that has the disk; "Backed up yesterday"; a note after 14 days without one. Restoring gives the new device its own key and puts the others on the list as "remove or keep".
**Tests:** stopped at 100 random moments: the last good backup opens; a flipped byte is found and named; a wrong password; words with a typing mistake name the wrong word; restoring 10,000 things gives the same picture of the log.

### [x] P4: Bring in, take out
**Files:** `rust/core/src/{bring,take_out}.rs`
- [x] WhatsApp exports (zip and folder, both date orders, "omitted" media), Telegram's JSON export, bookmarks HTML, any folder. Dates kept, twice brought in is once here, undo the whole import.
- [x] Take out: `2026-03/…`, notes as `.md`, `things.json`, `index.html` with search that works from the disk. Hidden things only after unlocking, and it asks.
**Tests:** small made-up exports of each kind, in 3 languages; importing twice; taking out and bringing the folder in again gives the same things.

---

## V: speaking to it, and more to keep

### [x] V1: More to keep

**Files:** `lib/chat/new_ways.dart`, `lib/chat/said_amounts.dart`, `lib/chat/diary.dart`, `lib/ui/bar_code.dart`, `lib/thing/note/shop_card.dart`

- [x] Under the plus and with an @: a timer, a birthday, a diary, spending, a secret, a shop card, the parked car. They are made of the kinds that are there already, so every device and an older chat can show them.
- [x] The bars of a shop card are drawn by yfme: EAN-13, UPC-A, EAN-8 and Code 128, else a QR code.

**Tests:** `test/chat/new_ways_test.dart`, `test/chat/said_amounts_test.dart`, `test/ui/bar_code_test.dart`; the amounts and times in words; a cancelled PIN keeps nothing open.

### [x] V2: Hear a short command

**Files:** `rust/core/src/jobs/speech.rs`, `rust/core/tests/models.rs`, `tool/say_commands.sh`, `.github/workflows/models.yml`

- [x] The question `hear` takes the language and a hint. A short command is heard in less than half the time, once, and never out of an empty room.

**Tests:** `commands_are_heard_soon` with the real model and 20 spoken commands; a hiss gives nothing; units for what goes round in a circle.

### [x] V3: The mic does what it is told

**Files:** `lib/chat/{hush,listen,spoken,spoken_do,box,at_strip}.dart`, `lib/ui/drop_box.dart`

- [x] As under "The mic" in the spec. Holding records a voice note as before, and the plus has Voice.

**Tests:** `test/chat/{hush,spoken,speak}_test.dart`: what each sentence means, sentences that only sound like commands, silence, no microphone, no model, the app out of sight.

### [x] V4: Times as they are said

**Files:** `rust/core/src/time.rs`, `rust/core/tests/{when.txt,odd.rs}`, `lib/chat/{new_ways,camera}.dart`, `lib/more/{later_sheet,remind}.dart`, `lib/core/fake/{ask,words}.dart`

- [x] "At six thirty", "in twenty-five minutes", "the first of April" and "the first of every month" are understood. Waking up is in the morning. A birthday on 29 February stays there.
- [x] A page that was closed meanwhile is not touched any more.

**Tests:** `rust/core/tests/when.txt`; `rust/core/tests/odd.rs`: nothing written or brought in stops yfme; `test/chat/new_ways_test.dart`.

### [x] V5: A chat outlives the app

**Files:** `rust/core/src/{copy,backup,files,keep}.rs`, `rust/core/tests/copy.rs`, `lib/system/outside.dart`, `lib/more/{phone_copy,backup,restore}.dart`, `lib/chat/{backup_note,welcome}.dart`, `android/app/src/main/kotlin/io/github/qap1/yfme/{Phone,Clip}.kt`, `ios/Runner/Phone.swift`, `integration_test/phone_test.dart`, `.github/phone_test.sh`

- [x] A phone keeps the chat and its files in a folder outside of the app, by itself, without a password.
- [x] A new yfme finds it, brings it back in place, and the copy goes on. A chat of before is never written over.
- [x] A computer keeps everything by itself while its disk has room.
- [x] One copy is said from the first day.

**Tests:** `rust/core/tests/{copy,asked}.rs`; `test/more/phone_copy_test.dart`; `integration_test/phone_test.dart` on an Android in CI, which deletes yfme in between.

---

## Z: finish and ship

### [x] Z1: When things go wrong

**Files:** `rust/core/tests/storm.rs`, `integration_test/`, fixes where needed
**Needs:** every other group

- [x] A test with 4 nodes for 60 seconds: drops, changes, removes, freeing, pairing, while links are cut, nodes are killed and one disk is full. Then all are quiet for a moment, and: the same chat on all, every file has a whole copy, nothing removed is back.
- [x] On the CI machines of each system: the app is killed while saving and while receiving, the clock is moved, the network goes away and comes back.
- [x] For real devices, in `device-tests.md`: sleep and wake, change of Wi-Fi, VPN on, phone storage full, permission taken away, 48 GB from phone to computer.

**Done when:** none of these needs a restart of the app or loses anything.

### [x] Z2: Speed and size

**Files:** `tool/measure.dart`, `docs/findings.md`

- [x] Measure every speed target of the spec with 100,000 made-up things on the CI machines, and write the numbers down. Real phones go into `device-tests.md`.
- [x] With nothing to do, the app uses under 1% of a processor core and does not draw. Memory for the chat stays under 300 MB on a phone.
- [x] Anything over its target gets a fix, or an entry in `findings.md` with the cause.

### [ ] Z3: Packages and the page

**Files:** `.github/workflows/build.yml`, `windows/installer.iss`, `packaging/`, `site/`, `README.md`, `CHANGELOG.md`

- [ ] A tag `v1.0.0` builds everything and makes a draft release with `SHA256SUMS.txt`.
- [x] Windows installer: right-click entry, starts with Windows if chosen, `yfme` on the command line, and removes all of it when uninstalled, but never the person's things without asking. Linux: AppImage, `.deb` and `.tar.gz`. macOS: dmg. The `yfme` program alone for Linux on Intel and ARM, for a Home device.
- [x] An `altstore.json` source for sideloading tools, made from the release.
- [x] `site/index.html`: the wordmark, one sentence, the right download for the visitor's system. For `#p=` "Already have yfme? Open it and scan from there", for `#g=` the friend's page. It loads nothing from other websites and never sends the part after `#`.
- [x] Smoke test in CI: each desktop build starts, opens its first page, drops a text, finds it, and saves a public video.
- [x] `CHANGELOG.md` and the release text say what yfme does in plain words, how to install it on each system, and under "Not tried on a real device" everything
      in `docs/device-tests.md` that is still open.

**Done when:** the draft release `v1.0.0` exists with every file attached, `test.yml` and `build.yml` are green on that commit, and every picture in
`prototype/screens/` is a working page in the app.
