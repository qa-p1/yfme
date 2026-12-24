# The screens against the spec

Read on 23 December 2026: section "Screens" and "What yfme says honestly" of `docs/spec.md`, sentence by sentence, followed in the code to the
command of the core or the class for the system. "Kept" means that the code does it and a test or the code itself shows it. It does not mean
that it was seen on a real phone, Mac or Windows PC: that list is `docs/device-tests.md`.

The keyboard, the bubble, the tile, the widgets and the share sheet themselves are native and were not read again here, and neither was the
command line. What only the core does (syncing, sealing, what a phone keeps, what a backup holds) was followed to its command or question and
not further.

"Now" was missing or half there and was built with this audit. "Open" still is.

## The chat

- **Welcome until set up, Start, another device**: Kept. Where: `chat/welcome.dart`, setting `set_up`, `app/router.dart`.
- **First: reel with the phone's own share sheet, photos, note, old chats, computer; each goes, all after the third thing**: Kept. "Bring in old chats" goes with the third thing, not by itself. Where: `chat/first.dart` `waysLeft`.
- **Wordmark, number of devices, menu, search, chips, chat, box**: Kept. Where: `chat/chat.dart`.
- **Newest below, by day, "Show yesterday", more when scrolling up**: Kept. Where: `ui/thing_list.dart`, `core/live.dart` `PageOf`.
- **What it is, note, when, where from, how many have it, the tide**: Kept. Where: `ui/thing_card.dart`, `ui/thing_body.dart`.
- **Tap, long press, swipe right to remind, left to pin**: Kept. Where: `chat/kinds.dart`, `chat/swipe.dart` (also for screen readers).
- **Box: write, Enter, paste, hold the mic, plus, links saved**: Kept. Where: `ui/drop_box.dart`, `chat/box.dart`, `system/recorder.dart`.
- **Copies of an hour in one line, a switch hides them**: Kept. Where: `ThingList` `_Copies`, setting `clip_lines`.
- **Sums with units and currencies, the date of the rates**: Kept. Where: core `sums.rs`, `ThingBody._sum`.
- **Kinds: group of photos, page, voice, event, list, receipt, folder, place, code, sum**: Kept. Where: `ui/thing_body.dart`.
- **Drop: every way in**: Kept. Camera hides on computers, which have the scan from pictures. Where: `chat/drop_ways.dart`, `system/pick.dart`.
- **Send it to, hide it, remove after a day, for what is dropped next**: Kept. A choice made for a film of the screen is used up by it: now. Where: `system/next_drop.dart`.
- **A computer that is the Home device too can still be sent to and opened on**: Now. It was left out of all lists as if it had no screen. Where: `Screened.hasScreen`, `DeskShell._screen`.
- **Several picked together are one group with one note**: Kept. Where: `_GroupSheet`.
- **Record screen in yfme: Android, Windows, macOS, X11**: Kept. Where: `system/screen_recorder.dart`.
- **Record screen in yfme: Wayland**: Now for Hyprland, Sway and others, when `wf-recorder` or `wl-screenrec` is installed. GNOME and KDE: their own recorder is opened. Where: `waylandRecorder`.
- **iPhone: "It lands here when you stop", the newest recording is taken**: Now. Only the sentence was there. Where: `system/camera_roll.dart` `awaitScreen`.
- **Hold: preview, all actions, words, where it is, several at once**: Kept. Where: `chat/hold.dart`, `chat/hold_sheets.dart`.
- **Printing**: Now. Only a rule could print. Where: `Print it` in Hold, `PrintThing` and `do: print`.
- **Menu with live numbers**: Kept. Where: `chat/menu.dart`.
- **Search while typing, why it was found, jump to a second**: Kept. Where: `find/search.dart`, `ui/hit_row.dart`.
- **Means the same, plain sentences as chips that go away, nothing found**: Kept. Where: same, core `query.rs`.
- **"last week" begins on the person's first day**: Open, core: without a choice in Settings the core always begins on Monday; the calendar and Settings go by the region. Where: core `Context.sunday`.
- **Library: tabs, layouts, sort, how many devices**: Kept. Where: `find/library.dart`.
- **Collections: own, sorted, codes gone after an hour, map, new, rename, colour, order, remove**: Kept. Where: `find/collections.dart`, `collection_sheets.dart`, `sorted.dart`, setting `codes_after`.
- **Collection: filters, two switches with the size**: Kept. Where: `find/collection.dart`.
- **Days: calendar, the things, one old thing, Open, Let it go**: Kept. Where: `find/days.dart`, `ui/old_card.dart`.

