# The plan and the architecture, bullet by bullet

2026-12-23, on `partner2`. "Built now" was a gap: found, tested and built in this round. "Whole" means that the code for the bullet was found, that a page or a
service of the app leads to it, and that no open end showed. It does not mean that every line was read again, nor that it ran on a device: what
only a real machine can show stands in `device-tests.md`.

How gaps were looked for: every command of `commands.rs`, every question of `ask`, every event and every setting, and where in `lib/` it is used.

## L: log, link and files

- **L1** log, `things`, versions, cloning: whole. Where: `log.rs`, `thing.rs`, `query.rs`, `files.rs`, `versions.rs`.
- L1 wrong clocks: later than all seen, future things: whole. Where: `log.rs` (`FUTURE`), `engine.rs`.
- L1 clocks over 5 minutes apart are said in Devices: **built now**: the core knew it, no page said it. Where: `node.rs` `ahead`; `more/clock_note.dart` on both pages.
- L1 disk full, no rights, crash 200 times: whole. Where: `files.rs`, `set_problem`, `tests/log.rs`.
- **L2** questions, chat's key, joining, `gone`, `nudge`: whole. Where: `node.rs`, `pair.rs`.
- L2 nearby, multicast lock, own relay, limits: whole. Where: `near.rs`, `nearby.dart`, `node.rs` (`STREAMS`, `MAX`, `PAIRING`).
- **L3** order, limits, freeing, folders, pauses: whole. Where: `keep.rs`, `folder.rs`, `moves.rs`; `transfers.dart`, `storage.dart`.
- **L4** one core, `serve.rs`: whole. Where: `api.rs`, `serve.rs`, `boot.dart`.
- **L5** command line, Home device: whole. Where: `rust/cli`, `local.rs`, `docs/home.md` (systemd, launchd, schtasks, relay).
- **L6** service, start with the phone, catching up, mobile data: whole; a night on a phone is for a real one. Where: `background.dart`, `in_background.dart`, `Notices.kt`, `AppDelegate.swift`, `around.dart`.

## A: everything that arrives

- **A1** paste, drag, right-click, `ShareActivity`, share sheet: whole. Where: `share_in.dart`, `computer.dart`, `Incoming.kt`, `ShareExtension`.
- **A2** groups, sizes, captions, sites, updates and going back: whole. Where: `lib/saver`, `rust/saver`, `python`, `updates.dart`.
- **A3** pages, 60 pictures of 10 MB, notes, live page: whole. Where: `page.rs`, `link.dart`.
- **A4** history, ignored apps, secrets, picker, shortcuts, order: whole. Where: `clip/`, `desk/picker.dart`, `settings_computer.dart`.
- A4 macOS permission to paste, with a button: **built now**: the picker only said "Press Command V", and nothing ever asked the Mac. Where: `may_paste` in `clip/system.rs`, `settings_computer.dart`.
- **A5** tile, bubble, keyboards, paste button, codes: whole. Where: `ClipActivity`, `Bubble`, `PasteTile`, `YfmeKeyboard`, `Codes.kt`, `PasteOffer.swift`.
- **A6** voice, scan, screen recording, screenshot, place, contact: whole. Where: `recorder.dart`, `scan.dart`, `screen_recorder.dart`, `shot.dart`, `drop_ways.dart`.
- A6 a photo of an iPhone among the pages of a scan: **built now**: a HEIC could not be opened. Where: `plain_picture.dart`.
- **A7** watched folders, camera roll: whole. Where: `watch.rs`, `camera_roll.dart`, `watched.dart`.

## W: words and finding

- **W1** `ocrs`, turning, PDFs, taking over, asking another: whole. Where: `jobs/words.rs`, `jobs/mod.rs`.
- W1 the system is asked as well: **built now**; Swift and C++ are compiled by CI first. Where: `to_read` in `jobs/mod.rs`, `words_asked.dart`, `Words.swift`, `words.cpp`.
- **W2** models, silence, repeats: whole. Where: `models.rs`, `speech.rs`; Settings.
- **W3** `when`, `facts`, `sum`: whole. Where: `time.rs`, `facts.rs`, `sums.rs`.
- W3 currencies with the rates of the day: **built now**: the first sum on its page never got its answer, nothing heard `rates`. Where: `tools.rs` `want_rates`, `live.dart`.
- **W4** find, filters as chips, searches remembered: whole. Where: `query.rs`, `find/search.dart`.
- **W5** meaning, pictures, "Might fit too": whole. Where: `jobs/meaning.rs`.
- W5 "Put new recipes here", a suggestion until 3 were accepted: **built now**: the switch did nothing. Where: `sort_in` and `fits` in `jobs/mod.rs`, `collection_fits.dart`.
- W5 what is in a HEIC photo: **built now**: its small picture is looked at. Where: `file_for`.

## R: remember

- **R1** planning, `using`, 60 s, exact times, snooze, repeats: whole. Where: `remind.rs`, `notify.dart`, `bell.dart`.
- **R2** places, nearest 20, map kept offline: whole. Where: `Places.kt`, `Places.swift`, `map_tiles.dart`.
- **R3** to do, for later, old things (60 days): whole. Where: `remind.rs`, `remember.dart`.

## T: doing things

- **T1** picture and PDF tools: whole. Where: `image_tools.rs`, `pdf_tools.rs`, `lib/thing/edit`.
- T1 HEIC in, where the system or `ffmpeg` reads it: **built now**: an iPhone photo could not be edited. Where: `plain_picture.dart` in Edit, Draw, To PDF, Scan.
- T1 no location in pictures to a friend: **built now** for HEIC and AVIF; JPEG, PNG and WebP were there. Where: `gift.rs`, `without_place`.
- **T2** videos: whole. Where: `video_tools.dart`, `films_*`.
- **T3** translate: whole. Where: `translate.rs`, `TranslateSheet`.
- **T4** near, far, zip while sending: whole. Where: `gift.rs`, `friend.dart`, `site/`.
- **T5** every `when` and `then`, once, Try it: whole. Where: `rules.rs`, `rule_text.dart`.
- T5 what came of printing for another device: **built now**: nothing heard `do_print`. Where: `events.dart`.
- T5 the command `print`: **built now**: no page sent it. Where: `hold.dart`, on computers.
- **T6** plugins, limits, two examples: whole. Where: `plugins/`, `examples/plugins`.

## P: private and safe

- **P1** lock, hidden, blur: whole. Where: `seal.rs`, `hidden.rs`, `lock.dart`, `Yfme.kt`, `Phone.swift`.
- **P2** 30 days, `until`, versions, comparing: whole. Where: `log.rs` `blank`, `versions.rs`, `history.dart`.
- **P3** making, checking, restoring: whole. Where: `backup.rs`, `lib/more/backup*.dart`.
- P3 a note after 14 days; one copy, said once after a week: **built now**: `backup_seen` was written and never read. Where: `backup_note`, `chat/backup_note.dart`.
- **P4** bring in, undo, take out: whole. Where: `bring.rs`, `take_out.rs`.

## Architecture

- Event `reminder_due`: taken out. Nothing raised it: notifications are planned ahead.

**Used by no page, and left:** the questions `suits`, `days_left` and `picture_size`. They answer rightly, and the pages know it another way.

**Not whole.** On Android and Linux the words in a HEIC photo are only read when an iPhone, a Mac or a Windows computer of the person gets it: `ocrs` cannot open it. The
rule "send a smaller copy" says for a HEIC that it could not be done. On Windows and Linux `ffmpeg` opens a HEIC; a photo of which it gives one tile only is refused, not kept.
