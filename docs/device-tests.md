# Checks that need a real device

Everything that was built but could not be tried without the device. Each entry says what to do, what should happen, and where to look when it
does not. Take an entry away when it was tried and works: whatever is left is named in the text of the release as not tried
(`tool/release_text.py` reads the titles).

"The log" is Settings, About, What happened last, Copy. No link, name, code or cookie may be in it, in any of these.

## Android

### 1. The first start

1. Install the APK for arm64 on Android 13 or later. Open it: the welcome page, then the chat.
2. Install a newer one over it. The chat is still there. If Android refuses, the two were signed with different keys: `YFME_KEYSTORE_B64` and its three
   companions are not set as secrets of the repository.

Look at: `android/app/build.gradle.kts`, `lib/app/boot.dart`.

### 2. Sharing into yfme

1. yfme closed. Share a reel from Instagram, then a photo, then five photos, then a PDF from Files. Each time a small sheet comes over that app, and
   Done goes back to it. All are in the chat.
2. The same with yfme open behind it. Open yfme afterwards: the chat is there and answers, not a white page.
3. Share, and open yfme from its icon while the sheet is still there. Then the other way round.
4. A device of yours is offered at the top of Android's share sheet. Choosing it sends to that device.

Look at: `ShareActivity.kt`, `Shares.kt`, `Yfme.kt` (one engine for both), `lib/system/share_in.dart`.

### 3. The clipboard

1. The tile "Paste to all devices": add it to the top panel, copy a text in a browser, press it. The text is on the other devices, no window stays.
2. Copy a password in a password manager and press the tile: "That is marked as secret, so it stays only here."
3. The bubble: switch it on, allow drawing over other apps, copy, press the bubble: Send what I copied, Drop something, Hide the
   bubble. Drag it to the other side. Switch it off: it is gone.
4. Copy a picture from the list in yfme and paste it in a chat app and in a notes app.
5. Copy on the computer. A text copied there can be pasted on the phone.

Look at: `PasteTile.kt`, `ClipActivity.kt`, `Bubble.kt`, `Clip.kt`, `lib/system/phone_extras.dart`.

### 4. The yfme keyboard

1. Switch it on in Android's settings from Phone extras. It shows what was copied, what is pinned, and reels, and has letters to search. Choose one in a chat
   app: it is written there. A reel goes in as a file where the app takes files, and as its link elsewhere.
2. Switch to it in a password field: it shows nothing of the chat.
3. A thing that was hidden in yfme is not in it any more.

Look at: `YfmeKeyboard.kt`, `KeysView.kt`, `lib/system/keyboard.dart`.

### 5. Codes from text messages

1. Switch it on. Newer Androids may refuse the permission for an app that did not come from a store, until it is allowed on the app's page in the
   settings: the three dots, "Allow restricted settings". Write down from which version on.
2. Have a code sent to you with yfme closed. It is on the computer's clipboard within some seconds, leaves the clipboard after a minute and the chat after an
   hour.
3. A message with an amount or a phone number and no code does nothing.

Look at: `CodesReceiver.kt`, `Codes.kt`.

### 6. Reminders

1. One in 2 minutes: with the phone locked, with yfme swiped away, and after a restart. Press each button. The computer goes quiet too.
2. Refuse notifications, refuse exact times: Remember shows a card, and Allow leads to the right page.
3. Leave the phone alone for a night with "Keep up in the background" on and off. One set for the morning rings on time.

Look at: `lib/system/notify.dart`, `Notices.kt`.

### 7. A reminder at a place

1. "When I get home". The system asks twice. Refuse the second: the sheet says that it rings only while yfme is open.
2. Allow it, close yfme, walk away and come back. It rings within a few minutes. The same after a restart of the phone.
3. The same with location switched off in Android for a while in between: it rings the next time after it is on again.

Look at: `Places.kt`, `lib/system/places.dart`.

### 8. Recording the screen

1. Start it, choose one app, then the whole screen, with sound and without. The notice has Stop. The video is in the chat and plays.
2. Turn the phone while it records. Lock it: the recording ends and is kept.

Look at: `Film.kt`, `lib/system/screen_recorder.dart`.

### 9. The widget

