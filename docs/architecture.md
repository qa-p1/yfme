# yfme: how it is built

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
- **`saver`** gets the real video behind a link. It is the YF series' own, finished code in `reference/saver`.
- **No server.** Each device has the whole log. Any device can bring any other up to date.

**One process per folder.** `core.lock` in the data folder is held while a core runs. A second app start shows
the first window. The command line talks to the running app over a local socket (`interprocess`: named pipe on Windows,
Unix socket elsewhere, readable by the owner only).

## Fixed choices

| | |
|---|---|
| Flutter / Dart | 3.50.3 / 3.14 |
| Rust | stable, 1.97 or later, edition 2021 |
| App id | `io.github.qap1.yfme` |
| Lowest systems | Android 7 (24), iOS 15, Windows 10 22H2, macOS 13, Ubuntu 22.04 or like it |
| Licence | MIT |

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
Google's ML Kit packages report usage to Google, which rule 3 forbids.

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
  app/         app.dart, router.dart, boot.dart (picks RealCore or FakeCore), windows.dart (popup, picker)
  core/        core_api.dart, models.dart, commands.dart, real_core.dart, fake_core.dart, failure.dart, log.dart
  saver/       extractor.dart, resolver.dart, sign_ins.dart, saver.dart (from reference/saver/dart)
  system/      share_in.dart, camera_roll.dart, notify.dart, places.dart, keyboard.dart, widgets.dart, unlock.dart,
               clipboard_phone.dart, background.dart, nearby.dart (Bonjour on phones), video_tools.dart
  ui/          parts shared by screens, listed in design.md
  chat/        Main, First, Chat, Kinds, Drop, Hold, Menu
  thing/       Share, Reel, Photo, Link, Voice, Note, File, Edit, Scan, and the drawing beside Tablet
  find/        Search, Library, Collections, Collection, Days
  more/        Clipboard, Remember, Remind, Transfers, Devices, Device, Pair, Storage, Friend, Rules, Hidden, History,
               Settings, Sites, Backup, Extras
  desk/        the computer frame, PCPopup, PCPicker, PCDrop, tray, and wide layouts of the pages above
packages/yf_kit/        the look. Never edited here
rust/
  Cargo.toml            workspace: core, bridge, saver, cli
  core/src/             lib.rs log.rs thing.rs query.rs files.rs folder.rs keep.rs moves.rs node.rs pair.rs near.rs lock.rs hidden.rs
                        engine.rs commands.rs
                        serve.rs seal.rs settings.rs time.rs facts.rs sums.rs remind.rs rules.rs versions.rs
                        backup.rs bring.rs take_out.rs page.rs gift.rs image_tools.rs pdf_tools.rs
                        clip/ (mod windows macos x11 wayland)  jobs/ (mod words speech meaning picture translate models)
                        plugins/ watch.rs api.rs
  bridge/src/           api.rs
  saver/                reference/saver/rust, as a library
  cli/src/              main.rs home.rs
