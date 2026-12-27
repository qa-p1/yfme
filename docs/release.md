**One chat with yourself, on every device.** Drop reels, photos, files of any size, links and notes, and find them again in seconds on your phone, tablet and computer. Free, private, no account.

## What it does

- **Keeps anything.** Share a reel or a link to yfme and the video itself is kept, with its creator and caption. Photos, files of any size, voice notes, drawings, scanned pages and places go in the same chat.
- **Is on all your devices.** They talk to each other directly and sealed. Pair them by scanning a code. A computer that stays on can keep a full copy, as your Home device.
- **Outlives the app.** Deleting yfme from your phone does not delete your chat. On Android it stays in `Documents/yfme` and a new yfme brings it back; on an iPhone you pick a folder for it once. This copy has no password.
- **Finds it again.** By words, by the text in a photo, by date, place or kind, and by what is said in a video when you turn that on. All of it is worked out on your own devices.
- **Copies between them.** Copy on the computer, paste on the phone.
- **Reminds you** at a time or at a place.
- **Does what you write.** Type @ in the chat: `@reminder call Mum tomorrow at 5`, `@location home`, `@list milk, eggs`.
- **Does what you say.** Tap the microphone in the chat: "save my current location as home", "start a scan", "set a reminder". It is understood on your device, after one download: 57 MB, or 641 MB more for a model that also understands mumbling and noise.
- **Shows you the way** to a place in Google Maps, Apple Maps, Waze or the maps app you like.
- **Works on it:** notes, drawings, photos, videos and PDFs.
- **Hands a thing to a friend** with a link that works once.

Nobody counts what you do. yfme connects to your own devices, and to these: the site of a link you drop; the public relays and the address service of the iroh project, which help your devices find each other away from home and cannot read anything; Hugging Face, when you turn on a feature that needs a model, like speech into words; the Python package index, for updates of the video saver; OpenStreetMap, when you open a map; the maps site of a short link, when you make a place of it; the European Central Bank, once a day after you wrote a sum with two currencies; and the hosts a plugin names, if you add a plugin and allow them.

## Install it

- **Android 7 or later:** `yfme-android-arm64.apk`. Open it and allow your browser to install apps. If it does not fit your phone, take `yfme-android-universal.apk`.
- **iPhone, iPad, iOS 15 or later:** `altstore.json` or `yfme-ios-unsigned.ipa`. See below.
- **Windows 11, or Windows 10 with its last update (22H2):** `yfme-windows-setup.exe`. Windows does not know yfme and warns. Press More info, then Run anyway. Without installing: `yfme-windows-x64.zip`.
- **macOS 13 or later:** `yfme-macos.dmg`. Drag yfme into Applications and open it. macOS refuses the first time: System Settings, Privacy and Security, Open Anyway.
- **Debian 12, Ubuntu 22.04, Mint 21, or later:** `yfme-linux-amd64.deb`. Install it with `sudo apt install ./yfme-linux-amd64.deb`.
- **Other Linux as new as those:** `yfme-linux-x86_64.AppImage`. Allow it to run and open it. It needs mpv and WebKitGTK from your system, and says so when they are missing. To unpack yourself: `yfme-linux-x64.tar.gz`.
- **A Linux machine without a screen:** `yfme-cli-linux-x64.tar.gz`, `yfme-cli-linux-arm64.tar.gz`. Run `yfme home`, and scan the code it shows. More in the README inside.

The apps for Windows and Linux are for 64-bit Intel and AMD processors. For ARM, like a Raspberry Pi, there is the program without a window.

**iPhone and iPad.** Apple lets an app from outside its store in only with your own Apple ID; a free one is enough. In AltStore or SideStore add this source: `https://github.com/qa-p1/yfme/releases/latest/download/altstore.json`. Or open the `.ipa` with Sideloadly. Keep the app's extensions when the tool asks: they are the share sheet, the keyboard and the widgets. With a free Apple ID it has to be renewed every 7 days, and yfme uses 4 of the 10 app ids that Apple gives each week.

**One-time codes on Android.** If Android refuses the permission for text messages, open yfme's page in the Android settings, press the three dots and "Allow restricted settings". Then switch it on again.

**Is it the right file?** `SHA256SUMS.txt` has the checksum of each one: `sha256sum -c SHA256SUMS.txt --ignore-missing`.

## Not tried on a real device

yfme is built and tested by machines. These things were written with care, but nobody has done them with the real device in hand yet. The steps for each are in [docs/device-tests.md](https://github.com/qa-p1/yfme/blob/{tag}/docs/device-tests.md). Keep a copy of anything you cannot lose somewhere else until you trust it.

<!-- open tests -->