## One thing

- **Share: at once, title, note, collections, reminder, devices, size when known, closing keeps nothing**: Kept. Where: `thing/share.dart`, `system/share_in.dart`.
- **The last share's collection first**: Kept. Where: `share/choices.dart` `PutIn`: the newest of the last 60 things that is in one.
- **Reel: offline, loops, caption, creator, sound, note, collections, tabs, jump to words**: Kept. Where: `thing/reel.dart`, `reel/found.dart`, `system/film.dart`.
- **Add to shopping**: Kept. Where: `thing/shopping.dart`: one list, nothing twice.
- **Open on PC at the same second**: Kept. Where: `DoOn` with `ms`, `app/events.dart`, `ReelPage.ms`.
- **Photo: zoom, next, words marked, facts, copy, edit, PDF, share**: Kept. Where: `thing/photo.dart`, `photo_facts.dart`.
- **Warn me before the warranty ends**: Kept. Where: `WarrantyRow`: a month before, or a day before in its last month.
- **Link: clean text, pictures, minutes, marks, notes, live page, text size**: Kept. Where: `thing/link.dart`.
- **Voice: wave, speed 1 to 2, words, what was found**: Kept. Where: `thing/voice_play.dart`, `voice_record.dart`.
- **Recording goes on with the screen off**: iPhone: kept, background mode `audio`. Android: `Voice.kt`. Where: `system/recorder.dart` `HoldsMicrophone`.
- **Note: all kinds of lines, saved while typing, two devices**: Kept. Where: `thing/note.dart`, core `versions.rs`.
- **The earlier one is under Older versions**: Now. The page was there, nothing led to it from the thing. Where: `Older versions` in Hold leads to `/history?thing=`.
- **File: where, inside, Get for one, opens before it is here, moved original**: Kept. Where: `thing/file.dart`, `file_inside.dart`.
- **Edit: all tools, size before and after, original kept**: Kept. Where: `thing/edit/**`.
- **Scan: edges, steady, corners, cleaned, one PDF with words, codes**: Kept. Where: `thing/scan.dart`.
- **Tablet: chat beside a thing or a drawing, pressure, palm, undo, straight shapes**: Kept. Where: `chat/beside.dart`, `ui/pen_canvas.dart`.
- **Tablet: drag things out to other apps and in from them**: Now. Where: `system/drag_out.dart`, `Drags.kt`, `Drags.swift`.

## Everything else

- **Clipboard: last copy, all kinds, filters, search, pins, paste in order, 30 days, secrets, named apps**: Kept. Where: `more/clipboard.dart`, core `clip/`.
- **Remember: coming up, to-dos, for later**: Kept. Where: `more/remember.dart`.
- **"Bring back old things", one a day**: Now. On a phone the switch did nothing. Where: `_OldOne`.
- **Remind: as you say it, place, On my PC, repeats, rings here first, done on all, three answers**: Kept. Where: `more/remind.dart`, `system/notify.dart`, core `remind.rs`.
- **Transfers: speed, way, pause each and all, why and the button, two switches**: Kept. Where: `more/transfers.dart`.
- **A big file over the public relay waits for "Send it anyway"**: Now by that name. The button said "Now". Where: same.
- **Devices, Device: state, seen, open, ring, what goes there, Home, space, rename, remove**: Kept. Where: `more/devices.dart`, `more/device.dart`.
- **Pair: three tabs, nearby, three wrong codes, 5 minutes, both chats**: Kept. Where: `more/pair.dart`, `app/events.dart`.
- **Storage: what for, keep, limit, free up, saved twice**: Kept. Where: `more/storage.dart`, `more/twice.dart`.
- **Friend: same Wi-Fi, far away**: Kept. Where: `more/friend.dart`, core `gift.rs`.
- **Rules, folders, camera, plugins, command line, how often, try**: Kept. Where: `more/rules.dart`, `rule_edit.dart`, `watched.dart`.
- **Hidden: opens, locks when left, lock all, blur, PIN**: Kept. Where: `more/hidden.dart`, `app/lock.dart`.
- **History: days left, bring back, see and compare notes**: Kept. Where: `more/history.dart`, `more/versions.dart`.
- **Older versions of files: see, compare**: Now. A file showed only its name and size. Where: `VersionsSheet._see`.
- **Settings, text size on the page, what speech downloads**: Kept. Where: `more/settings.dart`.
- **A computer's disk that is not encrypted is said**: Now. Where: `system/disk_lock.dart`, Settings, Private.
- **Sites: on the site itself, the saver's date, Check**: Kept. Where: `more/sites.dart`, `more/site_page.dart`.
- **Backup, words, restore, bring in, take out**: Kept. Where: `more/backup.dart`, `restore.dart`, `bring_in.dart`, `take_out.dart`.
- **A backup at night, or a printer, that failed is said**: Now. Both events went nowhere. Where: `app/events.dart`.
- **Fourteen days without a backup (plan)**: Now, once for each backup, on the device that makes them. Where: `chat/keep_safe.dart`.
- **Extras on each phone**: Kept. The Android widget had no line: now. Where: `more/extras.dart`.