python/                 reference/saver/python
rust_builder/           cargokit glue that builds `bridge` for all five systems
android/app/src/main/kotlin/…/   MainActivity, ShareActivity, ClipActivity, YfmeKeyboard, Bubble, PasteTile, CodesReceiver, Places
ios/                    Runner, ShareExtension, KeyboardExtension, WidgetExtension
site/                   one page on GitHub Pages: download links, opened by a QR or a friend's link
test/                   mirrors lib/; test/support/shots.dart makes screen pictures
tool/                   check_imports.dart, fetch_tools.dart (ffmpeg, words models), measure.dart
assets/models/          text-detection.onnx, text-recognition.onnx (12 MB together), with LICENSE.md
```

**Who may import whom:** `chat`, `thing`, `find`, `more`, `desk` use `ui`, `core`, `saver` and `system`, and never each
other; they reach each other by route. `ui` uses `core/models.dart` only. `core` uses no screen.
`tool/check_imports.dart` checks this in CI.

---

## The log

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

| Item | Fields |
|---|---|
| a thing: random id, 16 bytes, hex | below |
| `device:<id>` | `name`, `kind`, `home`, `keep`, `gone`, `wants/<what>` |
| `coll:<id>` | `name`, `color`, `icon`, `order`, `auto`, `keep_here/<device>`, `removed` |
| `rule:<id>` | `rule`, `on`, `ran` |
| `set:<name>` | `v`: settings shared by all devices. Settings of one device stay in `settings.json` there. |

**Fields of a thing**

| Field | Value |
|---|---|
| `kind` | `text link reel video photo file folder voice sound note list drawing scan contact place event code sum clip` |
| `at` | when it was dropped, milliseconds |
| `text`, `title`, `note` | what was written; the name; "why I kept this" |
| `files` | `[{role, name, root, size, mime, w, h, ms, tree, count}]`; `role` is `main`, `thumb`, `sound`, `page`, `part` |
| `link` | `{url, host, creator, caption, sound, posted}` |
| `save` | `{state: wait, saving, done, failed; code}` |
| `read` | words found in pictures and pages, as text |
| `boxes` | file root of the places of those words |
| `said` | `[{ms, text}]` |
| `facts` | `[{f, v, ms?}]`: `date`, `total`, `shop`, `warranty`, `seat`, `code`, `ingredient`, `place`, `step` |
| `in/<collection>`, `tag/<tag>` | `true` or `null`. One field each, so two devices never undo each other. |
| `pinned`, `starred`, `hidden`, `opened`, `to`, `until` | as named; `to` is a device; `until` is when it goes by itself |
| `removed` | when, or `null` |
| `tick/<line>` | for lists |
| `remind` | `{at?, every?, place?, on?, text}`; `remind_done` |
| `on/<device>` | `{files, bytes, all}`: how much of it that device holds. Written when it changes, at most once a minute. |
| `ver/<hlc>` | an older version: `{text?, files?}` |

**Going for good.** 30 days after `removed`, or at `until`, each device blanks the values of all that thing's ops, its fields and
its search words, and removes its files. The numbers stay, so syncing still works, and a blanked op arriving again stays blank.
`ver/` fields follow the same 30 days, but the newest 20 versions of a thing stay.

**Search** is SQLite's FTS5 over `text`, `title`, `note`, `read`, `said` and `caption`, without accents, from the start of
words. Hidden things are never put in it. Limits: `find` returns at most 200 at a time.

## Files

`reference/core/src/files.rs` is the start of it.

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

**Who keeps what** (`keep.rs`). Each device has one: `small` (up to a size, 50 MB at first, and everything it made), `recent`
(30 days and what is pinned) or `all`, with a limit in bytes. Phones start with `small`, a Home device with `all`. "Keep all of it on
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
  `flutter_secure_storage`, handed to the core at start.
- **The chat's key.** 32 random bytes made with the first device and given in `welcome`. It seals hidden things and the backup's
  own copy of the log. It never leaves the devices except inside a backup.
- **Ways.** Away from home off: `presets::Minimal`, no relay, no lookup, local network only. On: `presets::N0`, which uses the iroh project's public
  relays and address service. Own relay: `RelayMode::custom` with its address, and address lookup through the local network and
  addresses already known only.
- **Nearby.** Each device announces `_yfme._udp` with `h` (first 16 hex characters of BLAKE3 of its id), and, only while its pairing page is open,
  `p=1`, `id`, `name`, `kind`. Computers use `mdns-sd`. Phones use `bonsoir`, because an iPhone app needs Apple's
  permission for anything else, and hand what they find to the core with `near`. Found and last known addresses go into iroh's
  `MemoryLookup`.
- **Trust.** Only ids with `device:<id>.name` and without `gone` may talk. It is asked for every request, not once per connection.

**Pairing.** ALPN `yfme/1/pair`. The device showing the code has one offer: a 32-byte secret, six digits, 5 minutes, 3 tries. A try is
used before anything is checked.

| Way | What happens |
|---|---|
| QR | Holds `https://qa-p1.github.io/yfme/#p=<data>`; `<data>` is base64url of `{v:1, id, k: secret, a: [addresses], r: relay, n: name, x: expiry}`. The part after `#` never goes to a website, so an ordinary camera only opens the download page. The joiner proves it knows `k`. |
| Six digits | The device is chosen under Found nearby. SPAKE2 turns the digits into a strong key, bound to both ids, and both prove it. |

