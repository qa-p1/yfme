# yfme: what it does

What yfme does, screen by screen.

**Your fav me.** One chat with yourself. Whatever you drop in it is on all your devices, and you can find
it again in seconds.

Today this takes three or four apps: a chat with yourself for links, a file sender, a clipboard app, a
reel saver and a reminders app. yfme is one app that does all of it, looks good, and is free with no account.

**Who uses it:** anyone who sends themselves messages, saves reels and never finds them again, copies on one
device and needs it on another, or moves files too big for a chat app.

## Words

- **Thing**: Anything in the chat: a reel, photo, file, folder, link, note, voice note and so on.
- **Drop**: To put a thing in the chat, by any way.
- **Device**: A phone, tablet or computer running yfme that belongs to you.
- **Home device**: A device that stays on, keeps a full copy and hands it to the others. Optional.
- **Here / not here**: Whether this device has the whole file, or only shows it.
- **Collection**: A named group of things. A thing can be in several.

## Rules for every feature

- **Every device shows everything.** A computer keeps everything, a phone what is up to 5 GB, each as long as its
  disk has room: what is over 50 MB stops coming by itself when less than 5 GB are free. The rest comes when tapped. What each
  device keeps, and what counts as big, can be changed in Space.
- **A chat outlives the app.** Deleting yfme from a phone does not delete the chat. See "Backup".
- Any file, any size, original quality. The only limit is the disk.
- It works offline. Dropping, reading, searching and changing never wait for another device.
- Everything between devices is encrypted. Nobody in between can read it.
- Moving a file goes on by itself after lost Wi-Fi, a closed app or a restart, from where it stopped.
- The last copy of anything is never removed. Removing waits 30 days.
- The original is never changed. Edits make a new thing, or a new version with the old one kept.
- Works in light and dark, upright and sideways, on phones, tablets and computers.
- Every permission is asked for when it is first needed, after one sentence that says why. If it is
  refused, everything else goes on working.

## Speed

- **Open the app to a chat that scrolls**: 1 s.
- **Text dropped here is on another open device, same Wi-Fi**: 1 s.
- **Copy here, paste there, same Wi-Fi**: 1 s.
- **Search through 100,000 things**: 100 ms to the first results.
- **Files on the same Wi-Fi**: at least 70% of what the Wi-Fi gives a plain copy.
- **Scrolling with 100,000 things**: no dropped frames on a 5-year-old phone.

## Where it connects

This list is complete, and Settings, About shows it to the person.

- **Your own devices**: Always.
- **The iroh project's public relays and address service**: Only while "Away from home" is on. They help two devices find each other and pass sealed data along when no direct way exists. They see the devices' keys, their network addresses, and how much goes by, and cannot read any of it. Your own relay can be used in their place.
- **The site of a link you drop**: To save the video, or the page.
- **Hugging Face**: When you turn on a feature that needs a model. The size is shown first.
- **The Python package index**: To update the video saver, once a week or when you press Check.
- **OpenStreetMap**: When you open a map.
- **The maps site of a short link**: When you make a place of a link from a maps app, to ask where it leads.
- **The European Central Bank**: Once a day, after you have written a sum with two currencies.

## What each system allows

"Proven by" names the task that must confirm it on a real machine. Until then it is an expectation.

### Phones

- **Sync in the background** (proven by L6)
  - Android: Yes, with a quiet notification.
  - iPhone and iPad: Mostly while yfme is open. It catches up when opened.
- **Clipboard from the phone** (proven by A5)
  - Android: Android lets only the app in front, or the keyboard in use, read what was copied. So: automatic while the yfme keyboard is used, one tap on the bubble, the tile or the notification otherwise.
  - iPhone and iPad: When yfme opens, or from the yfme keyboard.
- **Clipboard to the phone** (proven by A5)
  - Android: Automatic.
  - iPhone and iPad: When yfme opens, or from the yfme keyboard.
- **One-time codes to the PC** (proven by A5)
  - Android: From text messages, with permission.
  - iPhone and iPad: Not possible.
- **Bubble over other apps** (proven by A5)
  - Android: Yes, with permission.
  - iPhone and iPad: Not possible.
- **Install** (proven by Z3)
  - Android: APK.
  - iPhone and iPad: Unsigned IPA through the person's own sideloading tool. With a free Apple ID it needs renewing every 7 days, and yfme uses 4 of the 10 app ids Apple gives each week.

### Computers

