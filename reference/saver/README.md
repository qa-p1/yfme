# Saver

yfdm's download code, the same author's app, with the same licence as yfme. Rename what says `yfdm` when it moves.

| Here | What it does | In yfme |
|---|---|---|
| `python/src/yfdm_service.py`, `main.py` | Asks yt-dlp what is behind a link. One JSON object per line over a local socket with a token. | `python/src/` |
| `python/tests/` | Tests, and `e2e_sites.py`, which saves from real sites | `python/tests/` |
| `rust/src/core/` | Downloads in several parts with going on after a stop (`http_dl`), HLS and DASH (`segments`), joining picture and sound without re-encoding (`mp4mux`), what a page holds (`scan`), JavaScript for YouTube (`js`), safe names (`names`) | `rust/saver/` |
| `rust/src/api/` | What the Dart side calls | Behind `saver_call` in `bridge` |
| `rust/third_party/rquickjs-sys` | QuickJS with bindings for phones. Its `YFDM.md` says why. | `rust/third_party/` |
| `dart/extractor.dart` | Starts the Python part and talks to it | `lib/saver/` |
| `dart/resolver.dart`, `options.dart`, `models.dart` | Decides what a link is, and the best format | `lib/saver/` |
| `dart/cookies.dart`, `sign_in.dart` | Sign-ins for sites | `lib/saver/sign_ins.dart`, `lib/more/` |
| `dart/downloads.dart` | How yfdm drives a job, for reading. yfme's list is the chat. | not copied |
| `ios/` | The share sheet, and how it opens the app | `ios/ShareExtension` |
| `android/` | Receiving shares, cookies, staying awake while saving | `android/…/` |
| `ci/build.yml` | A working build of all five systems with Python inside | `.github/workflows/build.yml` |

Python tests need `pip install yt-dlp yt-dlp-ejs certifi`.
