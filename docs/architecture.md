# yfme: how it is built

How yfme is built: its parts, its data, the link and the jobs.

## The shape

```
        EVERY DEVICE                                        ANOTHER DEVICE
┌──────────────────────────────────┐              ┌──────────────────────────────┐
│ Flutter app                      │              │ the same app,                │
│  screens → CoreApi (Dart)        │              │ or `yfme home`: the core     │
│      │ JSON through `bridge`     │              │ without a window             │
│ ┌────┴─────────────────────────┐ │  encrypted   │                              │
│ │ `core` (Rust), one per device│ │  link (iroh) │                              │
│ │  log: every change ever made │◄┼─────────────►│ log                          │
│ │  files: pieces, checked      │◄┼─────────────►│ files                        │
│ │  jobs: read, hear, understand│ │ straight, or │                              │
│ │  clipboard, rules, reminders │ │ sealed relay │                              │
│ └────┬─────────────────────────┘ │              └──────────────────────────────┘
│      │ one JSON object per line  │
│  saver (Python, yt-dlp)          │
└──────────────────────────────────┘
```

- **Flutter** draws every screen on every device and does what only the system's own code can: share sheet, camera,
  notifications, keyboard, widgets.
- **`core`** (Rust library) holds the chat, the files, syncing, search and jobs. It runs inside the app on all five
  systems, through `bridge`. There is one core per process: `start` called again gives the running one, so the
  window, the small windows and the background task share it.
- **`yfme`** (Rust program, `rust/cli`) is the command line and the Home device without a window. It uses the
  same `core`.
- **`saver`** gets the real video behind a link. It is the yf series' own, finished code in `reference/saver`.
- **No server.** Each device has the whole log. Any device can bring any other up to date.

**One process per folder.** `core.lock` in the data folder is held while a core runs. A second app start shows
the first window. The command line talks to the running app over a local socket (`interprocess`: named pipe on Windows,
Unix socket elsewhere, readable by the owner only).

## Fixed choices

- **Flutter / Dart**: 3.50.3 / 3.14.
- **Rust**: stable, 1.97 or later, edition 2021.
- **App id**: `io.github.qap1.yfme`.
- **Lowest systems**: Android 7 (24), iOS 15, Windows 10 22H2, macOS 13, Ubuntu 22.04 or like it.
- **Licence**: MIT.

**Dart packages** (these resolve together and build together on Linux): `flutter_riverpod ^3.5.0`, `go_router ^18.2.1`,
`flutter_rust_bridge 2.13.0`, `material_ui ^1.14.0`, `yf_kit` from `packages/yf_kit`, `path_provider ^2.1.7`,
`path ^1.9.1`, `uuid ^4.7.0`, `mobile_scanner ^7.5.1`, `qr_flutter ^4.1.0`, `bonsoir ^7.1.5`,
`flutter_secure_storage ^11.2.0`, `local_auth ^3.0.4`, `permission_handler ^13.1.1`, `app_settings ^9.1.0`,
`flutter_foreground_task ^11.0.3`, `workmanager ^0.10.10`, `flutter_local_notifications ^23.2.0`, `timezone ^0.11.2`,
`geolocator ^14.2.0`, `flutter_map ^8.4.0`, `latlong2 ^0.10.1`, `home_widget ^0.11.0`, `quick_actions ^1.1.1`,
`app_links ^7.2.2`, `url_launcher ^6.3.3`, `share_plus ^13.3.1`, `file_picker ^13.6.3`, `photo_manager ^3.12.0`,
`flutter_contacts ^2.6.4`, `camera ^0.12.2`, `record ^7.2.0`, `gal ^3.0.2`, `open_filex ^5.0.0`,
`media_kit ^1.2.6`, `media_kit_video ^2.0.1`, `media_kit_libs_video ^1.0.7`, `pdfrx ^3.8.2`,
`pro_video_editor ^2.65.0`, `perfect_freehand ^2.5.2+1`, `flutter_inappwebview ^6.1.5`, `serious_python ^6.1.4`,
`desktop_drop ^0.8.4`, `desktop_multi_window ^0.3.1`, `window_manager ^0.7.2`, `tray_manager ^0.9.2`,
`launch_at_startup ^0.6.0`, `wakelock_plus ^1.8.0`, `battery_plus ^7.1.2`, `connectivity_plus ^7.3.1`,
`package_info_plus ^10.2.2`, `device_info_plus ^13.3.0`.

Not used, and why: `super_clipboard` and `super_drag_and_drop` only resolve to very old versions beside the others.
Google's ML Kit packages report usage to Google, which rule 3 forbids. `mobile_scanner` brings one of them, so its sender
(`TransportBackendDiscovery`) is taken out in `AndroidManifest.xml`, and the Android build fails when it comes back.

**Rust, core:** `iroh 1.7`, `tokio 1`, `rusqlite 0.44` (features `bundled`, `fallible_uint`), `blake3 1.8`, `spake2 0.4`,
`rand 0.9`, `serde 1`, `serde_json 1`, `thiserror 2`, `log 0.4`, `chacha20poly1305 0.11`, `argon2 0.6`, `bip39 2`,
`axum 0.8`, `zip 9` (no default features, `deflate`), `image 0.25`, `dom_smoothie 0.20`, `ocrs 0.14`, `rten 0.28`,
`rten-tensor 0.28`, `tokenizers 0.23` (no default features, `onig`), `whisper-rs 0.16`, `symphonia 0.5` (all formats), `lopdf 0.48`, `mlua 0.12` (`lua54`, `vendored`).
**Computers only:** `mdns-sd 0.23`, `clipboard-rs 0.3`, `arboard 3.7` (`wayland-data-control`), `notify 9`, `global-hotkey 0.11`,
`enigo 0.6`, `xcap 0.11`, `interprocess 2`, `clap 4`. **Saver:** as in `reference/saver/rust/Cargo.toml`. **Bridge:** core and
`flutter_rust_bridge =2.13.0`.