1. Put it on the home screen. It shows what was copied last on any device, and Drop, Find and Record open their pages.
2. Copy something secret on the computer: it never shows. With a lock on yfme, look what the widget shows.

Look at: `LastWidget.kt`, `lib/system/widgets.dart`.

### 10. Staying connected

1. Switch on "Keep up in the background" in Phone extras. yfme's quiet notice is there. Leave the phone for an hour with the screen off, then drop on the computer: it is on the phone within a
   minute.
2. Some makers end apps anyway (Xiaomi, Samsung, Huawei, OnePlus). Note which ones do and after how long.

Look at: `Phone.kt` (`Staying`), `lib/system/background.dart`.

### 11. Backup to a stick

1. Back up to a USB stick, pull it out halfway, put it back: it goes on. Restore from it with the password, and with the words.
2. Bring in, "Any folder": choose a folder of 1,000 files. All come in, and memory stays normal.

Look at: `lib/more/backup*`, `Copies.kt`.

## iPhone and iPad

### 12. Installing without a store

1. With AltStore or SideStore add the source from the release and install. Then once with Sideloadly and the app file alone.
2. It starts, and starts again after a day. Four app ids were used: the app, share, keyboard and widgets.
3. In the settings of the tool, "keep extensions" has to be chosen, or the share sheet, the keyboard and the widgets are missing.

Look at: `tool/altstore.py`, the iPhone job in `.github/workflows/build.yml`.

### 13. The common folder of the app and its parts

1. Installed as in 12, share a photo into yfme, open yfme: it is in the chat. If not, the tool gave the group another name and yfme did not find it.
2. The keyboard and the widgets show things too. They read the same folder.

Look at: `ios/Shared/Group.swift`.

### 14. Sharing into yfme

1. Share a reel, five photos, a video of 1 GB and a page from Safari, with yfme closed and open. The sheet says that it is kept. All are in the
   chat when yfme is opened.
2. A post: the link and the text come as one thing.

Look at: `ios/ShareExtension/`, `lib/system/share_in.dart`.

### 15. The keyboard and the widgets

1. Add the keyboard in Settings, allow full access. It shows what was copied, what is pinned, and reels. Without full access it says what is missing.
2. Add both widgets. The last copy is there within some minutes, and never a secret one. Drop, Find and Record open their pages.

Look at: `ios/KeyboardExtension/`, `ios/WidgetExtension/`, `lib/system/{keyboard,widgets}.dart`.

### 16. The paste button

1. Copy a text in Safari, open yfme: the paste button is there, and pressing it puts the text in the chat with no question from iOS.
2. Only opening yfme never makes iOS show "pasted from".
3. The paste button stands right over the box, with the keyboard open and without. The name and the menu stay free. It goes as soon as
   something is written.

Look at: `ios/Runner/PasteOffer.swift`.

### 17. Reminders and places

1. As 6 and 7. iOS keeps 20 places, so with more than 20 the nearest ones count: walk to one that was far away when it was set.
2. Set more than 64 reminders. The nearest ring, and after opening yfme the next ones are planned.

Look at: `ios/Runner/Places.swift`, `lib/system/notify.dart`.

### 18. Photos in iCloud

1. Turn on "optimise storage" on the phone. Drop a photo that lies only in iCloud: it is fetched, and the card says so meanwhile.
2. The camera roll with 10,000 photos opens at once and scrolls well.
3. Drop a photo of a sign in Russian or Chinese, taken as HEIC and held sideways. After a minute its words are found, and "Words found" marks them at their places.
4. Edit that photo, make a PDF of it, and send it to a friend: the file at the friend's names no place.

Look at: `ios/Shared/Words.swift`, `lib/system/plain_picture.dart`.

## Every phone

### 19. Camera and scanning

1. Refuse the camera: Type code opens and says why. Allow it in the settings and come back: Scan shows a picture.
2. Scan a page upright and sideways, by day and in the evening. The edges are found, and the grey picture stands upright.
3. Scan a QR code of a Wi-Fi, a link and a contact.

### 20. Voice notes

1. Record a minute, switch the screen off for ten seconds of it. All of it is there. A call that comes in pauses it.
2. The words of it can be searched after a while, without a network.
3. Android 14 or later: start a voice note and throw it away at once, ten times in a row, also for the first time after the permission was given. yfme
   does not end, and no notification stays.
