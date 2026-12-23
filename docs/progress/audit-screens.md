# The screens against the spec

Read on 23 December 2026: section "Screens" and "What yfme says honestly" of `docs/spec.md`, sentence by sentence, followed in the code to the
command of the core or the class for the system. "Kept" means that the code does it and a test or the code itself shows it. It does not mean
that it was seen on a real phone, Mac or Windows PC: that list is `docs/device-tests.md`.

The keyboard, the bubble, the tile, the widgets and the share sheet themselves are native and were not read again here, and neither was the
command line. What only the core does (syncing, sealing, what a phone keeps, what a backup holds) was followed to its command or question and
not further.

"Now" was missing or half there and was built with this audit. "Open" still is.

## The chat

| Promise | Where | Verdict |
|---|---|---|
| Welcome until set up, Start, another device | `chat/welcome.dart`, setting `set_up`, `app/router.dart` | Kept |
| First: reel with the phone's own share sheet, photos, note, old chats, computer; each goes, all after the third thing | `chat/first.dart` `waysLeft` | Kept. "Bring in old chats" goes with the third thing, not by itself |
| Wordmark, number of devices, menu, search, chips, chat, box | `chat/chat.dart` | Kept |
| Newest below, by day, "Show yesterday", more when scrolling up | `ui/thing_list.dart`, `core/live.dart` `PageOf` | Kept |
| What it is, note, when, where from, how many have it, the tide | `ui/thing_card.dart`, `ui/thing_body.dart` | Kept |
| Tap, long press, swipe right to remind, left to pin | `chat/kinds.dart`, `chat/swipe.dart` (also for screen readers) | Kept |
| Box: write, Enter, paste, hold the mic, plus, links saved | `ui/drop_box.dart`, `chat/box.dart`, `system/recorder.dart` | Kept |
| Copies of an hour in one line, a switch hides them | `ThingList` `_Copies`, setting `clip_lines` | Kept |
| Sums with units and currencies, the date of the rates | core `sums.rs`, `ThingBody._sum` | Kept |
| Kinds: group of photos, page, voice, event, list, receipt, folder, place, code, sum | `ui/thing_body.dart` | Kept |
| Drop: every way in | `chat/drop_ways.dart`, `system/pick.dart` | Kept. Camera hides on computers, which have the scan from pictures |
| Send it to, hide it, remove after a day, for what is dropped next | `system/next_drop.dart` | Kept. A choice made for a film of the screen is used up by it: now |
| A computer that is the Home device too can still be sent to and opened on | `Screened.hasScreen`, `DeskShell._screen` | Now. It was left out of all lists as if it had no screen |
| Several picked together are one group with one note | `_GroupSheet` | Kept |
| Record screen in yfme: Android, Windows, macOS, X11 | `system/screen_recorder.dart` | Kept |
| Record screen in yfme: Wayland | `waylandRecorder` | Now for Hyprland, Sway and others, when `wf-recorder` or `wl-screenrec` is installed. GNOME and KDE: their own recorder is opened |
| iPhone: "It lands here when you stop", the newest recording is taken | `system/camera_roll.dart` `awaitScreen` | Now. Only the sentence was there |
| Hold: preview, all actions, words, where it is, several at once | `chat/hold.dart`, `chat/hold_sheets.dart` | Kept |
| Printing | `Print it` in Hold, `PrintThing` and `do: print` | Now. Only a rule could print |
| Menu with live numbers | `chat/menu.dart` | Kept |
| Search while typing, why it was found, jump to a second | `find/search.dart`, `ui/hit_row.dart` | Kept |
| Means the same, plain sentences as chips that go away, nothing found | same, core `query.rs` | Kept |
| "last week" begins on the person's first day | core `Context.sunday` | Open, core: without a choice in Settings the core always begins on Monday; the calendar and Settings go by the region |
| Library: tabs, layouts, sort, how many devices | `find/library.dart` | Kept |
| Collections: own, sorted, codes gone after an hour, map, new, rename, colour, order, remove | `find/collections.dart`, `collection_sheets.dart`, `sorted.dart`, setting `codes_after` | Kept |
| Collection: filters, two switches with the size | `find/collection.dart` | Kept |
| Days: calendar, the things, one old thing, Open, Let it go | `find/days.dart`, `ui/old_card.dart` | Kept |