**Beside the app on Windows and Linux:** an LGPL build of `ffmpeg` (never a GPL one), run as its own program for editing
videos. Its licence is shown in About. Phones and macOS use the system through `pro_video_editor`.

## Folders

```
lib/
  main.dart
  app/         run.dart and boot.dart (the start; picks RealCore or FakeCore), app.dart, router.dart, services.dart (what runs beside
               the pages), events.dart (what an event of the core does), ways_in.dart (links, shared things, a second start),
               in_background.dart, lock.dart, ring_page.dart, pictures.dart, binding.dart, desk_shell.dart, windows.dart
  core/        core_api.dart, models.dart, commands.dart, json.dart, live.dart (lists that read again), clock.dart, ticks.dart,
               real_core.dart, fake_core.dart and fake/ (the story of the prototype), failure.dart, log.dart
  saver/       saver.dart, engine.dart, extractor.dart, resolver.dart, options.dart, models.dart, sign_ins.dart, ffmpeg.dart, updates.dart
  system/      what only the system can do, one file for each: share_in, share_out, camera_roll, albums, notify, bell, places, around
               (battery and network), background, nearby (Bonjour on phones), unlock, paste, scanner, paper_camera, camera_box,
               recorder, screen_recorder, screenshot, sound, film and films_* (players and editors of video), gif, pdf_book,
               small_pictures, plain_picture (HEIC and AVIF for the core), words_reader and
               words_asked (the system's own reader of words), look_at (the saver's look at a link), site_keeper, links, open_file, pick, folders, computer, windows …
  ui/          parts shared by screens, listed in design.md
  chat/        Main, First, Chat, Kinds, Drop, Hold, Menu
  thing/       Share, Reel, Photo, Link, Voice, Note, File, Edit, Scan, and the drawing beside Tablet
  find/        Search, Library, Collections, Collection, Days
  more/        Clipboard, Remember, Remind, Transfers, Devices, Device, Pair, Storage, Friend, Rules, Hidden, History,
               Settings, Sites, Backup, Restore, Bring in, Take out, Extras, Plugins, Watched, Twice, Coming, Command line, About
  desk/        the computer frame, PCPopup, PCPicker, PCDrop, PCShot, tray, the tablet's drawing, and wide layouts
packages/yf_kit/        the look. Never edited here
rust/
  Cargo.toml            workspace: core, bridge, saver, cli
  core/src/             lib.rs log.rs thing.rs query.rs files.rs folder.rs keep.rs moves.rs node.rs pair.rs near.rs lock.rs hidden.rs
                        engine.rs commands.rs
                        serve.rs seal.rs settings.rs time.rs facts.rs sums.rs remind.rs rules.rs versions.rs
                        backup.rs bring.rs take_out.rs page.rs gift.rs web.rs image_tools.rs pdf_tools.rs
                        tools.rs (what `ask` and `run` need beside the chat)  local.rs (the socket)
                        clip/ (mod system)  jobs/ (mod words speech meaning translate models; `meaning` also has pictures)
                        plugins/ watch.rs api.rs
  bridge/src/           api.rs
  saver/                reference/saver/rust, as a library
  cli/src/              main.rs home.rs
python/                 reference/saver/python
rust_builder/           cargokit glue that builds `bridge` for all five systems
android/app/src/main/kotlin/…/   MainActivity, ShareActivity, ClipActivity, YfmeKeyboard, Bubble, PasteTile, CodesReceiver, Places
ios/                    Runner, ShareExtension, KeyboardExtension, WidgetExtension
site/                   one page on GitHub Pages: download links, opened by a QR or a friend's link
test/                   mirrors lib/; test/support/shots.dart makes screen pictures. test/fixtures/real holds what the real core
                        answered, written by rust/core/tests/answers.rs, read by test/core/real_answers_test.dart
integration_test/       the whole app with the real core
tool/                   check_imports.dart, fetch_tools.dart (ffmpeg, words models), measure.dart
assets/models/          text-detection.onnx, text-recognition.onnx (12 MB together), with LICENSE.md
```

**Who may import whom:** `chat`, `thing`, `find`, `more`, `desk` use `ui`, `core`, `saver` and `system`, and never each
other; they reach each other by route. `ui` uses `core/models.dart` only. `core` uses no screen.
`tool/check_imports.dart` checks this in CI.

---

## The log

Every change is on the disk before it is answered (`synchronous=FULL`): a number that another device has seen may never be given twice.

`reference/core/src/log.rs` is the start of it. Everything a person does is an **op**: device, number, time, item,
field, value. An op sets one field of one item. Ops are never changed, only added.

- **Number** counts 1, 2, 3 for each device, so "what I have" is one number per device, and catching up is one question.
- **Time** (`hlc`) is milliseconds shifted left by 16 bits, always later than anything seen. The later op wins a field; the device
  id settles a tie. So every device ends with the same chat, whatever the order things arrive in.
- An op that leaves a gap is not taken; the next sync brings it in order.
- Values are JSON, at most 256 KB. Anything longer is a file.
- `things` is a table the core keeps from the fields for fast lists: `id, kind, at, by, to, hidden, removed, pinned, opened,
  size, url_host, name`. It can be thrown away and built again from the ops.

**Items**

- **A thing** (random id, 16 bytes, hex): its fields are listed below.
- `device:<id>`: `name`, `kind`, `home`, `keep`, `gone`, `clock` (minutes from UTC), `checked` (when it last read all its files again), `watches` (its watched folders, for the others), `wants/<what>`.
- `coll:<id>`: `name`, `color`, `icon`, `order`, `auto`, `keep_here/<device>`, `removed`.
- `rule:<id>`: `rule`, `on`, `ran`, `since` (older things are left alone), `problem`.
- `set:<name>`: `v`: settings shared by all devices. Settings of one device stay in `settings.json` there. `set:key_id` is no setting: the fingerprint of the chat's key, with which a key from the system's safe is checked.