4. Android: swipe yfme away while it records. The notification stays with its clock, and a tap on it leads back to the note that still goes on.

Look at: `Voice.kt`, `lib/system/recorder.dart`.

### 21. Writing with the phone's own keyboard

1. A note with suggestions switched on: words are not doubled. The delete key at the start of a line joins the lines.
2. Japanese or Korean, where a word is put together first.
3. A pen with pressure, its other end, and the palm on the glass. Handwriting is found by its words.

### 22. Photos, sound and large files

1. Zoom into a photo of 48 megapixels with two fingers. It stays sharp and smooth.
2. Edit a photo and a video of two hours. Trim it: it is quick, and the original stays.
3. Open a PDF of 300 pages, search it.
4. Open a file in another app, and send one to another app.

### 23. Finger and face

1. Lock yfme with it. Right, wrong, cancelled, and none set up in the system.
2. The picture of yfme among the recent apps is empty while it is locked.

## Every computer

### 24. The shortcuts

1. Each one over another app: how fast it shows (150 ms), where on two screens with different sharpness, and that pasting lands in the app below. Esc
   gives that app its focus back.
2. Change one to a shortcut that another program has, then to a free one, and press it.

Look at: `lib/desk/`, `lib/system/windows.dart`.

### 25. The window and the tray

1. Close it, open it from the tray, quit while something moves. Start yfme again while it runs: its window comes, no second one.
2. Start with the computer on and off, then restart. It starts without a window.

### 26. Dragging in and out

1. Into yfme: a folder, several files, a link from a browser. Let go over "Only my phone". Press Esc while dragging.
2. Out of yfme: a photo to the desktop, a file into a mail, three chosen ones into a folder. One that is only on the phone is fetched first and then
   can be dragged. A link goes out as its address, a note as its text.
3. Right after dragging out, one click on something else in yfme works. On Linux the system may keep back that the button was let go, and the first click
   does nothing.
4. Dragging something of yfme over its own window and letting go there does nothing.
5. Android tablet with another app beside yfme: hold a card for a moment and move on. It hangs on the finger with its name and can be dropped there. Hold
   without moving, or let go: what can be done with it opens, as on a phone. Hold a photo in the other app and drop it into yfme: Share opens with it.
6. iPad the same way. The card lifts by itself. Hold without moving and let go: what can be done with it opens, once and not twice. Do it once letting go
   while the card still rises, and once two seconds later.
7. What hangs on the finger on an iPad is the picture of the card, not an empty box. A link dropped into Notes and into a text field is its address.
8. Into yfme on an iPad: a picture and marked words from Safari come as a picture and as words, a contact as a card, a video of 1 GB from Files whole. Drop
   two things one after the other: Share asks about both. Go to another app and come back: it does not ask again. On an iPhone nothing lifts.

Look at: `lib/desk/`, `lib/system/drag_out.dart`.

### 27. Screenshots and recording

1. On each system, on the second screen, and with a scale other than 100%.
2. Record a window and the whole screen, with sound. On Wayland the system asks what to record.

### 28. "Send to yfme" in the file manager

1. Switch it on in Settings. Right-click a file, five files and a folder, one of them with a space and an apostrophe in its name. All arrive.
2. Switch it off: it is gone. With yfme closed it works too.

Look at: `lib/system/computer.dart`.

### 29. Moving the files to another disk

1. Move them, and pull the disk out halfway. Nothing is lost, and yfme says where they are.

### 30. yfme: links

1. Open the site with a code from another device and press "Open yfme". The computer's yfme opens, with one already running too, and no second one starts.

Look at: `lib/system/{links,computer}.dart`, `lib/app/run.dart`.

## Windows

### 31. The installer

1. Install on a Windows without Visual Studio, for a person without administrator rights. It starts, and `yfme list` works in a new terminal.
2. Install a newer one while yfme runs in the tray: it is ended and replaced.
3. Uninstall. The right-click entry, the start with Windows, the `yfme:` link and the terminal's path are gone. It asks before it removes the chat, and No is
   chosen already.

Look at: `windows/installer.iss`.

