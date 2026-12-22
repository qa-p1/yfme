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

## From B (S1 to S4)

For the core:

- `do {t: 'get', thing}` sent to another device (`DoOn`), for "Send" in `lib/ui/where_it_is.dart`: that device then gets the thing.
- `DropFile.uri`: read a file from Android's `content://` address, which "a folder" gives there.
- The size of all files on all devices, for the Library's "841 files, 1.9 TB" (`storage.all_kinds`).
- `Query.words`: only things that have words, for the Library's filter on a computer.

For the app's start:

- `saveAgainProvider` should call `Saver.save` once the saver is started.

For Android:

- A channel `io.github.qap1.yfme/screen` with `can`, `start {path}` and `stop`. The tile in Drop is hidden until it answers.
- Pictures on the clipboard, reading and putting. Only text can be used now.

For the frame:

- No sidebar on tablets. The chat has its own layout there, with the menu behind its button.