`wants/<what>`, on unless it is `false`: `clip` (what is copied elsewhere comes to its clipboard), `photos` and `files` (these come by
themselves), `rings` (reminders ring there).

**Fields of a thing**

#### What it is and what it holds

- `kind`: `text link reel video photo file folder voice sound note list drawing scan contact place event code sum clip`.
- `at`: when it was dropped, milliseconds.
- `text`, `title`, `note`: what was written; the name; "why I kept this".
- `files`: `[{role, name, root, size, mime, w, h, ms, tree, count}]`; `role` is `main`, `thumb`, `sound`, `page`, `part`.
- `link`: `{url, host, creator, caption, sound, posted}`.
- `save`: `{state: wait, saving, done, failed; code}`.
- `contact`, `event`, `place`: what those kinds hold.
- `card`: of a `code` that is a shop card: `bars` or `qr`, how its page shows it.
- `diary`: of a `note`: the day it is about, `yyyy-mm-dd`. There is one for each day.
- `clip`, `app`, `colour`: of a `clip`: its kind (`text`, `link`, `code`, `colour`, `picture`, `files`), the app it came from, a colour.

#### What was found in it

- `read`: words found in pictures and pages, as text.
- `boxes`: file root of the places of those words.
- `said`: `[{ms, text}]`.
- `facts`: `[{f, v, ms?}]`: `date`, `total`, `shop`, `warranty`, `seat`, `code`, `ingredient`, `place`, `step`.
- `say/<n>`: a note beside paragraph or page `n`. Found by Find, and written by "Take everything out".
- `job/<name>`: who does that job, or that it is done. See Jobs.
- `fits`: the collection that the thing would go into ("Put new recipes here"), or `false` once the person said no. With `in/<collection>` beside it, it was taken.

#### Marks, place and time

- `quiet`, `signature`, `shopping`, `todo`: marks: rings nowhere; a kept signature; a shopping list; a list whose open lines stand in Remember.
- `rule`, `brought`, `roll`, `old_day`: the rule it is there by; the batch of an import; it came from the camera roll; its day before an import.
- `sealed`: a hidden thing: all other fields, sealed.
- `in/<collection>`, `tag/<tag>`: `true` or `null`. One field each, so two devices never undo each other.
- `pinned`, `starred`, `hidden`, `opened`, `to`, `until`: as named; `to` is a device; `until` is when it goes by itself.
- `removed`: when, or `null`.
- `tick/<line>`: for lists.
- `remind`: `{at?, every?, place?, on?, text}`; `remind_done`.
- `on/<device>`: `{files, bytes, all}`: how much of it that device holds. Written when it changes, at most once a minute.
- `ver/<hlc>`: an older version: `{text?, files?}`.

**Going for good.** 30 days after `removed`, or at `until`, each device blanks the values of all that thing's ops, its fields and
its search words, and removes its files. The numbers stay, so syncing still works, and a blanked op arriving again stays blank.
`ver/` fields follow the same 30 days, but the newest 20 versions of a thing stay.

**Tables beside `ops`, `fields` and `things`.** `heads` (newest number of each device), `arrived`, `marks` (what was done once: rules, reminders),
`roots` (which thing speaks of which file), `files`, `pieces`, `trees` (files inside folders), `fresh`, `wants` (what a person asked for),
`counted_on`, `peers`, `vectors`, `local`, `word_rows`. All but `ops` belong to this device.

**Search** is SQLite's FTS5 over `text`, `title`, `note`, `say/`, `read`, `said` and `caption`, without accents, from the start of
words. Hidden things are never put in it. Limits: `find` returns at most 200 at a time.

## Files

`reference/core/src/files.rs` is the start of it.

- The folder of the files holds `.yfme`. Without that mark, while the chat knows whole files in it, its disk is not plugged in: nothing is forgotten,
  nothing is written there, and `problem` is `no_disk`.
- An original that stays in its place and is gone from there is looked for again every minute (`was/<root>` in `local`).
- A folder that was copied for yfme, as from another app on a phone, is moved in whole (`How::Here`), where it went is written down first.
- While a file is taken in, it stands in the table `fresh` (`root, at, path`) until a thing speaks of it. So the sweep, which
  removes files that belong to nothing, leaves it alone, and a file moved right before a stop is found again at the next start.
- Once a week each device reads all its files again, a little at a time, and writes `checked`. A damaged piece is fetched again.
- A file is pieces of 4 MiB. Each piece has a BLAKE3 hash; the hash of the list of hashes is the file's **root**, its name everywhere.
- A piece is checked when it is sent and when it arrives, written at its place, flushed, and only then counted. So stopping at any
  moment loses at most the piece on its way.
- A file is fetched from all connected devices that have it, two pieces at a time from each, first pieces first when something plays.
- Received files are written as `<root>.part` and get their name when whole.
- Same root, same file: kept once.

**A folder** is a small JSON file: `{v:1, files:[{p, root, size, ms, x}]}` with `/` in paths. A folder thing's `files` has
its root with `tree: true`. Sending one file of it needs only that file's root. Names that a system refuses (`con`, `a:b`,
two names that differ only in case) are changed when written and kept in the list. Links that point outside the
folder are skipped and counted. A path with `..`, a drive or a leading `/` is refused.

**Where files are.** In the data folder under `files/<year>-<month>/<name>`, so a person can find them. Dropped on a computer:
up to 1 GB is copied (as a clone where the disk can, which takes no space); larger stays where it is, and the thing says so. If a file
that stayed was moved or changed, its pieces fail their check, and the thing says it and offers another device that has it.

