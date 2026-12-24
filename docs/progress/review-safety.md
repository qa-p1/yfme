# A review: losing things, and strangers

2026-12-23, by somebody who did not write the code and wanted to lose a file, or to read one that is not theirs. Read line by line: `log files
keep moves engine versions backup folder watch hidden seal node pair serve gift local web page plugins bring take_out` in `rust/core/src`, the
saver's network part, `python/src/yfme_service.py`, `android/app/src/main/kotlin` with the manifest, `ios/ShareExtension` and `ios/Shared`. The tests are in
`rust/core/tests/safety.rs` where nothing else is named.

## Found and put right

Things that could be lost, the worst first.

- **A backup threw away the last copy.** What was not whole on this device any more, because it was freed or because the disk had damaged it, was taken out of the backup by the next run. A second device, or a new one with an empty chat, that used the same disk removed everything of the first. Files stay now as long as a thing speaks of them, or as long as this device does not know all that the backup knows. Test: `a_backup_keeps_what_this_device_has_no_more`.
- **A disk that was not plugged in counted as lost.** With the files on another disk, one look at a file without that disk forgot it, one after the other. The folder carries a mark now (`.yfme`): without it nothing is forgotten, nothing is written there, and `problem` says `no_disk`. A disk that is busy is no reason either. Test: `a_disk_that_is_not_there_is_not_a_disk_that_lost_everything`.
- **A removed device's word counted for freeing.** Its open line was still asked "do you keep this?", and a yes removed the copy here. Test: `a_removed_device_hears_and_says_nothing_more`.
- A folder of more than 1 GB shared from another app on a phone stayed in the inbox, which is emptied after a week. It is moved in now, in one step. The same for a folder out of an imported zip. Test: `a_folder_that_was_copied_for_yfme_is_moved_and_stays`.
- A good copy was thrown away because the same file "is here already", while the one here was damaged. Test: `a_damaged_copy_here_is_no_reason_to_throw_a_good_one_away`.
- A file in yfme's folder turned into "stays where it is" when the same large file was dropped again, also when others counted on it. Test: `what_lies_in_our_folder_does_not_turn_into_what_lies_elsewhere`.
- Two files of one name in one drop: only the second was kept. Test: `two_files_of_one_name_in_one_drop_are_both_kept`.
- A folder that a friend gave was empty an hour later: nothing said that its files belong to it. Test: `a_folder_from_a_friend_is_not_swept_and_the_link_is_for_one`.
- Two chats became one, and yfme stopped between the new key and the first value sealed with it: hidden things unreadable for good. The new key lies beside the old one now (`chat.next`) until everything is written. Test: `a_stop_while_two_chats_become_one_leaves_hidden_things_readable`.
- What another device hid with the old key, while the first was joining, could be opened by nobody. It is sealed again when the key changes. Test: `node.rs`, `right_key`; by reading only.
- A restore that was stopped could not be started again when the backup held hidden things, and the key had not been taken yet. Test: `a_restore_that_was_stopped_goes_on`.
- A file changed on a device that did not know the thing was hidden stayed in the open, on the disk of every device, and could be found. Test: `a_change_from_a_device_that_did_not_know_is_hidden_too`.
- Hiding and showing dropped older versions whose file was on another device. It is fetched first now. Test: `hiding_never_drops_an_older_version_that_is_not_here`.
- The same file dropped while a sweep went on could be removed twice: ours and the new one. Test: `a_file_that_comes_back_during_a_sweep_stays`.
- A device said "I keep it" about a file that no thing spoke of there, and swept it an hour later. Test: `nobody_may_count_on_what_no_thing_speaks_of`.
- Moving the folder of the files wrote over files of the same name, and a stop in the middle of one lost its place. Test: `moving_the_folder_overwrites_nothing_that_is_there`.
- An original that stays where it is, on a stick that was pulled out, was never found again. Test: `an_original_that_was_away_for_a_while_is_found_again`.
- SQLite answered before a change was on the disk. After a power cut a number that another device had seen was given a second time, and that change reached nobody. `synchronous` is `FULL` now. Test: `what_is_written_down_is_on_the_disk`.
- A clock that jumped let a file go that was being taken in, and let everything under Removed go for good at a start with a wrong clock. Test: `a_clock_that_jumps_while_a_file_is_taken_in_costs_nothing`, `a_clock_that_starts_wrong_lets_nothing_go_for_good`.
- A phone that was removed could never come back, and a deleted and new yfme on an iPhone was the old device with numbers from 1: what it dropped before pairing reached nobody. Each new folder makes a device of its own (`device.turn`). Test: `a_phone_that_begins_anew_is_a_new_device`.
- Import: words longer than 256 KB were left out without a word, and two names in a zip that become one here were one file. Test: `an_export_cannot_say_more_than_an_export`, `a_zip_with_two_names_that_become_one_loses_neither`.
- Wrong PINs while the clock was a year ahead locked the person out for that year. Test: `a_clock_that_was_ahead_locks_nobody_out_for_years`.