## One thing

| Promise | Where | Verdict |
|---|---|---|
| Share: at once, title, note, collections, reminder, devices, size when known, closing keeps nothing | `thing/share.dart`, `system/share_in.dart` | Kept |
| The last share's collection first | `share/choices.dart` `PutIn`: the newest of the last 60 things that is in one | Kept |
| Reel: offline, loops, caption, creator, sound, note, collections, tabs, jump to words | `thing/reel.dart`, `reel/found.dart`, `system/film.dart` | Kept |
| Add to shopping | `thing/shopping.dart`: one list, nothing twice | Kept |
| Open on PC at the same second | `DoOn` with `ms`, `app/events.dart`, `ReelPage.ms` | Kept |
| Photo: zoom, next, words marked, facts, copy, edit, PDF, share | `thing/photo.dart`, `photo_facts.dart` | Kept |
| Warn me before the warranty ends | `WarrantyRow`: a month before, or a day before in its last month | Kept |
| Link: clean text, pictures, minutes, marks, notes, live page, text size | `thing/link.dart` | Kept |
| Voice: wave, speed 1 to 2, words, what was found | `thing/voice_play.dart`, `voice_record.dart` | Kept |
| Recording goes on with the screen off | `system/recorder.dart` `HoldsMicrophone` | iPhone: kept, background mode `audio`. Android: open, native, see below |
| Note: all kinds of lines, saved while typing, two devices | `thing/note.dart`, core `versions.rs` | Kept |
| The earlier one is under Older versions | `Older versions` in Hold leads to `/history?thing=` | Now. The page was there, nothing led to it from the thing |
| File: where, inside, Get for one, opens before it is here, moved original | `thing/file.dart`, `file_inside.dart` | Kept |
| Edit: all tools, size before and after, original kept | `thing/edit/**` | Kept |
| Scan: edges, steady, corners, cleaned, one PDF with words, codes | `thing/scan.dart` | Kept |
| Tablet: chat beside a thing or a drawing, pressure, palm, undo, straight shapes | `chat/beside.dart`, `ui/pen_canvas.dart` | Kept |
| Tablet: drag things out to other apps and in from them | `system/drag_out.dart` is for computers only | Open, native: see below |

## Everything else

| Promise | Where | Verdict |
|---|---|---|
| Clipboard: last copy, all kinds, filters, search, pins, paste in order, 30 days, secrets, named apps | `more/clipboard.dart`, core `clip/` | Kept |
| Remember: coming up, to-dos, for later | `more/remember.dart` | Kept |
| "Bring back old things", one a day | `_OldOne` | Now. On a phone the switch did nothing |
| Remind: as you say it, place, On my PC, repeats, rings here first, done on all, three answers | `more/remind.dart`, `system/notify.dart`, core `remind.rs` | Kept |
| Transfers: speed, way, pause each and all, why and the button, two switches | `more/transfers.dart` | Kept |
| A big file over the public relay waits for "Send it anyway" | same | Now by that name. The button said "Now" |
| Devices, Device: state, seen, open, ring, what goes there, Home, space, rename, remove | `more/devices.dart`, `more/device.dart` | Kept |
| Pair: three tabs, nearby, three wrong codes, 5 minutes, both chats | `more/pair.dart`, `app/events.dart` | Kept |
| Storage: what for, keep, limit, free up, saved twice | `more/storage.dart`, `more/twice.dart` | Kept |
| Friend: same Wi-Fi, far away | `more/friend.dart`, core `gift.rs` | Kept |
| Rules, folders, camera, plugins, command line, how often, try | `more/rules.dart`, `rule_edit.dart`, `watched.dart` | Kept |
| Hidden: opens, locks when left, lock all, blur, PIN | `more/hidden.dart`, `app/lock.dart` | Kept |
| History: days left, bring back, see and compare notes | `more/history.dart`, `more/versions.dart` | Kept |
| Older versions of files: see, compare | `VersionsSheet._see` | Now. A file showed only its name and size |
| Settings, text size on the page, what speech downloads | `more/settings.dart` | Kept |
| A computer's disk that is not encrypted is said | `system/disk_lock.dart`, Settings, Private | Now |
| Sites: on the site itself, the saver's date, Check | `more/sites.dart`, `more/site_page.dart` | Kept |
| Backup, words, restore, bring in, take out | `more/backup.dart`, `restore.dart`, `bring_in.dart`, `take_out.dart` | Kept |
| A backup at night, or a printer, that failed is said | `app/events.dart` | Now. Both events went nowhere |
| Fourteen days without a backup (plan) | `chat/keep_safe.dart` | Now, once for each backup, on the device that makes them |
| Extras on each phone | `more/extras.dart` | Kept. The Android widget had no line: now |