**Who keeps what** (`keep.rs`). Each device has one: `small` (up to a size, 5 GB at first, and everything it made), `recent`
(30 days and what is pinned) or `all`, with a limit in bytes. Phones start with `small`, computers and a Home device with `all`. A device
with `small`, and a computer where nobody chose it (`auto`), fetches files over 50 MB by itself only while 5 GB stay free on its disk. "Keep all of it on
this phone" on a collection adds to it. What is not kept shows its thumbnail, which is always kept.

**Freeing space, without ever losing the last copy.** A device may let go of a file only like this:

1. It asks connected devices `keep_ask {root}`. While its question is open, it never says `yes` about that file itself: it answers `no` if its
   own id is lower, and else gives its own question up before it answers.
2. A device that has the whole file in its own folder, checked in the last 7 days or now, answers `yes`, and writes down that the asker counts on
   it. A file that stays where the person had it is never vouched for: they may move it.
3. With one `yes`, the asker writes its `on/<device>` as gone, then removes the file.
4. A device others count on may free the file only after a `yes` from someone else, like everyone.

No device connected: nothing is freed. This also holds for the limit: when it is reached, new files stay "not here", and it says so.

**Opening before it is here** (`serve.rs`). The core listens on `127.0.0.1` at a free port with a random token in the path:
`http://127.0.0.1:<port>/<token>/<root>/<name>`. It answers ranges, and waits for the pieces a range needs, asking for them first.
Players and the PDF view read from there, also for hidden files, which are only opened in memory.

## The link

`reference/core/src/node.rs` and `pair.rs` are the start of it. `iroh` gives an encrypted QUIC connection that proves the key
of the other side, finds a direct way through home routers where there is one, and uses a relay where not.

- **Identity.** A device is its key. Computers keep it in `device.key`, readable by the owner only; phones in
  `flutter_secure_storage`, handed to the core at start. That safe outlives a removal and, on an iPhone, yfme itself. So each new data folder adds random
  bytes of its own (`device.turn`), and what starts there is a new device.
- **The chat's key.** 32 random bytes made with the first device and given in `welcome`. It seals hidden things and the backup's
  own copy of the log. It never leaves the devices except inside a backup.
- **Ways.** Away from home off: `presets::Minimal`, no relay, no lookup, local network only. On: `presets::N0`, which uses the iroh project's public
  relays and address service. Own relay: `RelayMode::custom` with its address, and address lookup through the local network and
  addresses already known only.
- **Nearby.** Each device announces `_yfme._udp` with `h` (first 16 hex characters of BLAKE3 of its id), and, only while its pairing page is open,
  `p=1`, `id`, `name`, `kind`. Computers use `mdns-sd`. Phones use `bonsoir`, because an iPhone app needs Apple's
  permission for anything else, and hand what they find to the core with `near`. Found and last known addresses go into iroh's
  `MemoryLookup`.
- **Trust.** Only ids with `device:<id>.name` and without `gone` may talk. It is asked for every request, not once per connection, and in both
  directions: a removed device is told nothing and asked nothing, and its line is closed.

**Pairing.** ALPN `yfme/1/pair`. The device showing the code has one offer: a 32-byte secret, six digits, 5 minutes, 3 tries. A try is
used before anything is checked. After a wrong one the answer waits: 0.1 seconds, and twice as long each time, up to 20 seconds.

- **QR**: Holds `https://qa-p1.github.io/yfme/#p=<data>`; `<data>` is base64url of `{v:1, id, k: secret, a: [addresses], r: relay, n: name, x: expiry}`. The part after `#` never goes to a website, so an ordinary camera only opens the download page. The joiner proves it knows `k`.
- **Six digits**: The device is chosen under Found nearby. SPAKE2 turns the digits into a strong key, bound to both ids, and both prove it.

Both ways end with `welcome`: name, kind, proof, and the chat's key. When both devices have a chat, the joiner asks its person first;
then the joiner's hidden things are sealed again with the shower's key (which lies in `chat.next` until all are written), both logs are synced as they are, and nothing is lost.

**Talking.** ALPN `yfme/1`. One stream for each question: 4 bytes of length, then JSON; file bytes follow raw.

Each line gives a question, then its answer.

- `sync {have}`: `ops {have, ops, more}`, then the asker's `ops`, then `done`. At most 2,000 ops at a time.
- `list {root}`: `listed {size, bytes}`, then the hashes.
- `piece {root, i, have}`: `sending {bytes}`, then the piece.
- `who {roots}`: `has {roots: {root: pieces}}`.
- `keep_ask {root}`: `yes` or `no {why}`.
- `nudge {have, now}`: nothing. "I have something new": the other side syncs if it lacks it. Sent 50 ms after a change.
- `do {what}`: `ok` or `no {why}`. `what` is `open {thing, ms}`, `ring`, `done {thing}` (a reminder was answered), `print {thing}`, `get {thing}`, `run {rule, thing}`, `using`.
- `job_ask {thing, job}`: `yes` or `no`: "will you read this for me?".
- `gift {secret}`: `given {thing}`: a friend's yfme takes a thing by its link. ALPN `yfme/1/gift`; it may ask for that thing's files and nothing else. The link belongs to the first device that opens it.
- `key`: `key_is {key, wrapped}`: asked by a device whose copy of the chat's key is an old one, after two chats became one.

`welcome` also holds `key_id`, so that a device whose person's safe holds another key is told so. `no {why: "paused"}`: the sending was paused
there; the asker shows `held` and asks again later.

`no {why: "gone"}` tells a removed device that it is out: it forgets the chat's key, removes its files and log, and starts at Main.
Unknown questions get `no {why: "unknown"}`; unknown fields are ignored. A different major version says "Update yfme on Desk PC".

Every device connects to every other that it can reach. Again after a loss: at once, then after 1, 2, 4, 8 and every 30 seconds, and right away
when the network changes, the app opens or the device is found nearby. Over a relay only things up to 50 MB go by
themselves; larger ones wait for a direct way, or a tap on "Send it anyway".

## CoreApi

