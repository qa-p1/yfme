# The plan's tests, and where they are

Groups L, A, W, R, T and P of `docs/plan.md`, compared with what is in `rust/**/tests`, the tests inside the modules, and `test/`.

## Easy to miss

| | What | Test |
|---|---|---|
| 1 | Stopped or full in the middle of writing | `log.rs` killed two hundred times, a recording taken right before a stop; `link.rs` go on after a stop, and one whose last piece was here without its name; `storm.rs` |
| 2 | Two devices free the same file | `keep.rs` the last copy stays; `storm.rs` |
| 3 | A clock that is years wrong | `log.rs` a change made after seeing a wrong clock still wins |
| 4 | A folder with 100,000 files, refused names, links in circles | `missed.rs` a folder with very many files and links in circles; `folder.rs` names that a system refuses |
| 5 | A device that was off for a year | `log.rs` removed long ago does not come back with an old device |
| 6 | The same copy again and again | `more.rs` copies go everywhere and never round |
| 7 | A copied password | `more.rs` (as 6), and `clip/` for the marks of each system. The marks themselves only on real systems: `device-tests.md` |
| 8 | Sharing 6 GB from a phone | the native side copies in blocks; with a real phone only: `device-tests.md` |
| 9 | Strange names of pages and videos | `page.rs` strange titles; `gift.rs` names are never read as a page; `test/saver` |
| 10 | "Friday" on a Friday, midnight, changing clocks, travelling | `time.rs` two hundred ways to say when, clocks that change and travelling; `remind.rs` |
| 11 | A hidden thing leaves no trace | `engine.rs` hiding leaves no trace |
| 12 | Mobile data | `missed.rs` big things wait for Wi-Fi and all for a charger |

## By group

| Part | There | Added now | Not there, and why |
|---|---|---|---|
| L1 | paging, rebuild, 100,000 things, odd sizes, growing file, crash test | a file taken in is never swept, two files of one name at once | |
| L2 | three devices, joining, `gone`, own relay, broken frames | | |
| L3 | random freeing, `../x` refused, whole folders | 100,000 files, circles | |
| L4 | ranges, wrong token, second core | the whole app in `integration_test/app_test.dart` | start under 300 ms: `tool/measure.dart` |
| L5 | pipes, exit codes, home | | |
| L6 | pause and resume many times | battery and Wi-Fi | a night in the background: a real phone |
| A1 to A3 | drops, share, saver with recorded answers, pages | | 6 GB on a phone: a real phone |
| A4, A5 | loop, order, colours, shortcuts | | pasting into another app's field: `packaging` smoke tests and real systems |
| A6 | paper in 20 scenes, scans with words | words while recording | |
| A7 | slow writing, renames, own folder refused | 5,000 files at once | |
| W1 | | amounts of a receipt beside their words | reading once with two devices is in `more.rs` only for rules |
| W2 | parts of a sound, nonsense lines | | a spoken sentence needs the 57 MB model, which tests do not download |
| W3, W4 | 200 phrases, receipts, sums, filters | | |
| W5 | 100,000 vectors | | 40 searches with the real model: needs the 118 MB model |
| R1 to R3 | repeats, missed week, done elsewhere, old things | counts, who rings | |
| T1 to T6 | each step, videos, sentences, gifts, rules, plugins | pinned stays when a rule removes | translating with a real model: needs the 100 MB model |
| P1 to P4 | trace, PIN, backup stopped anywhere, exports in 3 languages | the key of another chat, exports as zip | |
| Z1 | | `storm.rs`: 4 processes, really killed, links cut, one with a small limit | a truly full disk needs a disk of its own |