### 32. Windows Hello and text recognition

1. Lock with Windows Hello: right, wrong, cancelled.
2. The text in a screenshot is found. With Russian, Japanese or Chinese among the languages of Windows also text in it, and the marks stand at their places,
   on a photo that was held a little crooked too.

Look at: `windows/runner/words.cpp`.

## macOS

### 33. The first start on a Mac

1. Open the disk image, drag yfme to Applications, open it. macOS refuses. Settings, Privacy and Security, Open Anyway. Once on Apple silicon, once on
   Intel.
2. Command Q, a click on the Dock, Touch ID.
3. Settings, "Paste into other apps", Allow: macOS asks and leads to Accessibility, where yfme is on the list. After that the picker pastes by itself, and
   the row is gone.
4. A picture with Russian or Chinese words is found by them, and "Words found" marks them at their places.
5. Choose text in Safari, then the menu Services, "Send to yfme": it is in the chat. If the entry is missing: System Settings, Keyboard, Services.

Look at: `macos/Runner/AppDelegate.swift`, `macos/Runner/Info.plist`.

## Linux

### 34. The packages

1. The .deb on Ubuntu 24.04 and Debian 13, the AppImage on Fedora and Arch, the .tar.gz on one of them. yfme starts and a video plays with sound.
2. The AppImage on a system without mpv: a window says what to install.
3. The program alone on a Raspberry Pi with a 64-bit system: `yfme home` shows a code, and a phone can scan it. Restart the machine with the unit of
   `docs/home.md`: it is there again, with the limit it had.

Look at: `packaging/linux/`, `rust/cli/src/home.rs`.

### 35. Desktops

1. GNOME, KDE and one of Hyprland or Sway: the tray, the shortcuts, copying pictures, the picker's place on the screen. GNOME needs its extension for the
   tray.
2. Without GeoClue "I am there now" says that nobody knows, and the map can still be moved.

## Two devices

### 36. Pairing

1. Phone and computer on one Wi-Fi: scan the code; the chat fills. Again with the six digits, and with a wrong code three times.
2. Show my code for more than five minutes: the code changes and still works. A Mac scans with its camera.
3. Scan the code with the phone's camera instead of yfme: the site opens and leads into yfme.

### 37. Finding each other

1. On the same Wi-Fi without internet a photo goes over within seconds. An iPhone asks once whether yfme may look on the network.
2. The phone on mobile data, the computer at home: the same. A file of 5 GB, with a change from Wi-Fi to mobile data in the middle.
3. Let the phone or the computer sleep for an hour in the middle of a file of 48 GB, and switch a VPN on and off. It goes on where it was.
4. Fill the phone until a file does not fit: yfme says so, loses nothing, and goes on when there is space.

### 38. Giving something to a friend

1. A phone without yfme on the same Wi-Fi scans the code: the file arrives in its browser.
2. The link on a yfme in another network: it works once.

## Saving links and videos

### 39. Python starts (each system)

1. Start yfme, wait 20 seconds, copy the log. It says `saver: yt-dlp <version> runs`.
2. If it says `Python did not start`: `lib/saver/extractor.dart`, `_python` and `_port`, and the `serious_python` step in `build.yml`.

### 40. One public link of each kind (Android, iPhone, one computer)

Share each into yfme from its own app: an Instagram reel, an Instagram post with several pictures, a TikTok, a YouTube video of ten minutes, a
YouTube Short, a SoundCloud song, a post on X with a video, a news article, a link to a PDF.

1. Share shows a title and picture within a few seconds, then the size. The card counts up and ends with the file.
2. The video plays with its sound, also with the network off. It loops, and plays while it still comes in.
3. The post has all its pictures, in order. The song is a sound with its cover. The article opens as text. The PDF opens.
4. Creator, caption and date are there, and Original opens the post.
5. If not: the log has `saver: not saved, <code>`. Look at `resolver.dart`, `_judge`.

### 41. A stop in the middle (Android, iPhone)

1. Save a video of more than 200 MB. At about half, swipe yfme away. Wait a minute, open it. It goes on near where it was and plays to the end.
2. The same with flight mode: the card says that it goes on by itself, and it does within a minute of having a network.
3. Remove a thing while it is saved: nothing of it is left under Storage.

