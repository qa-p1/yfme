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
