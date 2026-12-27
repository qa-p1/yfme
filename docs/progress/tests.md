# The plan's tests, and where they are

Groups L, A, W, R, T and P of `docs/plan.md`, compared with what is in `rust/**/tests`, the tests inside the modules, and `test/`.

## Easy to miss

1. Stopped or full in the middle of writing. Test: `log.rs` killed two hundred times, a recording taken right before a stop; `link.rs` go on after a stop, and one whose last piece was here without its name; `storm.rs`.
2. Two devices free the same file. Test: `keep.rs` the last copy stays; `storm.rs`.
3. A clock that is years wrong. Test: `log.rs` a change made after seeing a wrong clock still wins.
4. A folder with 100,000 files, refused names, links in circles. Test: `missed.rs` a folder with very many files and links in circles; `folder.rs` names that a system refuses.
5. A device that was off for a year. Test: `log.rs` removed long ago does not come back with an old device.
6. The same copy again and again. Test: `more.rs` copies go everywhere and never round.
7. A copied password. Test: `more.rs` (as 6), and `clip/` for the marks of each system. The marks themselves only on real systems: `device-tests.md`.
8. Sharing 6 GB from a phone. Test: the native side copies in blocks; with a real phone only: `device-tests.md`.
9. Strange names of pages and videos. Test: `page.rs` strange titles; `gift.rs` names are never read as a page; `test/saver`.
10. "Friday" on a Friday, midnight, changing clocks, travelling. Test: `time.rs` two hundred ways to say when, clocks that change and travelling; `remind.rs`.
11. A hidden thing leaves no trace. Test: `engine.rs` hiding leaves no trace.
12. Mobile data. Test: `missed.rs` big things wait for Wi-Fi and all for a charger.

## By group

- **L1**
  - There: paging, rebuild, 100,000 things, odd sizes, growing file, crash test.
  - Added now: a file taken in is never swept, two files of one name at once.
- **L2**
  - There: three devices, joining, `gone`, own relay, broken frames.
- **L3**
  - There: random freeing, `../x` refused, whole folders.
  - Added now: 100,000 files, circles.
- **L4**
  - There: ranges, wrong token, second core.
  - Added now: the whole app in `integration_test/app_test.dart`.
  - Not there, and why: start under 300 ms: `tool/measure.dart`.
- **L5**
  - There: pipes, exit codes, home.
- **L6**
  - There: pause and resume many times.
  - Added now: battery and Wi-Fi.
  - Not there, and why: a night in the background: a real phone.
- **A1 to A3**
  - There: drops, share, saver with recorded answers, pages.
  - Not there, and why: 6 GB on a phone: a real phone.
- **A4, A5**
  - There: loop, order, colours, shortcuts.
  - Not there, and why: pasting into another app's field: `packaging` smoke tests and real systems.
- **A6**
  - There: paper in 20 scenes, scans with words.
  - Added now: words while recording.
- **A7**
  - There: slow writing, renames, own folder refused.
  - Added now: 5,000 files at once.
- **W1**
  - Added now: amounts of a receipt beside their words.
  - Not there, and why: reading once with two devices is in `more.rs` only for rules.
- **W2**
  - There: parts of a sound, nonsense lines.
  - Not there, and why: a spoken sentence needs the models for speech, 697 MB, which tests do not download.
- **W3, W4**
  - There: 200 phrases, receipts, sums, filters.
- **W5**
  - There: 100,000 vectors.
  - Not there, and why: 40 searches with the real model: needs the 118 MB model.
- **R1 to R3**
  - There: repeats, missed week, done elsewhere, old things.
  - Added now: counts, who rings.
- **T1 to T6**
  - There: each step, videos, sentences, gifts, rules, plugins.
  - Added now: pinned stays when a rule removes.
  - Not there, and why: translating with a real model: needs the 100 MB model.
- **P1 to P4**
  - There: trace, PIN, backup stopped anywhere, exports in 3 languages.
  - Added now: the key of another chat, exports as zip.
- **Z1**
  - Added now: `storm.rs`: 4 processes, really killed, links cut, one with a small limit.
  - Not there, and why: a truly full disk needs a disk of its own.