### 42. Signing in (all but Linux)

1. Share a post that only followers can see. It says "The site wants you to sign in first." Sign in: the page closes by itself. Try again: it is saved. Do it with
   Instagram, X and Facebook. Google may refuse to sign in inside an app; most of YouTube needs none.
2. On a computer `cookies.txt` in the data folder belongs to you only. It is not in a backup, and not on another device.
3. Sign out, share another private post: it asks again.
4. On Linux instead: be signed in at the site in Firefox, choose Firefox under Sites. Try again saves it. The same with Chrome.

### 43. A computer helps

1. Sign in to Instagram on the computer only. Share a private post on the phone. It says that it needs a sign-in, and within a minute the reel is there on
   both.

### 44. Updating the saver (Android, iPhone)

1. Sites, Check. It says that it is the newest, or takes the new one and shows its date. Close and open yfme: the log names the same version.

### 45. Cutting and shrinking videos (all but Linux)

Take a video of 20 seconds with the device's own camera, held upright, with somebody clapping. On an iPhone leave HDR on.

1. Trim from second 5 to second 10. The new one is 5 seconds long, stands upright, and claps are heard when they are seen.
2. Shrink to 720. The size is within 15% of the one shown before. Colours look like the original, not grey.
3. As a GIF, 3 seconds: it moves, repeats, stands upright. Only the sound: it plays.
4. Start to shrink a video of 5 minutes and stop at once, and again at half. Nothing new is in the chat, and Storage has not grown.
5. The original still plays after each of them. A video from another app gets a small picture on its card.
6. On Windows do 2 with and without a graphics card's own driver. The log says when an encoder did not work.

Look at: `lib/system/films_system.dart` on phones and macOS, `lib/system/films_ffmpeg.dart` on Windows.

### 46. How fast it is (each device)

With a stopwatch or a filmed screen, best on a phone that is five years old, with a chat of some thousand things.

1. From touching the icon to the first page: one second at most. Scrolling the chat never stands still.
2. A text dropped on the computer is on the phone within a second in the same Wi-Fi, with yfme open on both. A copy too.
3. A file of 1 GB goes at least at 70% of what the Wi-Fi gives a plain copy.
4. A search shows its first hits before the finger is back at the screen.

Look at: `tool/measure.dart`, `docs/progress/Z2.md`.

### 47. Places in other maps (each device)

1. Drop a place. On its page press Show me the way, and take each of the maps in turn: the app opens where it is installed, and the browser where
   not, with the way from here to the pin. On Android "Another app" lets you choose.
2. Take Google Maps and leave "Always use the one I pick" on. The next time it opens at once. Settings, "Show the way in" changes it.
3. In Google Maps and in Apple Maps share a place to yfme. Its page says "Keep it as a place". The pin is where it was there.
4. Copy a place and send it to somebody without yfme: the link opens a map at the pin.

### 48. An @ in the chat, and the keyboard (Android, iPhone, iPad)

1. Write "@location home". A place named Home is in the chat, with the pin where you stand. "@location" alone opens the map.
2. Write "@reminder water the plants in 2 minutes". It rings.
   Write only "@" with the keyboard open: the list stands over the box, and what is written stays in sight. Scroll the list: the
   keyboard stays.
3. With the keyboard open, on the chat, Search, Drop, a note and Settings: tap beside the text, and scroll. The keyboard goes each time. In a
   note, Bold and Checklist leave it open. Open another page while it is open, and come back: it stays closed.

### 49. Codes, Wi-Fi and contacts (Android, iPhone, Mac)

1. Scan a code: a link, a Wi-Fi code from a router, and the bars on a packet. Nothing opens by itself.
2. Drop a Wi-Fi. A phone without yfme joins it with its camera on the code.
3. Drop a contact. Call, Message and Mail open the phone's own apps. "Save to my contacts" offers to save it.
4. Music opens the files of the iPhone, without a question about the music library.

### 50. Shop cards, timers and the car (Android, iPhone, iPad)

1. Drop, Shop card: scan the bars of a real card. Open it with the screen bright and let a till or another phone's scanner read it.
   The number must be the same.