## Computer

| Promise | Where | Verdict |
|---|---|---|
| Sidebar, devices, tray, the hint the first time, keyboard | `desk/frame.dart`, `app/desk_shell.dart` | Kept |
| PCPair: QR, digits, start without a phone | `more/pair.dart` `_wide` | Kept |
| PCChat: side panel, Ctrl K, drag out with fetching, Continue on phone, Show file | `chat/beside.dart`, `system/drag_out.dart` | Kept |
| PCLibrary: by what is in a picture, Might fit too | `find/library.dart` | Kept |
| PCDrop: every device or one, folders whole | `desk/drop_target.dart` | Kept |
| PCPicker: all its keys | `desk/picker.dart` | Kept |
| PCPopup: over any app, tray, drop on it | `desk/popup.dart` | Kept |
| PCDevices, PCRules, PCRemember, PCSettings | `more/**` | Kept |

## What yfme says honestly

| Promise | Where | Verdict |
|---|---|---|
| A reel that cannot be saved keeps link, picture and note, Try again | `thing/saving.dart`, `ThingBody` | Kept |
| iPhones sync mostly while open | `more/extras.dart` | Kept |
| Relays are slow, big files wait | `more/transfers.dart` | Kept, with the button named above |
| Every permission when it is first needed, after one sentence that says why | `ui/explain.dart`; microphone `chat/box.dart`, `thing/voice_record.dart`; camera, contacts and place `chat/drop_ways.dart`, `thing/scan.dart`; files `more/backup.dart`; photos `more/watched.dart` | Now for notifications (`more/remind.dart`) and for the place of a reminder (`more/remind.dart`, `more/place_sheet.dart`): they asked without a word, and the map asked as soon as it opened |
| One device and no backup: after a week, once | `chat/keep_safe.dart` | Now. It counts from the first thing on a device that is alone, so old chats brought in on the first day do not set it off |

## Open

- **Dragging on tablets.** Neither Android nor iPadOS has the native half. `desktop_drop` hears a drop on Android but gives back the right to
  read the file before Dart can read it, so it cannot be used as it is. Needed: on Android `startDragAndDrop` with the app's file provider and
  an own `OnDragListener` that copies into the inbox as `ShareActivity` does; on iPadOS `UIDragInteraction` and `UIDropInteraction` on the
  Flutter view. Dart then gets a second `DragsOut` and hands what comes in to `ShareIn.offer`.
- **Recording on Android with the screen off.** An app that is not seen gets only silence from the microphone unless a foreground service of the
  type `microphone` runs, and the app has none (the permission is in the manifest, no service has the type). The Dart half is there and does no
  harm without the other: channel `io.github.qap1.yfme/microphone`, `on {title, text}` and `off`. Needed: a small service in Kotlin with
  `android:foregroundServiceType="microphone"`, started from that channel while the activity is seen.
- **The first day of the week in the core**, `rust/core/src/engine.rs`, `Context.sunday`: when `week_start` is not set, go by the region of
  `locale`. The list is in `lib/find/days.dart` `_sunday`.

## To look at on real devices

- iPhone: Record screen in Drop, start it from Control Centre, stop, open yfme: the film is there once. The films are told from others by their
  name, which begins with `RPReplay`.
- Windows with and without BitLocker, a Mac with and without FileVault: the line in Settings, Private, and where its button leads.
- Hyprland with `wf-recorder`, one screen and two.