```dart
abstract interface class CoreApi {
  CoreState get now;
  Stream<CoreState> get states;                 // latest first on listen, then on every change
  Stream<Set<String>> get changed;              // ids of things that changed; lists read those again
  Stream<CoreEvent> get events;                 // Toast, RingRequest, OpenThing, PairAsk, SaveWanted, WordsWanted …
  Future<Page> things(Query q, {String? before, int limit = 60});
  Future<Thing?> thing(String id);
  Future<Found> find(String text, {Query q, int limit = 60});
  Future<Map<String, Object?>> ask(Ask a);      // counts, days, storage, versions, rules tried, sums, times
  Uri file(String root, String name);           // the address under 127.0.0.1
  Future<String> drop(Drop d);                  // gives the thing's id at once; files follow
  Future<void> run(Command c);                  // throws AppFailure
  Future<void> dispose();
}
final coreProvider = Provider<CoreApi>((ref) => throw UnimplementedError());
final stateProvider = StreamProvider<CoreState>((ref) => ref.watch(coreProvider).states);
```

```dart
enum DeviceKind { android, iphone, ipad, windows, macos, linux }
enum LinkWay { none, nearby, direct, relay }
class CoreState { Device me; List<Device> devices; List<Nearby> nearby; PairOffer? offer; List<Transfer> transfers;
  bool paused; Counts counts; Map<String, List<int>> taking; ClipNow? clip; Map<String, JobState> jobs;
  Map<String, Object?> settings; LockState lock; GiftNow? gift; Steps? backup; String? problem; }
class Device { String id, name; DeviceKind kind; LinkWay way; bool home; DateTime? seen; Keep keep;
  int things, bytes, waiting, clock; Map<String, Object?> wants; DateTime? checked; }
class Nearby { String id, name; DeviceKind kind; }
class PairOffer { String code, link; DateTime until; }
class Transfer { String id, thing, title; String? to, from; int done, size, speed, files; LinkWay way;
  TransferState state; String? why; }   // moving, waiting, paused, failed, done
class Counts { int things; Map<String, int> kinds; int collections, reminders, removed, hidden, versions; }
class ClipNow { String thing; DateTime? at; String by, clip, text; String? colour, problem; int order; }
class JobState { bool on; int size, here; bool getting, busy; String? problem; }
class GiftNow { String thing; bool far; String url; int sent, size, done, seen; DateTime? until; }
class LockState { bool pin, open; int wait; }
class Thing { String id, kind; DateTime at; String by; Map<String, Object?> f; int devices; double here; }
class Query { Set<String> kinds; String? collection, tag, from, host, ext, fact; DateTime? since, until; bool? pinned, opened;
  bool words, hidden, removed, clips; String sort; }
class Found { List<Hit> words; List<Hit> meaning; Query understood; String text; int ms; }
class Hit { Thing thing; String field; String before, match, after; int? ms; }
class Drop { String kind; String? text, title, note, to; List<DropFile> files; List<String> collections; Remind? remind;
  bool hidden; Duration? until; DateTime? at; Map<String, Object?> more; }   // more: other fields, like `link`
class DropFile { String? path, uri, name; bool folder, take; String? role; }   // take: the file may be moved, not copied
class Rule { String id; Map<String, Object?> when; List<Map<String, Object?>> then; bool on; int ran; }
class Remind { DateTime? at; String? every; Place? place; String? on; String text; }
```

All are immutable, with `copyWith`, `==`, `toJson`, `fromJson`. JSON names are the Dart names in snake_case.

- `taking` is how far files being taken in are: thing, then done and of. `counts.reminders` is how many come up. `lock.wait` is how many milliseconds
  a new try has to wait, and the state with it comes right after the wrong one.
- `Transfer.id` is `<thing>` for what comes here, `<thing>/<path>` for one file of a folder that was asked for alone, `<thing>><device>` for
  what goes there, and `save/<thing>` for a link being saved. One line for each thing; `files` says how many are on their way. Pause, retry and
  "send it anyway" take these ids. A saving has no pause. `why` (`problem` in JSON) is a failure code, or why it waits: `asleep`, `relay`
  (too large for this way), `wifi`, `battery`, `held` (paused on the other device).
- `Device.clock` is how many milliseconds that device's clock is ahead of this one's, as it said last. From 5 minutes on Devices says which one looks wrong.
- `Query.words`: only things that have words. `clips`: copies too.
- **Rule**, `when` (all must fit): `kind` (one or several), `ext`, `device`, `name`, `larger`, `collection`, `site`, `fact`, `shot`. `then`, by
  `do`: `folder {device, path}`, `collection {id}`, `tag {tag}`, `pin`, `remove {ms}`, `remind {ms, text}`, `smaller {most, device}`,
  `print {device}`, `plugin {plugin, step}`.

**Commands** (`sealed class Command`, JSON tag in brackets):

- Things: `SetField(thing, field, value)` (`set`), `SetFields(thing, fields)` (`put`), `Remove(ids)` (`remove`), `BringBack(ids)` (`back`),
  `EmptyRemoved` (`empty`), `Hide(ids)`, `Show(ids)` (`hide`, `show`), `Restore(thing, version)` (`version.back`), `EditKeep` (`edit.keep`),
  `Attach(thing, files)` (`attach`: gives `{files}` as they now stand in the thing), `Print(thing)` (`print`)
- Files: `Get(thing, {path})` (`get`), `LetGo(thing)` (`let_go`), `FreeUp` (`free`: gives `{files, bytes, kept}`), `PauseMove(id?, paused)`
  (`move.pause`), `RetryMove(id)` (`move.retry`), `SendAnyway(id)` (`move.anyway`)
- Devices: `ShowOffer`, `HideOffer` (`pair.show`, `pair.hide`), `Join(link)` (`pair.join`), `JoinCode(device, code)` (`pair.code`),
  `AnswerJoin(together)` (`pair.answer`), `RenameDevice`, `RemoveDevice`, `MakeHome`, `SetKeep`, `Wants` (`device.rename`, `.remove`,
  `.home`, `.keep`, `.wants`), `DoOn(device, what)` (`do`)