Both ways end with `welcome`: name, kind, proof, and the chat's key. When both devices have a chat, the joiner asks its person first;
then the joiner's hidden things are sealed again with the shower's key, both logs are synced as they are, and nothing is lost.

**Talking.** ALPN `yfme/1`. One stream for each question: 4 bytes of length, then JSON; file bytes follow raw.

| Question | Answer |
|---|---|
| `sync {have}` | `ops {have, ops, more}`, then the asker's `ops`, then `done`. At most 2,000 ops at a time. |
| `list {root}` | `listed {size, bytes}`, then the hashes |
| `piece {root, i, have}` | `sending {bytes}`, then the piece |
| `who {roots}` | `has {roots: {root: pieces}}` |
| `keep_ask {root}` | `yes` or `no {why}` |
| `nudge {have, now}` | nothing. "I have something new": the other side syncs if it lacks it. Sent 50 ms after a change. |
| `do {what}` | `ok` or `no {why}`. `what` is `open {thing, ms}`, `ring`, `print {thing}`, `run {rule, thing}`, `using`. |
| `job_ask {thing, job}` | `yes` or `no`: "will you read this for me?" |
| `key` | `key_is {key, wrapped}`: asked by a device whose copy of the chat's key is an old one, after two chats became one |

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
  Stream<CoreEvent> get events;                 // Toast, RingRequest, OpenThing, ReminderDue, PairAsk, SaveWanted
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
  Counts counts; ClipNow? clip; Map<String, JobState> jobs; Map<String, Object?> settings; AppFailure? problem; }
class Device { String id, name; DeviceKind kind; LinkWay way; bool home; DateTime? seen; Keep keep;
  int things, bytes, waiting; }
class Transfer { String id, thing, title; String? to, from; int done, size, speed; LinkWay way;
  TransferState state; AppFailure? problem; }   // moving, waiting, paused, failed, done
class Thing { String id, kind; DateTime at; String by; Map<String, Object?> f; int devices; double here; }
class Query { Set<String> kinds; String? collection, tag, from; DateTime? since, until; bool? pinned, opened;
  bool hidden, removed; String sort; }
