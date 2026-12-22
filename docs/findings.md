# Findings

What real machines and libraries did, with the date, system version and steps. Facts here win over
the spec's platform tables.

## Already checked

- The Dart packages in `docs/architecture.md` resolve together on Flutter 3.50.3 and build together into a Linux app.
  It needed these system packages: `libgtk-3-dev ninja-build libmpv-dev libsecret-1-dev libayatana-appindicator3-dev
  libwebkit2gtk-4.1-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev`.
- The Rust libraries there compile on Rust 1.97 on Linux.
- `reference/core` passes its 8 tests: pairing by QR and by digits, syncing through a Home device, any order of changes, going on with a stopped
  file, one file from two devices, removing a device, search. All on one computer. Never tried between two networks or through a relay.
- `reference/saver` passes its 24 Rust and 6 Python tests on Linux. It comes from yfdm, whose builds use it on all five systems.
- `reference/smart` ran on Linux with a plain processor:
  - Words: a drawn receipt, turned 3 degrees, 6 of 6 lines found in 20 ms, with "2.40" read as "2,40". So numbers must accept both.
  - Speech: 13 seconds of an old recording in 1.6 seconds, every word right.
  - Meaning: "lease agreement" found the rent contract, "Zahnarzt" the dentist, "how do I get online there" the Wi-Fi note. "that
    pasta video" put the Wi-Fi note 0.002 above the pasta. So meaning only adds to word search and never replaces it.
  - Pictures: cat, bee and receipt found from words. "something to drive" put a receipt 0.002 above the car, and a search for something that
    is not there still gives a first place. So weak finds go under "Might fit too", or are left out.
  - Translate: English to German, right words, but given two sentences at once it left one out. So one sentence at a time.
- `pro_video_editor` edits on Android, iOS and macOS only. That is why Windows and Linux use `ffmpeg`.

## To prove first

- iroh between two real networks, and an iPhone coming back from the background (L6).
- Putting a copy on the Android clipboard while another app is in front (A5). Google's own texts do not agree on whether it is allowed. If it is not:
  a notification with "Copy".
- The app group shared by the iPhone app, share sheet, keyboard and widgets after sideloading with a free Apple ID (A1).
  Tools may give the group another name: look for `ALTAppGroups` in the app's Info.plist first. If no group exists: the share sheet hands text and links
  over through a `yfme://` link, as in `reference/saver/ios`, and files say "Open yfme and drop it there".
- Watching the clipboard on GNOME with Wayland (A4). No sign of support for it was found.