- Collections and rules: `SaveCollection`, `RemoveCollection` (`coll.put`, `coll.remove`), `SaveRule`, `RemoveRule` (`rule.put`, `rule.remove`)
- Clipboard: `CopyThing(id, plain)` (`clip.copy`), `PasteInOrder(ids)` (`clip.order`), `PasteThing(id, plain)` (`clip.paste`), `TakeCopy(copied)`
  (`clip.take`: from a phone), `NextCopy` (`clip.next`), `SetShortcuts` (`clip.keys`: gives `{works, bad}`)
- Reminders and hidden things: `RemindDone(thing)`, `RemindLater(thing, at)` (`remind.done`, `remind.later`), `SetPin(pin)`,
  `Unlock({pin, key})`, `LockNow` (`lock.pin`, `lock.open`, `lock.close`)
- Long work: `Backup(folder, {password})`, `BackupSet`, `RestoreBackup` (`backup.run`, `.set`, `.restore`), `CopyOn(folder, {files, sees, beside})`,
  `CopyOff`, `CopyNow` (`copy.on`: `{folder, other}`, `copy.off`, `copy.now`), `Bring(path)`, `UndoBring(batch)`
  (`bring`, `bring.undo`), `TakeOut(to, {hidden})` (`take_out`), `StopLong` (`long.stop`)