What a stranger could do.

- **A removed device went on getting everything.** The check stood where it asks, not where it is told. A yfme that was changed to answer "no" to a nudge was synced with. Test: `a_removed_device_hears_and_says_nothing_more`.
- **A page could make yfme ask the router or this computer** for a "picture", a "video", or by sending it on. Names and numbers inside the home network are refused now, unless the dropped link itself is there: `web.rs` for pages, `net.rs` in the saver, `_only_there` in the Python service. Test: `a_page_cannot_make_yfme_read_the_router`, `addresses_that_are_nobodys_business`, `net.rs`, `test_a_page_cannot_lead_to_the_home_network`.
- Six digits were guessed at full speed: three tries for each code, and the page makes a new code by itself. Each wrong one makes the next answer slower, up to 20 seconds. Test: `guessing_the_digits_becomes_slow`.
- "Works once" worked for everybody who had the link until the first one was done, and after "Stop" an open line went on. The link belongs to the first device that opens it, and stops with the page. Test: `a_folder_from_a_friend_is_not_swept_and_the_link_is_for_one`.
- A plugin with the name of one that is there took over its permissions and its secrets. Other code asks anew. Compiled Lua, which nothing checks, is refused. Test: `a_plugin_that_comes_again_asks_again`.
- `things.json` of an import could set any field: `sealed`, `files`, `removed`, or that another device has a copy. Test: `an_export_cannot_say_more_than_an_export`.
- Hidden files opened for a player, an editor or a gift lay in the clear until the next start, and a folder given to a friend too. They go when the lock closes, after half an hour, and with the gift. Copies made for pasting go when a thing is hidden. Test: `what_was_opened_of_a_hidden_thing_goes_when_the_lock_closes`.
- A gift could be a "copy", which goes onto every clipboard. It is text now. Test: by reading only.
- Android: a `file:` address was checked by its name and opened a moment later. What was opened is checked now. Test: no phone here.
- `YFME_OFFLINE=1` did not stop pages and plugins. Test: `web.rs`.

## Where it connects

Every address and every HTTP client in `lib rust python android ios site`, against the list in the spec:

Each line gives the client, then where it goes.

- `rust/core/src/node.rs`: own devices; `presets::N0` only with "Away from home" on, without an own relay and without `YFME_OFFLINE`. In the list: yes.
- `web.rs` with `Reach`: the site of a dropped link and what its page names. In the list: yes.
- `web.rs` `client()`: `huggingface.co` with fixed revisions and hashes, `www.ecb.europa.eu`. In the list: yes.
- `plugins/mod.rs`: the hosts that a plugin names and the person allowed, `https` only, no redirects. **Not in the list**: see below.
- `gift.rs`, `serve.rs`: nobody: they answer, one in the Wi-Fi while the page Friend is open, one on `127.0.0.1` with a word in its path.
- the saver, `yfme_service.py`: the site of a link. In the list: yes.
- `lib/saver/updates.dart`: `pypi.org`, `files.pythonhosted.org`. In the list: yes.
- `lib/ui/place_map.dart`, `lib/system/places.dart`: `tile.openstreetmap.org`. In the list: yes.
- `lib/system/site_keeper.dart`: the site that the person signs in to. In the list: yes, as the site of a link.
- `lib/thing/share.dart`: the picture of a shared link, before it is kept. In the list: yes, the same.
- `site/index.html`: loads nothing; its links lead to GitHub.
- Android, iOS: no client of their own.