2. Write "@timer 1 minute" and lock the phone. It rings after a minute.
3. Outside, Drop, Parked car. Walk away and write "@directions car": the maps app leads back to it.
4. With a PIN set, Drop, Secret: it asks for the PIN, takes the words, and is locked again after it. The words are nowhere in the chat.

### 51. Telling it what to do (every device with a microphone)

1. Tap the microphone in the chat. The first time it offers the download. When that is done, tap again and say "Save my current location as
   home". The words appear while you speak, it ends by itself, and Home is in the chat. Write down how long it took after the last word.
2. Say "start a scan", "set a reminder", "take me home", "add milk and eggs to my shopping list", "open my clipboard", "undo that", each after a tap.
3. In a street, in a car and beside music: it ends after the last word, and does nothing when nobody speaks.
4. Say a sentence that is no command: it stands in the box. Tap the cross while you speak: nothing happens.
5. Hold the microphone: it records a voice note as before.
6. Tap it, speak, and lock the phone: the microphone goes off, and the words are in the box.
7. Close yfme in the middle of the download: it goes on at the next start. Until it is done, the mic works with the small model.
8. Say it fast and carelessly, walking in a street: "yo save this place as home", "set a alarm for 2 hours", "remind me in twenty minutes to take
   the pizza out", "need milk and eggs". Write down what was understood wrong, word for word.

### 52. Deleting yfme and getting the chat back (Android and iPhone)

1. **Android 11 or later:** drop a note, a photo, a video and a PDF. Wait a minute. Backup says "In Documents/yfme" with a size. The files app shows the
   same files there, and the gallery does not show them a second time.
2. Open the PDF in another app from its page, and share the photo. Both work without a question from Android.
3. Delete yfme. If Android asks whether to keep the data, say no. Install it again. The welcome shows "Bring your chat back". Tap it, tap Open, allow
   the access on Android's page, go back, and bring it all back. Everything is there, and Backup goes on in the same folder.
4. The same once more, but tap Start first and drop a note. The chat says that a chat from before is on the phone. After bringing it back both are one,
   and `Documents/yfme 2` is gone.
5. The same once more, and keep the data when Android asks. The chat is there at once. The devices of before are asked about, and pairing works.
6. Update from 1.0.0 with several GB in the chat. The files move to `Documents/yfme` while yfme is used. Close it in the middle: it goes on at the next start.
7. **Android 7 to 10:** the chat says that there is one copy. Tap it, turn on "A copy that stays on this phone", allow the storage, then steps 3 and 4.
8. **iPhone:** under Backup turn it on, make a folder "yfme" under On My iPhone and pick it. The switch is on and says when it was saved. Drop something,
   start the phone again, drop something more. Backup shows the new time.
9. Pair a computer, rename the phone, then delete yfme and install it again. The welcome shows "Bring your chat back". Tap it. Write down whether the
   chat is there at once, or whether the iPhone asks for the folder again, and whether Files opens right at it. No password is asked for.
10. After that: the phone has the name from before, the computer shows one phone and not two, a note arrives there without pairing, and the switch
    under Backup is on without having been touched. The same on Android.
11. Delete `Documents/yfme` by hand while yfme is closed. yfme opens, says that the copy does not go on, and "Set it up again" helps. What only lay there is gone
   and is shown as not here.

### 53. Folders on an iPhone

1. Menu, Backup, "Pick a disk". Pick a folder under On My iPhone, then one in iCloud Drive, then one on a USB stick. After "Open" the page asks for a
   password each time, and the backup is made.
2. Start the phone again and tap "Back up": it goes on in the same folder without asking. The same with the stick plugged in after yfme was opened.
3. Drop, Folder: a folder with files in it comes into the chat whole.
4. Cancel the picker, and swipe it away: the page can be used at once, and the next tap opens the picker again.
5. In LiveContainer, with "Fix File Picker" off and then on: "Open" goes on. If it does nothing, cancel: yfme says which switch to turn on.

### 54. Voice notes on an iPhone

1. Record a voice note of ten seconds and play it at once, then from the chat, then after yfme was closed. It sounds from the first word to the last.
2. The same with headphones over Bluetooth, and with music playing: the music goes on after the recording.
3. Play a voice note that was recorded with the version before.
