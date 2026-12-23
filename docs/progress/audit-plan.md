# The plan and the architecture, bullet by bullet

2026-12-23, on `partner2`. "Built now" was a gap: found, tested and built in this round. "Whole" means that the code for the bullet was found, that a page or a
service of the app leads to it, and that no open end showed. It does not mean that every line was read again, nor that it ran on a device: what
only a real machine can show stands in `device-tests.md`.

How gaps were looked for: every command of `commands.rs`, every question of `ask`, every event and every setting, and where in `lib/` it is used.

| Bullet | Where | Verdict |
|---|---|---|
| **L1** log, `things`, versions, cloning | `log.rs`, `thing.rs`, `query.rs`, `files.rs`, `versions.rs` | whole |
| L1 wrong clocks: later than all seen, future things | `log.rs` (`FUTURE`), `engine.rs` | whole |
| L1 clocks over 5 minutes apart are said in Devices | `node.rs` `ahead`; `more/clock_note.dart` on both pages | **built now**: the core knew it, no page said it |
| L1 disk full, no rights, crash 200 times | `files.rs`, `set_problem`, `tests/log.rs` | whole |
| **L2** questions, chat's key, joining, `gone`, `nudge` | `node.rs`, `pair.rs` | whole |
| L2 nearby, multicast lock, own relay, limits | `near.rs`, `nearby.dart`, `node.rs` (`STREAMS`, `MAX`, `PAIRING`) | whole |
| **L3** order, limits, freeing, folders, pauses | `keep.rs`, `folder.rs`, `moves.rs`; `transfers.dart`, `storage.dart` | whole |
| **L4** one core, `serve.rs` | `api.rs`, `serve.rs`, `boot.dart` | whole |
| **L5** command line, Home device | `rust/cli`, `local.rs`, `docs/home.md` (systemd, launchd, schtasks, relay) | whole |
| **L6** service, start with the phone, catching up, mobile data | `background.dart`, `in_background.dart`, `Notices.kt`, `AppDelegate.swift`, `around.dart` | whole; a night on a phone is for a real one |
| **A1** paste, drag, right-click, `ShareActivity`, share sheet | `share_in.dart`, `computer.dart`, `Incoming.kt`, `ShareExtension` | whole |
| **A2** groups, sizes, captions, sites, updates and going back | `lib/saver`, `rust/saver`, `python`, `updates.dart` | whole |
| **A3** pages, 60 pictures of 10 MB, notes, live page | `page.rs`, `link.dart` | whole |
| **A4** history, ignored apps, secrets, picker, shortcuts, order | `clip/`, `desk/picker.dart`, `settings_computer.dart` | whole |
| A4 macOS permission to paste, with a button | `may_paste` in `clip/system.rs`, `settings_computer.dart` | **built now**: the picker only said "Press Command V", and nothing ever asked the Mac |
| **A5** tile, bubble, keyboards, paste button, codes | `ClipActivity`, `Bubble`, `PasteTile`, `YfmeKeyboard`, `Codes.kt`, `PasteOffer.swift` | whole |
| **A6** voice, scan, screen recording, screenshot, place, contact | `recorder.dart`, `scan.dart`, `screen_recorder.dart`, `shot.dart`, `drop_ways.dart` | whole |
| A6 a photo of an iPhone among the pages of a scan | `plain_picture.dart` | **built now**: a HEIC could not be opened |
| **A7** watched folders, camera roll | `watch.rs`, `camera_roll.dart`, `watched.dart` | whole |
| **W1** `ocrs`, turning, PDFs, taking over, asking another | `jobs/words.rs`, `jobs/mod.rs` | whole |
| W1 the system is asked as well | `to_read` in `jobs/mod.rs`, `words_asked.dart`, `Words.swift`, `words.cpp` | **built now**; Swift and C++ are compiled by CI first |
| **W2** models, silence, repeats | `models.rs`, `speech.rs`; Settings | whole |
| **W3** `when`, `facts`, `sum` | `time.rs`, `facts.rs`, `sums.rs` | whole |
| W3 currencies with the rates of the day | `tools.rs` `want_rates`, `live.dart` | **built now**: the first sum on its page never got its answer, nothing heard `rates` |
| **W4** find, filters as chips, searches remembered | `query.rs`, `find/search.dart` | whole |
| **W5** meaning, pictures, "Might fit too" | `jobs/meaning.rs` | whole |
| W5 "Put new recipes here", a suggestion until 3 were accepted | `sort_in` and `fits` in `jobs/mod.rs`, `collection_fits.dart` | **built now**: the switch did nothing |
| W5 what is in a HEIC photo | `file_for` | **built now**: its small picture is looked at |
| **R1** planning, `using`, 60 s, exact times, snooze, repeats | `remind.rs`, `notify.dart`, `bell.dart` | whole |
| **R2** places, nearest 20, map kept offline | `Places.kt`, `Places.swift`, `map_tiles.dart` | whole |
| **R3** to do, for later, old things (60 days) | `remind.rs`, `remember.dart` | whole |
| **T1** picture and PDF tools | `image_tools.rs`, `pdf_tools.rs`, `lib/thing/edit` | whole |
| T1 HEIC in, where the system or `ffmpeg` reads it | `plain_picture.dart` in Edit, Draw, To PDF, Scan | **built now**: an iPhone photo could not be edited |
| T1 no location in pictures to a friend | `gift.rs`, `without_place` | **built now** for HEIC and AVIF; JPEG, PNG and WebP were there |
| **T2** videos | `video_tools.dart`, `films_*` | whole |
| **T3** translate | `translate.rs`, `TranslateSheet` | whole |
| **T4** near, far, zip while sending | `gift.rs`, `friend.dart`, `site/` | whole |
| **T5** every `when` and `then`, once, Try it | `rules.rs`, `rule_text.dart` | whole |
| T5 what came of printing for another device | `events.dart` | **built now**: nothing heard `do_print` |
| T5 the command `print` | `hold.dart`, on computers | **built now**: no page sent it |
| **T6** plugins, limits, two examples | `plugins/`, `examples/plugins` | whole |
| **P1** lock, hidden, blur | `seal.rs`, `hidden.rs`, `lock.dart`, `Yfme.kt`, `Phone.swift` | whole |
| **P2** 30 days, `until`, versions, comparing | `log.rs` `blank`, `versions.rs`, `history.dart` | whole |
| **P3** making, checking, restoring | `backup.rs`, `lib/more/backup*.dart` | whole |
| P3 a note after 14 days; one copy, said once after a week | `backup_note`, `chat/backup_note.dart` | **built now**: `backup_seen` was written and never read |
| **P4** bring in, undo, take out | `bring.rs`, `take_out.rs` | whole |
| Architecture: event `reminder_due` | nothing raised it: notifications are planned ahead | taken out |

**Used by no page, and left:** the questions `suits`, `days_left` and `picture_size`. They answer rightly, and the pages know it another way.

**Not whole.** On Android and Linux the words in a HEIC photo are only read when an iPhone, a Mac or a Windows computer of the person gets it: `ocrs` cannot open it. The
rule "send a smaller copy" says for a HEIC that it could not be done. On Windows and Linux `ffmpeg` opens a HEIC; a photo of which it gives one tile only is refused, not kept.