`YFME_OFFLINE=1` stops all of them but one: `lib/ui/place_map.dart` still draws its tiles (`places.dart` asks first and shows how).

## Looked at and fine

- `log.rs`: changes are taken in one transaction, numbers without gaps, a tie is settled the same way everywhere; blanked words are blank in the ops too.
- `put_piece`: written, flushed, then counted. A list is checked against its root before anything is fetched.
- `Asking` in `keep.rs`: no order of questions and answers between honest devices lets the last copy go; the simulation says the same.
- `folder.rs`: `..`, drives and a leading `/` are refused for the whole list; links that lead out are left out and counted. Names from a friend go through `safe_name`.
- `pair.rs`: SPAKE2 bound to both ids, a try is used before anything is checked, proofs are compared as hashes, the key goes sealed under the pairing's own key.
- A link `yfme:#p=…` from a page asks "Join this chat?" before anything happens; pages opened by a link do nothing by themselves.
- `serve.rs`: only `127.0.0.1`, 128 random bits in the path, `sandbox` and `nosniff` for what it shows; hidden files are opened in memory and only while unlocked.
- `gift.rs` near: 128 random bits, 404 without a word for all else, names are escaped, where a photo was taken is removed.
- `local.rs`: the socket is `0600` in a folder of the person's own; on Windows others may not write into the pipe.
- `backup.rs`: `head.json` is replaced last; every piece is bound to its name and number. A half file is checked before it goes on now.
- `unzip`: what is unpacked is counted as it is written, not as the zip says. The size of pictures is limited before they are opened.
- The Python service: a word of its own over a local socket, compared in constant time; wheels only from the index's own host and with its hash, no `..` in them.
- The log lines hold codes and kinds; those with `{e}` come from models, sound, clipboard formats and mDNS and hold no names or links.
- Android: only `MainActivity`, `ShareActivity`, the keyboard, the tile and the receiver for text messages are exported, the last three behind the system's own permissions.
  `MainActivity` opens a fixed list of pages. `allowBackup` is off. All `PendingIntent`s but the one for places are immutable, and that one names its class. The kinds of
  services are named, `onTimeout` of Android 15 is answered, `startActivityAndCollapse` takes the new form from 14 on, and nothing newer than Android 7 is called unasked.
- `FileProvider` names whole folders but is not exported: an app gets the one file that is on the clipboard.
- iOS: the share sheet writes `share.json` last, never reads a file into memory, and names have no `/`. The keyboard writes nothing of what is typed.

## Not decided

- **Plugins connect to hosts of their own.** The spec says its list is complete. Either a line "Hosts a plugin names, after you allowed them" goes into the spec and About, or plugins lose `net:`.
- **A removed phone that is stolen and offline** keeps the chat until it connects. That is what the spec says; sealing the log under the phone's lock would be another design.
- **Files open in other programs** ("Open", "Show file") are yfme's own copy. A program that saves into it changes the original. It is noticed, fetched again if another device has it, and
  lies there changed; with one device the first form is gone. Handing out a copy costs the space once more.
- **A file with one damaged piece and no other copy** no longer counts as here, though the rest of it is right. It lies on in its month's folder.
- **A backup that holds hidden things of another chat** is refused for a second chat (`refused`). A sentence of its own would say it better.
- Removed 30 days ago on one device, brought back on another that was offline: the second has it, the first shows an empty thing.