class Found { List<Hit> words; List<Hit> meaning; Query understood; int ms; }
class Hit { Thing thing; String field; String before, match, after; int? ms; }
```

All are immutable, with `copyWith`, `==`, `toJson`, `fromJson`. JSON names are the Dart names in snake_case.

**Commands** (`sealed class Command`, JSON tag in brackets): `SetField(thing, field, value)` (`set`), `Remove(ids)` (`remove`),
`BringBack(ids)` (`back`), `EmptyRemoved` (`empty`), `Get(thing, {path})` (`get`), `LetGo(thing)` (`let_go`), `FreeUp` (`free`),
`PauseMove(id?, paused)` (`move.pause`), `RetryMove(id)` (`move.retry`), `SendAnyway(id)` (`move.anyway`),
`ShowOffer` / `HideOffer` (`pair.show`, `pair.hide`), `Join(link)` (`pair.join`), `JoinCode(device, code)` (`pair.code`),
`AnswerJoin(together)` (`pair.answer`), `RenameDevice`, `RemoveDevice`, `MakeHome`, `SetKeep`, `Wants` (`device.rename`, `.remove`,
`.home`, `.keep`, `.wants`), `DoOn(device, what)` (`do`), `SaveCollection`, `RemoveCollection` (`coll.put`, `coll.remove`),
`SaveRule`, `RemoveRule` (`rule.put`, `rule.remove`), `Restore(thing, version)` (`version.back`), `CopyThing(id, plain)`
(`clip.copy`), `Backup(folder)` (`backup.run`), `Give(thing, far)` / `StopGiving` (`gift.start`, `gift.stop`), `JobOn(job)` (`job.on`),
`Setting(name, value)` (`setting`), `Saved(thing, result)` (`saved`), `Near(list)` (`near`), `Resume` / `Pause` (`resume`, `pause`), `Quit` (`quit`).

**Failure codes:** `wrong_code`, `old_code`, `not_ours`, `not_found`, `refused`, `gone`, `no_link`, `disk_full`, `no_copy`, `changed`, `damaged`,
`needs_sign_in`, `cannot_save`, `no_permission`, `not_supported`, `no_model`, `wrong_password`, `locked`, `unknown`. Messages live in
`lib/core/failure.dart`.

**`bridge`** has four functions. JSON goes both ways, and the fixtures in `test/fixtures` are read by both languages.

```rust
pub fn start(config: String, sink: StreamSink<String>) -> Result<String, String>; // {dir, key, name, kind} → {port, token, state}
pub async fn call(json: String) -> Result<String, String>;                        // things, find, ask, drop, run
pub fn saver_call(json: String, sink: StreamSink<String>) -> Result<(), String>;  // reference/saver/rust/src/api
pub fn stop();
```

## Saving from links

`reference/saver/README.md` says what each file is. The core asks with the event `SaveWanted {thing, url}`; `lib/saver/saver.dart` does the work
and answers with `Saved`. One device saves: the one the link was dropped on. If that is a phone and it fails, a computer may try too.

1. `extractor.dart` asks yt-dlp (embedded Python) what is behind the link: title, caption, creator, sound, formats.
2. The best MP4 up to 1080p (Settings: smaller, or best there is), downloaded and joined by the Rust saver without re-encoding.
3. Several pictures or videos in one post become one group. A song or podcast is saved as sound.
4. Not a video: `page.rs` saves the page: `dom_smoothie` finds the article, the core keeps it as a list of blocks
   `[{t: h|p|img|quote|list|code, …}]` with its pictures, shown with the kit's own text styles. Other files are downloaded as files.
5. It fails: `needs_sign_in` or `cannot_save`. The link, the picture and the note stay.

**Sign-ins.** `flutter_inappwebview` on Android, iOS, macOS and Windows opens the site itself; its cookies go into a cookie file in the data
folder, readable by the owner only, never synced, and out of backups. On Linux the person picks a browser they are signed in with, as
in `reference/saver/dart/sign_in.dart`.

**Updating the saver.** Weekly, and with Check: read `https://pypi.org/pypi/yt-dlp/json`, download the wheel, compare its SHA-256 with the
one listed, unpack it to `saver/<version>`, start the extractor with it, and go back to the built-in one if it does not start.

## Jobs: reading and understanding

`reference/smart` has working code for each model.

| Job | How | Model |
|---|---|---|
| `words` | `ocrs` on all systems. It reads Latin letters. iOS and macOS (Vision) and Windows (`Windows.Media.Ocr`) also ask the system, which reads more alphabets; the longer result is kept. PDFs that have text give it directly. | 12 MB, in the app |
| `speech` | `symphonia` gives 16 kHz mono, `whisper-rs` the words with times | `ggml-base-q5_1.bin`, 57 MB |
| `meaning` | `rten`, one vector for each thing and each 300 words | `multilingual-e5-small`, int8, 118 MB |
| `picture` | `rten`, one vector for a photo, one every 5 seconds for a video, at most 24 | `clip-vit-base-patch32`, int8, 153 MB for both halves |
| `translate` | `rten`, sentence by sentence, through English when there is no direct pair | `opus-mt`, about 100 MB for each direction |

- Models download from Hugging Face at a fixed revision with a fixed SHA-256 in `jobs/models.rs`, resumable, only when switched on.
- A job runs once per thing. `job/<name>` = `{dev, until}` is set first; another device takes it over when `until` has passed.
- A phone does it itself when the file is under 3 minutes or it is charging. Else it asks a connected computer or the Home device with `job_ask`.
- One job at a time, at low priority, paused while something plays or the battery is under 20%.
- Vectors are in the table `vectors(thing, part, kind, v)`, 8 bits a number. They are not synced; each device that has
  the model makes its own from the synced words. Picture vectors are made where the file is and sent as a small file.

**Find** puts the word results first. "Means the same" shows a thing only if its score is at least 0.02 above the middle score of the 50 best
and it is not in the word results. Reason: on short searches the scores lie close together, and a wrong first place is worse
than none. `measure.dart` checks this against a list of searches.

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
stopped halfway leaves the last good one usable: `head.json` is replaced last.
