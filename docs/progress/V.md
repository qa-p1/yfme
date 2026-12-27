# V: speaking to it, and more to keep

What was built in this part, and what the next person must know.

## V1: more to keep

- Commit: `feat: timers, birthdays, a diary, spending, secrets, shop cards and the parked car`.
- `flutter test test/ui/bar_code_test.dart test/chat test/thing test/more`: 478 pass.
- 21 codes drawn by `barsOf` were read back right by zbar 0.23, and the page of a shop card from its pictures in light and dark. No till has read one yet: `docs/device-tests.md`, 50.
- No new kind: a timer and a birthday are an `event`, a diary, spending and a secret are a `note`, a card is a `code`, the car is a `place`. An older chat
  shows them too, and nothing in the core had to learn them.
- Each line of the diary is a field of its own (`p/<id>`), so lines written on two devices on one day are all there. Two devices that both begin the
  day before they meet make two notes of it.
- `dropSecret` unlocks before it asks for the words. The other way round, a PIN that is not given would lose what was written.

## V2: hear a short command

- Commit: `feat: short commands are heard faster, and with a hint`.
- `cargo test -p yfme_core --lib speech`: 6 pass. `commands_are_heard_soon` with the real model, 20 commands spoken by two synthetic voices of flite:
  15 word for word, and the other 5 differ in digits ("at 5" for "at five"), a missing "a" and a missing "s". All 20 mean the right thing to
  `Spoken.of`. Without the hint it was 9 word for word.
- Time for one command on a virtual machine with 4 cores, build without `--release`: 3.3 s with the whole window of the model, 1.3 to 1.9 s with 768 of its 1500 parts.
  Fewer than that repeated sentences. No phone has been measured and no person has been recorded for this: `docs/device-tests.md`, 51.
- With a hint the model finds those very words in a hiss. `spoken` looks first whether anybody speaks.
- `rust/core/tests/commands/hint.txt` is `spokenHint` of `lib/chat/spoken.dart`. A test in Dart fails when they differ.

## V3: the mic does what it is told

- Commit: `feat: tap the microphone and say what to do`.
- `flutter test test/chat test/core`: 414 pass.
- `Listening` reads the words while they are said, and once more in the first moment of silence, so the answer is mostly there when the pause is long
  enough to be the end. Where a reading takes over 1.5 s it reads only in pauses.
- `Hush` learns how loud the room is from its quietest moment in 3 seconds. The levels come from the recorder ten times a second.
- To teach it a sentence, add a line to `test/chat/spoken_test.dart` and a rule to `_rules`. The first rule that fits wins, so the certain ones stand
  first. Add sentences that only sound alike, too.
- Commands are English, as all of yfme is. On a device in another language the language of what is said is found by the model, without the hint.

## V4: times as they are said

- Commit: `fix: times are understood as they are said`.
- `cargo test -p yfme_core --lib time::`: 4 pass. 25 lines came to `when.txt`, and sentences that only sound like a time are among them.
- `cargo test -p yfme_core --test odd`: 1 pass, 4,000 made-up sentences through everything that reads words. `YFME_ROUNDS` and `YFME_DICE` make it longer
  and other. 450,000 sentences on three seeds stopped nothing.
- "Alarm at 7" without a day is the next 7 o'clock, morning or evening. With a day, an alarm is in the morning from 4 on. "Wake me" always is, unless
  "pm" or a part of the day is said.
- A birthday on 29 February begins at the last one, with `remind_done` set, so it does not ring for the past. Between leap years it is on the 28th.

## V5: a chat outlives the app

- Commit: `feat: a chat stays when yfme is deleted`.
- `cargo test -p yfme_core --test copy`: 11 pass. A chat is copied, its data folder is thrown away, and a new device brings it back in place; a chat of before is not
  written over; hidden words leave the copy; a folder that was taken away is said, and nothing is made up.
- `flutter test test/more/phone_copy_test.dart`: 18 pass, on phones that are made up.
- `.github/phone_test.sh` runs `integration_test/phone_test.dart` on an emulator with Android 14 in CI, deletes yfme in between, and brings the chat back. It passed on
  2026-12-26 (Test run 52003675349), and so did the start of the release package (Build run 52003683515). No real phone and no iPhone
  has done it: `docs/device-tests.md`, 52.
- `Own.before` in `copy.rs` must never name the folder that is written now. A test found that turning the copy on again after its folder was deleted took the new one away.
- Everything an iPhone does here goes through `Outside` in `Phone.swift`. Its folder is only open after `outside {what: at}` was asked, on every start.
- That first run on an Android found that the packages of 1.0.0 could not start there: `docs/findings.md`.
- Two older faults came out on the way and are fixed, each with a test: a damaged copy counted as good when it was changed in the moment of its saving, and a thing
  was called whole for an instant before its file was in it.
- A third: the last piece of a file could come while the mover counted the others, and then no device ever heard that the file is there. `moves.rs` takes a thing out of
  its list before it counts. The test in `link.rs` lets the piece come in just that moment.

## V6: fast and careless speech, and what was found in daily use

- Commits: `feat: hears fast and casual speech`, `fix: "for 2 hours" is how long`, `fix: a voice note plays after it was recorded`, `fix: folders on an iPhone`,
  `feat: files up to 5 GB come by themselves`, `feat: Backup in the menu, and a Recycle bin`.
- 67 commands said fast and with noise around: 55 are understood, 26 were with the model and the rules of before. In 12,821 sentences of a book 15 are taken for a
  command.
- `quick.rs` is Parakeet from the sound to the words. `sounds.dart` compares how things sound, and `spokenPhrases` in `spoken.dart` is what both prefer.
  `rust/core/tests/commands/phrases.txt` is the same list, and a test in Dart fails when they differ.
- A span and a time of day are told apart in one place each: `_far` in `spoken.dart` and `span` in `time.rs`. New lines for both go into `spoken_test.dart` and `when.txt`.
- A recording that changed after it was saved was damaged for the core, and the player waited for its first piece for ever. The recorder waits until the file is
  finished, `mend.rs` takes the file as it is when no other device has it, and the player tries once more from the file.
- A phone keeps everything up to 5 GB. What is over 50 MB leaves 5 GB of the disk free.

## V7: one backup on the phone, and the same phone after a new install

- Commits: `feat: a phone that brings its chat back is the same phone`, `feat: one backup on the phone`, `feat: a small or a large model for speech`.
- `cargo test -p yfme_core --test place`: 9 pass, with whole cores that talk over the network of the machine: paired as before, twice in a row while the computer
  was off, a removed phone stays out, one that was not deleted comes back, another kind of device is a new one, a backup with a password in the same folder, and a
  copy of an earlier yfme.
- The way the app does it: `RestoreBackup(stays: true)` on an iPhone, `here: true` on Android. Both leave the switch on.
- `Outside.adopt` makes the folder a chat came from the one it is saved in. A stick is refused, because it is unplugged later.
- The jobs `speech` and `ear` are switched one by one. Without `speech` there is no `ear`. Who had both from the build before keeps both.
