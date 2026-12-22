# Requests

## From F3, for the core

From F3 to `rust/core`. The story already gives these, because a picture shows them:

- `transfers()`: also links being saved and links that failed (id `save/<thing>`), and how many `files` a transfer has.
- `ask('versioned')`: which things have earlier versions, for History.
- `ask('storage')`: `all` and `all_kinds`, what lies on all devices together.
- Watched folders of the other devices, with `device`.
- The number of pages of a PDF, in the file's `count`.
- `counts.reminders`: what comes up, instead of the number of marks. To do: only lists that are marked `todo`.

## From the pages in `lib/more` (S7 to S10)

- `device.wants`: the pages also write `photos`, `files` and `rings`. The core heeds only `clip`.
- `move.retry` for `save/<thing>`: raise `SaveWanted` again.
- When a device last checked its files, for "checked last night" on PCDevices.
- `ask versioned`, without arguments: `{things: [{thing, count, last}]}`, all things that have older versions. History needs it.
- `codes_after` and `albums` are in the settings and nothing in the core heeds them, so Settings shows neither. `save_captions` is
  heeded by the saver and is missing in `Settings::all`; the app takes "missing" as on.
- `files_dir` when nobody set one: Settings then says "In yfme’s own folder" and cannot say where that is.

## From B (S1 to S4)

For the core:

- `do {t: 'get', thing}` sent to another device (`DoOn`), for "Send" in `lib/ui/where_it_is.dart`: that device then gets the thing.
- `DropFile.uri`: read a file from Android's `content://` address, which "a folder" gives there.
- The size of all files on all devices, for the Library's "841 files, 1.9 TB" (`storage.all_kinds`).
- `Query.words`: only things that have words, for the Library's filter on a computer.
- `collections`: how many of each kind and how many bytes are in one. The app reads all its things to know that now.
- Words while one is still recording: an `ask` that takes the file so far. The page Voice has the place for them.
- Where a file inside a folder lies on this device, to open it in its own app while the rest of the folder is elsewhere.
- `attach` for a note's files (`role: 'part'`): it writes `image/jpeg` for everything, and tells nobody the new file.

For Android:

- A channel `io.github.qap1.yfme/screen` with `can`, `start {path}` and `stop`. The tile in Drop is hidden until it answers.
- Pictures on the clipboard, reading and putting. Only text can be used now.

## From C (Hidden, Backup, Friend, Rules, windows, start, reminders)

- No sidebar on tablets. The chat has its own layout there, with the menu behind its button.

## From B (Note to Nearby)

For the core:

- **`ask('near')`** gives `{port, words}`: what `near::saying` says, as a map. `lib/system/nearby.dart` announces it on phones. Until it is
  there phones hear others and are not heard.
- `take_all`: files after the first get the role `part` when none is given, so a group of photos dropped without roles shows one. It
  should be `main`. Share sets it itself.
- `attach` writes `image/jpeg` for everything, also for the `lines.json` of a drawing.
- `has_words` (`log.rs`) should take `say/`, the notes beside paragraphs, and `take_out.rs` should write them.
- `scan_page`: its default look `paper` is no `Look`. The app always sends one.
- After `edit.keep` with `version`, and after an older version is brought back, `job/words`, `job/speech`, `job/picture` and `boxes`
  belong to the old file. The app sets them to null after an edit. The core should do it in both cases.

For the app's start:

- `ref.read(nearbyProvider)?.start()` once the core runs. It is null on computers.
- `ref.read(cameraRollProvider)?.start()` once the core runs. Null on computers too.
- `lookAtProvider.overrideWithValue(saver.looks)`.
- `shareInProvider`: listen to `came` and open `/share`; `look()` when the app comes to the front; `offer` for the files of the command line
  and of "Send to".

For Android and iPhones:

- The channel `io.github.qap1.yfme/share`, and the Inbox of the share extension, as written in `lib/system/share_in.dart`.
For the native side:

- `docs/progress/native-windows.patch` (Linux, Windows, macOS) and `native-phones.patch` (Android, iOS). Written against this tree, not built.
- Windows and macOS installers: nothing registers the scheme `yfme` on Windows yet.
- iOS: ringing at a place while yfme is closed needs `CLCircularRegion` in Swift.

For the core:

- The state after a failed `Unlock`: `lock.wait` comes only with the next change, so the app runs `Using` to get it.
- `Unlock(key:)` should check that the key belongs to this chat, and say `wrong_password` if not.
- `ask('bring_look')` for a zip: how many things are in it, before it is brought in.
- How many photos of the camera roll were sent, for Rules.
- `open` over the socket and in the command line: also an address (`yfme:` links), so that a second start can hand one over.
- A picture for the drawing of a PDF comes as PNG; `attach` writes `image/jpeg` for it.

For Welcome (B): a line "Bring a backup back" that opens `/backup?tab=restore`. It is on Pair now.

For the packages: `dbus` as a dependency of our own, for the portal's screenshot on Wayland; `nativeapi` for `DragSource`, with which things
can be dragged out of the chat to the desktop. Nothing does that yet, though `docs/spec.md` promises it (PCChat). Both are there already as
parts of other packages.