- A friend: `Give(thing, far)`, `StopGiving`, `TakeGift(link)` (`gift.start`, `gift.stop`, `gift.take`)
- Understanding: `JobOn(job, on)` (`job.on`), `ReadLines(thing, lines)` (`read`: the system's own reader), `Frames(thing, paths)` (`frames`)
- Plugins: `plugin.add {path}`, `plugin.allow {id, permissions}`, `plugin.on`, `plugin.remove`, `plugin.secret {id, name, value}` (kept in
  memory only), `plugin.run {id, button, thing}`
- Links: `Saved(thing, result)` (`saved`: `{state: saving, done, size}` while it goes on, `{state: done, files, title, link}` or
  `{state: failed, code}`), `PageSave(thing, url)` (`page.save`)
- The app itself: `Setting(name, value)` (`setting`), `Near(list)` (`near`), `Around` (`around`: `wifi`, `battery`, `charging`),
  `Playing(on)`, `Using`, `Resume`, `Pause`, `Quit` (`playing`, `using`, `resume`, `pause`, `quit`)

**Questions** (`Ask(name, args)`) and what comes back. What the real core answers to each stands in `test/fixtures/real`.

- **the chat**: `state`; `days {since, until}`: `{days: {day: n}}`; `collections`: `{collections: [{id, name, color, icon, order, auto, count, kinds, bytes, newest}], sorted}`; `tags`; `old`; `twice`; `id {start}`: a whole id from its first letters.
- **one thing**: `versions {thing}`; `versioned`: `{things: [{thing, count, last}]}`, all that have older ones; `compare {a, b}`; `where {thing}`; `blocks {thing}`: a saved page; `boxes {thing}`; `folder {thing, at, limit}`; `file {thing, path}`: where one file of a folder lies here; `copy {thing, plain}`; `wave {thing, bars}`; `suits {thing}`: a collection that fits; `fits {collection}`: `{things}` that wait for a yes to go into it; `days_left {removed}`.
- **room**: `storage`: `{used, files, chat, kinds, could_go, twice, disk_free, keep, all, all_kinds}`, the last two for all devices together; `free`: what "Free up" would remove.
- **text**: `when {text, now}`, `facts {text}`, `code {text}`, `sum {text}`, `warranty {bought, months}`, `languages`, `translate {text, from, to}`.
- **reminders**: `reminders`: `{coming, later, todo}`; `plan`: `{rings, places, on}`, what this device rings by itself.
- **rules, folders, plugins**: `rules`, `rules_try {rule}`, `watched`: also those of the other devices, with `device`; `may_watch {path}`, `plugins`.
- **coming and going**: `backup`, with `copy` in it, `copy_look {folder}`: `{at, things, bytes, device, mine}`, `{hidden}` when the system does not let yfme read it yet, or null; `restore_look {folder, password, words}`, `check_words {words}`, `bring_look {path}`: `{from, things, left_out}`; `near`: `{port, words}`, what a phone announces; `key`: the chat's key for the system's safe, while open.
- **tools**: `may_paste {ask}`: `{may}`, whether the picker may press the paste keys in other apps; `ask` lets a Mac ask its person; `to_read`: `{thing, path, pdf}`, the next picture for the system's own reader, `thing` null when there is none; `edit_picture {thing or path, steps, type, quality}`, `picture_size {path}`, `pdf {do, things or paths, …}`, where `do` is `count`, `order`, `join`, `stamp` or `from_pictures`, `paper {path}`, `scan_page {path, corners, look}` (`clean` when none is given), `scan_pdf {pages}`, `hear {path, from, lang, hint}`: `{said, until}`, the words in a sound that is still being recorded and how far it was heard, in milliseconds; `no_model` without the model. `lang` is its language, else it is found. `hint` is text with words that are likely, for a short command: it is then heard in less than half the time.

**Events:** `do_open {thing, ms, from}`, `do_ring {from}`, `do_done {thing}`, `do_print {thing, from, problem}`, `pair_ask {name, theirs, ours}`, `paired {device}`,
`offer`, `save_wanted {thing, url}`, `thumb_wanted {thing}`, `frames_wanted {thing}`,
`words_wanted` (pictures wait for the system's own reader), `open_window {window}` (`chat`, `picker`, `popup`, `shot`),
`open_link {link}` and `open_files {paths}` (a second start handed them over), `sat_down`, `rates`,
`backed_up {problem}`, `toast {text}`; and the steps of long work, `{done, of}`: `bringing`, `taking_out`, `restoring`, `gift_coming`,
`moving_files`, `translating {part}`.

**Over the socket** (`local.rs`): the same questions as from Dart, one line of JSON each, and `open {what, paths}`, with which a second start shows a
window, or hands over an address (`yfme:…`) or files.

**Failure codes:** `wrong_code`, `old_code`, `not_ours`, `not_found`, `refused`, `gone`, `no_link`, `disk_full`, `no_disk`, `no_copy`, `changed`, `damaged`,
`needs_sign_in`, `cannot_save`, `no_permission`, `not_supported`, `no_model`, `wrong_password`, `locked`, `unknown`. Messages live in
`lib/core/failure.dart`.

**`bridge`** has these functions. What the core says comes through the sink as `{e: started, port, token, state}`, then `state`, `changed {ids}`,
`lists`, `event {event}`, `gone`, `failed`. JSON goes both ways, and the fixtures in `test/fixtures` are read by both languages.

```rust
pub fn start(config: String, sink: StreamSink<String>) -> Result<(), String>;     // {dir, key, name, kind}
pub async fn call(json: String) -> Result<String, String>;                        // things, thing, find, ask, drop, run
pub fn saver_call(json: String, sink: StreamSink<String>) -> Result<(), String>;  // reference/saver/rust/src/api
pub fn stop();
pub fn version() -> String;
```

## Saving from links

`reference/saver/README.md` says what each file is. The core asks with the event `SaveWanted {thing, url}`; `lib/saver/saver.dart` does the work
and answers with `Saved`. One device saves: the one the link was dropped on. If that is a phone and it fails, a computer may try too.

1. `extractor.dart` asks yt-dlp (embedded Python) what is behind the link: title, caption, creator, sound, formats.
2. The best MP4 up to 1080p (Settings: smaller, or best there is), downloaded and joined by the Rust saver without re-encoding.
3. Several pictures or videos in one post become one group. A song or podcast is saved as sound.
4. A page may not lead yfme into the home network, neither with a picture nor by sending it on (`Reach` in `web.rs`, `net.rs` in the saver,
   `_only_there` in the Python service). Only the dropped link itself may be there.
5. Not a video: `page.rs` saves the page: `dom_smoothie` finds the article, the core keeps it as a list of blocks
   `[{t: h|p|img|quote|list|code, …}]` with its pictures, shown with the kit's own text styles. Other files are downloaded as files.
6. It fails: `needs_sign_in` or `cannot_save`. The link, the picture and the note stay.

**Sign-ins.** `flutter_inappwebview` on Android, iOS, macOS and Windows opens the site itself; its cookies go into a cookie file in the data
folder, readable by the owner only, never synced, and out of backups. On Linux the person picks a browser they are signed in with, as
in `reference/saver/dart/sign_in.dart`.

**Updating the saver.** Weekly, and with Check: read `https://pypi.org/pypi/yt-dlp/json`, download the wheel, compare its SHA-256 with the
one listed, unpack it to `saver/<version>`, start the extractor with it, and go back to the built-in one if it does not start.

## Jobs: reading and understanding

`reference/smart` has working code for each model.

- `words`: `ocrs` on all systems. It reads Latin letters. iOS and macOS (Vision) and Windows (`Windows.Media.Ocr`) also ask the system, which reads more alphabets; the longer result is kept. PDFs that have text give it directly; the pages of others go to the system as pictures. Model: 12 MB, in the app.
- `speech`: `symphonia` gives 16 kHz mono. NVIDIA's Parakeet TDT 0.6B v3 (`quick.rs`, run with `rten`, 671 MB, 25 European languages) hears the words
  with their times, for who picks the large model (the job `ear`). `whisper-rs` with `ggml-base-q5_1.bin`, 57 MB (the job `speech`), finds the language,
  hears all others, and does everything without the large one. For the mic in the chat Parakeet gets the phrases that commands are made of, prefers them a little where the sound allows it, and gives up to
  four ways to understand it.
- `meaning`: `rten`, one vector for each thing and each 300 words. Model: `multilingual-e5-small`, int8, 118 MB.
- `picture`: `rten`, one vector for a photo, one every 5 seconds for a video, at most 24. Model: `clip-vit-base-patch32`, int8, 153 MB for both halves.
- `translate`: `rten`, sentence by sentence, through English when there is no direct pair. Model: `opus-mt`, about 100 MB for each direction.

- Models download from Hugging Face at a fixed revision with a fixed SHA-256 in `jobs/models.rs`, resumable, only when switched on.
- When a thing's main file changes, by an edit or an older version, `job/words`, `job/speech`, `job/picture`, `read`, `boxes` and `said`
  are set back and made anew.
- **The system's reader.** When the core is done with a picture (also when it could not read it, like a HEIC), it raises `words_wanted`. `words_asked.dart` asks
  `to_read` until nothing is left, hands each picture to the channel `yfme/words` (`read {path}` gives `[{text, box}]`), and answers with `read`. `eyes/<thing>` in
  `local` says which were looked at. A phone looks at its own things, a computer at all. Nothing while something plays, under 20% battery, or for hidden things.
- **Into a collection by itself.** A thing that came after the switch `auto` was turned on, is in no collection, and lies as near to the middle of one as most of
  what is in it, gets `fits`. The collection's page asks for the first three. After three were taken, `in/<collection>` is set with it.
- A job runs once per thing. `job/<name>` = `{dev, until}` is set first; another device takes it over when `until` has passed.
- A phone does it itself when the file is under 3 minutes or it is charging. Else it asks a connected computer or the Home device with `job_ask`.
- One job at a time, at low priority, paused while something plays or the battery is under 20%.
- Vectors are in the table `vectors(thing, part, kind, v)`, 8 bits a number. They are not synced; each device that has
  the model makes its own from the synced words. Picture vectors are made where the file is and sent as a small file.

**Find** puts the word results first. "Means the same" first takes away what all texts have in common for the model (`jobs/common.rs`). Then it shows a
thing only if its score is 0.125 above the average of the ten that follow the best one, or at least 0.3, and it is not in the word results. Reason:
on short searches the scores lie close together, and a wrong first place is worse than none. The Models workflow checks this against a list of searches.

## Clipboard on computers

The core watches it (`clip/`). A copy is a thing of kind `clip`, not counted and not in the library.
Skipped: Windows formats `ExcludeClipboardContentFromMonitorProcessing` and `CanIncludeInClipboardHistory` = 0, macOS
types `org.nspasteboard.ConcealedType` and `TransientType`, Linux `x-kde-passwordManagerHint` = `secret`, Android
`EXTRA_IS_SENSITIVE`, apps on the ignore list, and what yfme put there itself. Files over 50 MB are copied as "not here" and
fetched when pasted. The newest copy, by time, is put on the other devices' clipboards when they are
unlocked or in use, unless they copied something later themselves.

## Privacy on the disk

Files and the log are as safe as the device's own disk lock, and Settings says so if a computer's disk is not encrypted. **Hidden things**
are sealed: their field values and their pieces with XChaCha20-Poly1305 under the chat's key, which is only in memory while unlocked. The lock is
fingerprint, face, Windows Hello or a PIN (Argon2id, 5 tries, then waiting that doubles).

## Backup

`<folder>/yfme-backup/`: `keys.json`, `log/<n>`, `files/<first two>/<name>`. A random backup key seals everything. That key is kept twice in
`keys.json`: sealed by the password (Argon2id), and by twelve recovery words (`bip39`, 128 bits). Names are BLAKE3 with the backup key, so
the disk shows nothing. Pieces already there are skipped. After writing, 1 in 50 pieces and the whole log are read back. A backup
stopped halfway leaves the last good one usable: `head.json` is replaced last. A file stays in it as long as a thing speaks of it, also when this device
has it no more, and as long as this device does not know every change that is in there. So several devices can use one disk.

The setting `note` of a device is `old_backup` when the last one, by any device (`backup_seen`), is over 14 days old; `copy_stands` when the copy below does not
go on; once `one_copy`: something in the chat, one device, no backup and no such copy; once `one_phone`: a week with one phone and its copy; and `old_chat`, which the app
sets when a chat from before lies on the phone. The chat shows it until the person took note, which sets it to `null`.

### The copy that stays when yfme is deleted

`copy.rs`. It is a backup without a password: `keys.json` holds the key as it is (`open`), and `restore` opens it without asking. What this device knows about it
is in `copy.json` in the data folder.

- **Android:** the folder is `Documents/yfme` (`Documents/yfme 2` when a chat of an earlier yfme lies in the first). `files_dir` is moved there, so each file is there once.
  `head.json` names those files in `beside`: root, path and size. `.nomedia` keeps them out of the gallery. From Android 11 on an app may write its own files in
  Documents without asking, so the copy begins by itself with the first thing. What an earlier installation wrote belongs to nobody: its folders can be seen and its
  files cannot, until the person gives the right to all files. `sees` tells the core which of the two it is, and `keys.json` is only ever made with `create_new`.
- **iPhone:** the person picks a folder. Swift keeps a security-scoped bookmark, opens it on each start, and the app tells the core its path of today with `copy.on`.
  The files are copied into the backup, because only the app's own folder is always there.
- **When:** 3 seconds after a change, then a rest of 60 times as long as it took, 10 seconds at least and 10 minutes at most. `copy.now` ends the rest when the app goes to
  the back. Only new parts of the log are written and read back. More than 40 small ones become one. The whole log is written anew once a week, and when the
  number of hidden things or of pinned copies changed, so that hidden words leave it. Copies that nobody pinned are in it without their content.
- **Back:** `backup.restore` with `here` sets `files_dir` to the folder, reads each file there once and counts it as here (`Files::adopt`), and goes on with the same
  copy. A file that is not what it was is named and left alone. On the phone it came from, the new install takes the place of the old one: see below.
- **Another chat:** a copy is only written when this device knows every change that is in it. Otherwise `copy.on` says `other` and does nothing, or takes the next folder.
- **Kept data:** `hasFragileUserData` lets Android 10 and later offer to keep the app's data. The key in the phone's safe goes all the same, so `Engine::start` takes a new
  place in the chat when the log has no change of this device.

**The same phone after a new install** (`place.rs`). Changes are numbered per device, and those made after the last copy may be known elsewhere
already, so a new install never uses the old id again: it would write other changes under the same numbers. It has an id of its own and
takes the place of the old one:

- The head of every copy and backup has `who`: the id and key of the device that wrote it, its kind, the places handed over before, where the other
  devices were found last, and its settings. Whoever can read a copy without a password can read the chat anyway; with the key they could also speak
  as that phone, until it is removed from the list.
- A phone knows itself by `phone`, made from the key in its safe, which outlives yfme on an iPhone, and by its own folder on Android. Where neither helps, as for a
  new phone or a backup on a disk, `restore_look` says `ask` and the person says whether it is the same device. Without an answer it is a new one.
- `restore` on a device of the same kind signs `yfme/1/place/<old>/<new>` with the old key, writes `next` into `device:<old>`, and takes over the old
  device's fields and settings. A copy that an earlier yfme wrote has no `who`; then the one device with the same kind and name is meant, and the others
  have to be paired again.
- On its first line to each other device it sends the whole row of handings (`place`). The other checks each signature, that it knows one of them, that
  none was removed and that none gave its place to somebody else. Then it takes the new id in.
- A device with `next` is on no list, and what it made counts as made by the new one (`heir` in `log.rs`). When it speaks once more, `next` is taken back.
- An iPhone's safe outlives an app, so `Safe` in `Phone.swift` keeps the bookmark of the folder there, and nothing of the chat.