## Computer

- **Sidebar, devices, tray, the hint the first time, keyboard**: Kept. Where: `desk/frame.dart`, `app/desk_shell.dart`.
- **PCPair: QR, digits, start without a phone**: Kept. Where: `more/pair.dart` `_wide`.
- **PCChat: side panel, Ctrl K, drag out with fetching, Continue on phone, Show file**: Kept. Where: `chat/beside.dart`, `system/drag_out.dart`.
- **PCLibrary: by what is in a picture, Might fit too**: Kept. Where: `find/library.dart`.
- **PCDrop: every device or one, folders whole**: Kept. Where: `desk/drop_target.dart`.
- **PCPicker: all its keys**: Kept. Where: `desk/picker.dart`.
- **PCPopup: over any app, tray, drop on it**: Kept. Where: `desk/popup.dart`.
- **PCDevices, PCRules, PCRemember, PCSettings**: Kept. Where: `more/**`.

## What yfme says honestly

- **A reel that cannot be saved keeps link, picture and note, Try again**: Kept. Where: `thing/saving.dart`, `ThingBody`.
- **iPhones sync mostly while open**: Kept. Where: `more/extras.dart`.
- **Relays are slow, big files wait**: Kept, with the button named above. Where: `more/transfers.dart`.
- **Every permission when it is first needed, after one sentence that says why**: Now for notifications (`more/remind.dart`) and for the place of a reminder (`more/remind.dart`, `more/place_sheet.dart`): they asked without a word, and the map asked as soon as it opened. Where: `ui/explain.dart`; microphone `chat/box.dart`, `thing/voice_record.dart`; camera, contacts and place `chat/drop_ways.dart`, `thing/scan.dart`; files `more/backup.dart`; photos `more/watched.dart`.
- **One device and no backup: after a week, once**: Now. Where: `chat/backup_note.dart`, `backup_note` in the core.

## Closed since

- **Dragging on tablets.** `Drags.kt` and `Drags.swift` with `system/drag_out.dart`. Android: a finger holds a card for a moment and moves on; what is
  dropped goes through `Incoming` like a share. iPad: the system lifts what is held, so yfme tells it what lies under the finger as soon as the
  finger comes down; what is dropped goes through the Inbox. Compiled by CI, not tried on a tablet.
- **Recording on Android with the screen off.** `Voice.kt`, a service of the type `microphone`. Not tried on a phone.
- **The first day of the week in the core**: `Habits.sunday` in `time.rs`, by the region of the device's language, with the same list as the app.

## To look at on real devices

- iPhone: Record screen in Drop, start it from Control Centre, stop, open yfme: the film is there once. The films are told from others by their
  name, which begins with `RPReplay`.
- Windows with and without BitLocker, a Mac with and without FileVault: the line in Settings, Private, and where its button leads.
- Hyprland with `wf-recorder`, one screen and two.