- **Watching the clipboard** (proven by A4)
  - Windows: Built in.
  - macOS: Built in.
  - Linux: X11 and KDE: built in. On GNOME with Wayland the system may not allow it: yfme then takes the clipboard when its shortcut is pressed, and says so.
- **Paste from the picker** (proven by A4)
  - Windows: Built in.
  - macOS: Needs Accessibility permission.
  - Linux: X11: built in. Wayland: yfme puts it on the clipboard and says "Press Ctrl V".
- **Unlock** (proven by P1)
  - Windows: Windows Hello.
  - macOS: Touch ID or password.
  - Linux: yfme PIN.

---

## Screens

Pictures: `prototype/screens/<Name>.png`. The words and layout there are part of this spec, and every control
in them works. All of it ships together in one release.

### Phone: the chat

**Main (welcome).** Shown until yfme is set up. "Start" opens First. "I use yfme on another device" opens Pair.

**First.** The empty chat, with four ways to begin: share a reel (shows how, with the phone's own share sheet),
add photos, write a note, bring in old chats. "Add your computer" opens Pair. All of them go away with the first thing
that is dropped.

**Chat.** The whole app. From top to bottom: the wordmark and the number of devices (opens Devices), the menu,
the search bar, chips for each kind, the chat, the drop box.
- Newest at the bottom, grouped by day. "Show yesterday" loads the day before; scrolling up loads more.
- Each thing shows what it is, the note, when, the device it came from if not this one, and a number: how many
  devices have all of it. A thing on its way shows its progress as the tide.
- Tap opens it. Long press opens Hold. Swipe right to remind, left to pin.
- The drop box: write and press Enter, paste, tap the mic to say what to do, or hold it to record. The plus opens Drop. A link
  written or pasted is saved like a shared one.
- An @ in the drop box says what to do with the words: `@reminder call Mum tomorrow at 5`, `@location home` (keeps where
  this device is, named Home and with that tag), `@todo`, `@list`, `@shopping`, `@directions home`, `@find`, `@note`, `@later`,
  `@wifi`, `@timer 10 minutes`, `@diary`, `@spent 12.50 on lunch`, `@birthday Ana 3 May`, `@car`, `@card`, `@secret`, every way in of Drop, and a device's name for "only there". `@directions` to a new address keeps it as a place, and asks
  once where home or work is. While an @ is written, a list lies over the chat, right above the box, and shows what fits; once it is a command, one line says what will come of it, with a cross to keep the words as plain text.
  What is missing is asked for: `@location` alone opens the map. An @ with a name yfme does not know is only text.
- **The mic.** A tap listens to one sentence and does it: "save my current location as home", "take me home", "start a scan", "remind me to
  call Mum tomorrow at 5", "set a timer for 10 minutes", "add milk and eggs to my shopping list", "find the train ticket", "open my clipboard",
  "ring my phone", "undo that". Whatever an @ can do and every page can be asked for, in English and in one's own words. "What can I say" shows
  examples. It ends by itself when nobody speaks any more, or with a second tap; the cross forgets it.
  While it listens, the line above the box shows the words and what will come of them. What is no command comes into the box as text. What is
  missing is asked for, and when nothing came of a command its words stand in the box. The sound is understood on this device and not kept; only
  when it could not be read, it is kept as a voice note. The first tap offers the download that this needs, a small model (57 MB) or a large one
  that understands mumbling and noise (641 MB more), or to record a voice note. Settings has the same choice.
  "Undo" removes the newest thing from this device, says which, and can bring it back.
- On a phone the keyboard goes away with a tap beside what is written, with scrolling, and when another page opens. This
  holds on every page.
- Copies made on a device within the same hour are one line, "Copied on Desk PC", showing the newest.
  It opens Clipboard. A switch in Settings hides them.
- A line that is only a sum shows its answer below ("18% of 129", "23.22"). Units and currencies too; currency
  uses the European Central Bank's rates of the day and shows their date.

**Kinds.** The same chat, showing every kind of card: photos dropped together as one, a saved page, a voice
note with its first words, an event, a checklist that can be ticked in place, a receipt with what was found, a
folder, a place, code in a fixed-width face with a copy button, a sum.

**Drop.** Everything that can be dropped, in three parts: what is there already (photos, videos, files, folder, music,
contact), what is taken now (camera, paper, a code, voice, the screen, a place, the parked car, a shop card), and what is written (note, checklist, drawing,
reminder, for later, Wi-Fi, timer, birthday, diary, spending, secret). "Send it to" picks all devices or some: a thing sent
to one device shows only there and here. "Hide it" and "Remove it after a day" apply to what is dropped next.
Several things picked together go in as one group with one note.
- Place: where this device is, or the pin moved anywhere on the map, or a link or two numbers from another maps app. Its page
  opens the way there in Google Maps, Apple Maps, Waze, OpenStreetMap or, on Android, any other maps app. yfme asks which one the
  first time and keeps the answer, unless that is turned off there. A place that is copied or shared carries its name and a link to a map.
- Scan a code: any code. What it says is shown first; nothing opens or is kept by itself.
- Wi-Fi: its name and password, shown as a code that a guest's camera joins with. The password stands nowhere in the chat.
- Parked car: keeps where this device is as "Car", with a word like "level 3" if wanted. "@directions car" leads back.
- Shop card: its number, read by the camera or written. Its page shows the bars or the code large, for the till.
- Timer: a reminder that rings once, in so many minutes or hours.
- Birthday: whose and which day. It rings every year at 9:00.
- Diary: one note for each day. Every line has its time, and what is added on two devices is all there.
- Spending: an amount and what for, with the receipts and in their totals.
- Secret: words that are hidden from the start. It asks for the PIN first, and locks again after it.
- Contact: its page calls, writes, shows the way, and saves it to the phone's contacts.
- Record screen: Android and computers record in yfme. On iPhone it says "Start it from Control Centre. It lands
  here when you stop", and yfme takes the newest recording when it opens.

**Hold.** Long press on a thing: a large preview and everything that can be done with it. "Copy the words in it"
is there when it has words. "Where it is" lists the devices. Several things can be picked and then shared,
moved, tagged, hidden or removed together.

**Menu.** Everything else, as pictured, with live numbers.

**Search.** Results while typing, best first, each saying why it was found: said at a time in a video, read in a
photo, written in a page. Tapping "said at 0:06" plays from there. Words match from their start,
without accents, in any order.
- "Means the same" is a separate part below, only for things clearly closer in meaning than the rest.
- Plain sentences work as filters: "pdf from last week", "from Desk PC", "things I never opened", "this month",
  "reels about cooking". The chips show what was understood and can be removed.
- Nothing found: says so and offers to drop it.

**Library.** Tabs for reels and videos, photos, files, links and voice, each laid out for its kind. Sort by
new, old, size, name. Files show how many devices have them.

**Collections.** Those you made, and those that sort themselves: receipts with totals, tickets and
bookings, codes (removed after an hour), places on a map. New, rename, colour, order, remove (the things stay).

**Collection.** Its things, filters, and two switches: "Put new recipes here" (or whatever the collection
holds) and "Keep all of it on this phone", with the size.

**Days.** A calendar with the days that have things, the things of the day picked, and one old thing from this
day with "Open" and "Let it go".

### Phone: one thing

**Share.** Opens over the app you share from, within a second, before anything is downloaded: a picture, a
title, your note, collections, a reminder, which devices. "Keep it" closes it at once and yfme saves in the
background. Closing it without "Keep it" keeps nothing. If the last share went to a collection, it is
offered first. The size appears when it is known.

**Reel.** Plays offline, loops, with sound. Below it the caption, the creator, the sound's name, your note and
its collections. Tabs: **Recipe** (or what else was found: places, products, steps), **Words** (what is said,
with times; tapping one jumps there), **Caption**. "Add to shopping" puts the list in your shopping checklist.
Share, open on PC (continues at the same second), Edit, Original (opens the link).

**Photo.** Zoom, swipe to the next. "Words found" marks the words on the picture so they can be selected. Below,
what was read: shop, date, total, warranty, with "Warn me before the warranty ends". Copy text, Edit, To PDF, Share.

**Link.** The page saved as clean text with its pictures, readable offline, with the time it takes. Text can be
marked, and notes put next to a paragraph. "Open the live page" opens the browser. Text size as in Settings.

**Voice.** The sound as a wave, speed 1 to 2, the words following along, and what was found in them ("dentist,
Friday") with a reminder ready to add. Recording goes on with the screen off.

**Note.** Writing with headings, lists, checkboxes, bold, links, pictures and attached files. Saved
while typing. Two devices changing different paragraphs both keep their change; the same paragraph keeps the
later one, and the earlier is under Past edits.

**File.** A file or a folder: where it is and how much of it, what is inside, and "Get" for one file without the
rest. "Play" and "Open" work before it is all here: it comes in while you use it. If the original was moved or
changed on its computer, it says so and offers a device that still has it.

**Edit.** Trim, crop, shrink, change type, draw, sign. Shows the size before and after. "Your original is
kept". Videos: trim and shrink, as GIF, only the sound. Pictures: crop, turn, straighten, blur a part, draw, change type.
PDFs: sign, draw, reorder and remove pages, join, to pictures. The signature is drawn once and kept in Hidden.

**Scan.** Finds the edges of paper, takes the picture when steady or on tap, straightens, cleans up, several
pages into one PDF with its words. Corners can be dragged. QR codes and barcodes found on the way can be kept.

**Tablet.** The chat beside an open thing or a drawing. Pen with pressure, palm ignored, undo, shapes made
straight when held. Drag things out to other apps and in from them.

### Phone: everything else

**Clipboard.** The last copy, ready everywhere. Below, everything copied: text, pictures, files, links, colours.
Filters, search, pins. "Paste several in order": pick some, and each paste gives the next one. Things older than 30
days go, except pinned ones. Skips what password apps mark as secret, and the apps you name.

**Keyboard.** The yfme keyboard: a row for the last copy, then the list with pins and search. Tap pastes. The
globe key goes back to the usual keyboard. It asks for the network and full access only to show your copies, and
never keeps what is typed.

**Remember.** What is coming up, to-dos, "For later" (a note that opens on a day), and "Bring back old
things", one a day. Tapping a reminder opens the thing it belongs to.

**Remind.** Write it as you would say it, and the time shows below as you type. At a time, at a place, or "On my
PC" (waits until you use that computer). Repeats daily, on weekdays, weekly, monthly, yearly. Rings on the device
you are using, and on the others a minute later if nobody answered. Done on one is done on all. On the
notification: Done, In 10 minutes, Tomorrow.

**Transfers.** What is moving, how fast and how: straight over Wi-Fi, through the internet, or through a
sealed relay. Pause and go on, each or all. What failed, with why and the button that fixes it. Two switches: big things on Wi-Fi
only, pause under 20% battery.

**Devices.** Each device, its state, when it was last seen, what it keeps. "Away from home" switches connections
outside the local network on or off, with the field for your own relay behind it. Add a device opens Pair.

**Device.** Open something on it, ring it, what goes there, make it the Home device, the space it may use, rename. "It is this phone, from
before" makes one of two that are the same phone.
"Lost it? Remove": the device is out at once, cannot open anything new, and wipes yfme when it next connects.

**Pair.** Three tabs: Scan, Show my code, Type code. Found nearby lists devices on the network that show their
pairing page. After three wrong codes the other device makes a new one. A code lives 5 minutes. When paired, the
chat appears and fills, newest first.
- Pairing two devices that both have a chat asks: "Put both chats together?" Nothing is lost either way.

**Storage.** What yfme uses here and why. Keep on this phone: By size (up to 5 GB, which can be changed), Recent,
or All, and a limit. "Free up" removes only what other devices are sure to have, and says how much. Things
saved twice can be reduced to one.

**Friend.** Send any thing to anyone.
- Same Wi-Fi: a code their camera opens in the browser, and it downloads. No app. The page says that people on
  this Wi-Fi who have the code can get it too. It stops when you leave the screen.
- Far away: a link that opens in yfme, sealed all the way, works once, for a day.

**Rules.** "When this arrives, do that", as sentences with parts you tap to change. Folders that send themselves:
folders on computers, the camera on phones. Plugins. Command line. A rule says how often it ran and can be tried
on things already there.

**Hidden.** Opens with fingerprint, face or PIN. Hidden things do not show in the chat, search, widgets,
notifications or Recent in other apps, and are sealed on the disk. Locks when you leave it. Also the switches to
lock all of yfme, blur it in the app switcher, and use a PIN.

**Recycle bin.** What was removed, with the days left and "Bring back". Past edits of notes and files that
changed: see, compare, bring back.

**Settings.** As pictured. "Text size" is a slider that shows on the page. "Turn speech into words" says what it
downloads before it does.

**Sites.** Signing in happens on the site itself. The sign-in stays on this device. yfme never asks for a
password in a page of its own. The video saver's date, and Check.

**Backup.** Three tabs. A phone has one backup: a switch, "Backup on this phone", which says when the chat was saved and where, and a button that
saves it now. Android deletes everything of an app with the app, and so does an iPhone, so yfme keeps the chat in a folder outside of it, by
itself, a few seconds after each change. On Android that is `Documents/yfme`, where the files lie once, as they are, with the chat next to
them. On an iPhone it is a folder the person picks once in Files, and the files are copied there. It has no password, and the page says so. Below
stand the other devices and what each has: they are the backup for a phone that is lost.
- A new yfme finds that folder and offers "Bring your chat back". Android wants a yes first. An iPhone may want the person to point at the folder
  once more, and yfme opens the page of Files right there. No password is asked for.
- **The phone stays the same device.** It has its name and settings, what was made on it still counts as made here, and the other devices take
  it in without pairing. Where yfme cannot tell whether it is the same phone or a second one, it asks. A device that was removed does not come back that way. When the old one was not deleted after all, both are
  there as soon as it speaks.
- Saving goes on in the same folder after that, without anything to turn on.
- A chat that was begun meanwhile is put together with the one that is brought back, and nothing is written over. When the app is deleted,
  Android 10 and later may also ask whether to keep its data.
- Backup on a disk: to a disk or folder, locked with a password, only what is new, every night when the disk is there, checked after writing.
  Recovery words. Restore on a new device from disk and password, or disk and words. A phone has it on a page of its own.
- Bring in: WhatsApp exports, Telegram exports, browser bookmarks, any folder, with their dates. Take out: folders by month, notes as text, and an
  `index.html` that opens in any browser.

**Extras.** What this phone can add, in the tab of its system: on Android the bubble, tile, one-time
codes and staying connected; on iPhone the keyboard, share sheet and widgets, with how to turn each on.

### Computer

The window has the sidebar with every part and the devices. Closing the window keeps yfme in the tray, with a
hint the first time. Every page works with the keyboard.

**PCPair.** The QR, and the six digits below. "Start here and add one later" goes on without a phone.

**PCChat.** The chat in the middle, the open thing at the side. Ctrl K searches from anywhere in yfme. Drag things
out to the desktop or any app; one that is not here yet is fetched as it lands. "Continue on phone" and "Show file".

**PCLibrary.** The library in wide columns. Search by what is in a picture ("someone lifting weights"), with
"Might fit too" for weaker finds.

**PCDrop.** Dragging anything over the window shows where it can go: every device, or one of them. Folders keep
their structure. It shows on the other devices right away and the files follow.

**PCPicker.** Ctrl Shift V, over any app: what you copied, filter by typing, 1 to 9 or Enter pastes into the app you
came from, Shift Enter without styling, Space picks several to paste in order, Esc closes.

**PCPopup.** Ctrl Shift Y, a small chat over any app. It also opens from the tray. Drop things on it.

**PCDevices.** Devices, what is on each, the Home device explained and "Make this computer one too". `yfme home` for a
machine without a screen prints a QR and the six digits.

**PCRules**, **PCRemember**, **PCSettings.** As on the phone, with what only a computer has: watched folders,
printing, shortcuts (change by pressing the new keys), "Send to yfme" on right-click, starting with the computer, where files are
kept, the clipboard's rules.

### Without a window

`yfme send <file or text>`, `yfme find <words>`, `yfme paste`, `yfme list`, `yfme get <thing>`, `yfme home`. They
read from a pipe and write to one, `--json` gives JSON, and an error gives a code other than 0. They use the running app, or open the
chat themselves if none runs.

### Reading and understanding

All of it happens on your devices.

- **Words in photos, screenshots, scans, PDFs**: On by default.
- **Words said in videos and voice notes, and to the mic in the chat**: After a download, once: 57 MB, and 641 MB more for the large model if the person wants it.
- **Meaning, and what is in a picture**: After a download of about 270 MB, on computers and newer phones.
- **Translate**: After a download of about 100 MB for each language.
- **Dates, totals, warranties, seats, codes, ingredients, places**: On by default.

One device reads a thing once and all devices get the result. A phone leaves long work to a computer or the Home
device if there is one, and to the charger if not.

### What yfme says honestly

- Some reels cannot be saved: private accounts, sites that change. The link, the picture and the note stay, and
  "Try again" is there.
- iPhones sync mostly while yfme is open.
- Away from home, speed depends on the networks at both ends. The public relays are shared by many and slow for
  big files, so big files wait for a direct way unless you tap "Send it anyway".
- With one device and no backup there is one copy. yfme says so as soon as there is something in the chat, until the copy on the phone is
  made. After a week it says once that the chat and that copy are on the same phone: when the phone is lost, only another device or
  a backup helps.
- Android asks for the right to all files before a new yfme may read what an old one wrote. An iPhone needs the folder picked once.
- The copy on a phone can be read by whoever can read the phone's files. Hidden things in it are as safe as the PIN, and without a PIN
  they are not.
