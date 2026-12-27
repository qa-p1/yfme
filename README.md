<img src="assets/icon/icon.png" width="96" alt="yfme icon">

# yfme

**One chat with yourself, on every device.** Drop reels, photos, files of any size, links and notes, and find them again in seconds. Your devices talk to each other directly and sealed.

Free, open source, no account, no ads. Android, iPhone and iPad, Windows, Mac and Linux.

## What it does

- **Keeps anything:** share a reel or a link to yfme and the video itself is kept, with its creator and caption. Photos, files, voice notes, drawings, scanned pages and places go in the same chat.
- **On all your devices:** pair them by scanning a code. A computer that stays on can keep a full copy, as your Home device.
- **Finds it again:** by words, by the text in a photo, by date, place or kind, and by what is said in a video when you turn that on.
- **Copies between them:** copy on the computer, paste on the phone.
- **Reminds you:** at a time or at a place.
- **Does what you write:** type @ in the chat, like `@reminder call Mum tomorrow at 5`, `@location home` or `@list milk, eggs`.
- **Does what you say:** tap the microphone and say "save my current location as home" or "start a scan". It is understood on your device, after one download: 57 MB, or 641 MB more for a model that also understands mumbling and noise.
- **Works on it:** notes, drawings, photos, videos and PDFs.
- **Hands a thing to a friend:** with a link that works once.

## Get it

Take the file for your device from [Releases](https://github.com/qa-p1/yfme/releases). Each release says how to install it.

- **Android 7 or later:** `yfme-android-arm64.apk`, or `yfme-android-universal.apk` if it does not fit your phone. Allow your browser to install apps.
- **iPhone and iPad, iOS 15 or later:** `yfme-ios-unsigned.ipa`. It is unsigned, so it needs a sideloading tool: add `altstore.json` as a source in AltStore or SideStore, or open the file with Sideloadly. With a free Apple ID it has to be renewed every 7 days.
- **Windows 11, or Windows 10 22H2:** `yfme-windows-setup.exe`, or `yfme-windows-x64.zip` without installing. SmartScreen warns: press More info, then Run anyway.
- **macOS 13 or later:** `yfme-macos.dmg`. macOS refuses the first time: open System Settings, Privacy and Security, Open Anyway.
- **Linux (Debian 12, Ubuntu 22.04, Mint 21 or later):** `yfme-linux-amd64.deb`, `yfme-linux-x86_64.AppImage` or `yfme-linux-x64.tar.gz`. The last two need mpv and WebKitGTK from your system.
- **A Linux machine without a screen:** `yfme-cli-linux-x64.tar.gz` or `yfme-cli-linux-arm64.tar.gz`. Run `yfme home` and scan the code it shows.

yfme is built and tested by machines, and some things have not been tried on real devices yet. They are listed in [docs/device-tests.md](docs/device-tests.md). Keep a copy of anything you cannot lose somewhere else until you trust it.

## How it works

- **Flutter** draws every screen on every device.
- **A core in Rust** holds the chat, the files, syncing, search and the jobs that read and understand things. It runs inside the app.
- **It outlives the app:** on Android the chat and its files are kept in `Documents/yfme`, which stays when yfme is deleted. A new yfme offers to bring it back. On an iPhone you pick a folder for that once, under Backup. A paired computer keeps everything too. The copy on the phone has no password, so whoever can read the files of the phone can read it.
- **No server:** each device has the whole log of changes, and any device can bring any other up to date. The link between them is encrypted, straight or through a sealed relay.
- **The saver** (Python, with yt-dlp) gets the real video behind a link.
- **Reading and hearing** happen on your devices.

## Privacy

yfme has no account, no ads, no analytics and no server of ours. It connects only to these:

- **Your own devices:** always.
- **The iroh project's public relays and address service:** only while "Away from home" is on. They help your devices find each other and cannot read anything. You can use your own relay.
- **The site of a link you drop:** to save the video or the page.
- **Hugging Face:** when you turn on a feature that needs a model. The size is shown first.
- **The Python package index:** to update the video saver.
- **OpenStreetMap:** when you open a map.
- **The maps site of a short link:** when you make a place of a link from a maps app.
- **The European Central Bank:** once a day, after you have written a sum with two currencies.
- **The hosts a plugin names:** only if you add a plugin and allow them.

The full list is in [docs/spec.md](docs/spec.md#where-it-connects).

## A Home device

A computer that stays on can keep a full copy of your chat and hand it to your other devices. It can be the app or the `yfme` program without a window. See [A Home device](docs/home.md).

## Build it

You need Flutter 3.50.3, Rust 1.97 and Python 3.13 for packaging the saver. On Ubuntu, `.github/linux_packages.sh` installs the system packages.

```sh
export SERIOUS_PYTHON_VERSION=3.13
export SERIOUS_PYTHON_SITE_PACKAGES=$PWD/build/site-packages
export SERIOUS_PYTHON_APP=$PWD/build/python-app
flutter pub get
dart run serious_python:main package python/src -p Linux -r yt-dlp -r yt-dlp-ejs -r certifi --cleanup-packages
flutter build linux --release
(cd rust && cargo build --release -p yfme)
```

Swap `Linux` for `Android`, `iOS`, `Darwin` or `Windows` (and the matching `flutter build`). `YFME_FAKE=1 flutter run` runs the app on made-up data, with no second device.

Checks before a commit:

```sh
dart format --set-exit-if-changed lib test tool
flutter analyze
flutter test
dart run packages/yf_kit/tool/kit.dart check
cargo fmt --manifest-path rust/Cargo.toml --all --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
```

The rules are in [AGENTS.md](AGENTS.md).

## Where things are

- `lib/`: the Flutter app.
- `rust/core`: the chat, files, syncing, search and jobs. `rust/cli`: the `yfme` program. `rust/bridge`: joins the core to the app. `rust/saver`: saves videos.
- `python/`: the part of the saver that runs yt-dlp.
- `packages/yf_kit/`: the [design that all yf apps share](packages/yf_kit/README.md). It is not changed here.
- `site/`: the page that the code opens.
- `examples/plugins`: two example plugins.
- `docs/`: [what it does](docs/spec.md), [how it is built](docs/architecture.md), [design](docs/design.md), [plan](docs/plan.md), [plugins](docs/plugins.md), [what was found out](docs/findings.md) and [what needs a real device](docs/device-tests.md).

## The yf series

- [yfdm](https://github.com/qa-p1/yfdm): your fav download manager.
- [yfmp](https://github.com/qa-p1/yfmp): your fav music player.
- [yfme](https://github.com/qa-p1/yfme): your fav me, one private chat with yourself.
- [yfph](https://github.com/qa-p1/yfph): your phone as the hardware your computer is missing.
- [yfvp](https://github.com/qa-p1/yfvp): your fav video player.

## Licence

[MIT](LICENSE). The licences of what yfme is built on are in the app, under About.
