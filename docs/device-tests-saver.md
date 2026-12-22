# Checks for saving and videos on real devices

As in `docs/device-tests.md`: take an entry away when it was tried and works. "The log" is About, Copy the log. No link, name or cookie may be
in it, in any of these.

## 1. Python starts (A2; Android, iPhone, Windows, macOS, Linux)

1. Install the build, start it, wait 20 seconds, copy the log.
2. It says `saver: yt-dlp <version> runs`.
3. If it says `Python did not start`: `lib/saver/extractor.dart`, `_python` and `_port`, and the `serious_python` step in `build.yml`.

## 2. One public link of each kind (A2; Android and iPhone, and one computer)

Share each into yfme from its own app: an Instagram reel, an Instagram post with several pictures, a TikTok, a YouTube video of ten minutes, a
YouTube Short, a SoundCloud song, a post on X with a video, a news article, a link to a PDF.

1. Share shows a title and picture within a few seconds, then the size.
2. The card counts up and ends with the file. The video plays with its sound, also with the network off.
3. The post has all its pictures, in order. The song is a sound with its cover. The article opens as text. The PDF opens.
4. Creator, caption and date are there, and Original opens the post.
5. If not: the log has `saver: not saved, <code>`. Look at `resolver.dart`, `_judge`.

## 3. A stop in the middle (A2; Android and iPhone)

1. Save a video of more than 200 MB. At about half, close yfme for good (swipe it away). Wait a minute, open it.
2. It goes on near where it was, not from the start, ends, and plays to the end.
3. The same with flight mode instead of closing: the card says that it goes on by itself, and it does within a minute of having a network.
4. Remove a thing while it is saved: nothing of it is left under Storage.

## 4. Signing in (A2; Android, iPhone, macOS, Windows; needs the Sites page)

1. Share a post that only followers can see. It says "The site wants you to sign in first."
2. Sign in, Try again: it is saved.
3. On a computer: `cookies.txt` in the data folder belongs to you only. It is not in a backup, and not on another device.
4. Sign out, share another private post: it asks again.
5. On Linux instead: be signed in at the site in Firefox, choose Firefox under Sites. Try again saves it. The same with Chrome.

## 5. A computer helps (A2; an iPhone or Android, and a paired computer with yfme running)

1. Sign in to Instagram on the computer only. Share a private post on the phone.
2. The phone says that it needs a sign-in. Within a minute the reel is there on both.

## 6. Updating the saver (A2; Android and iPhone)

1. Sites, Check. It says that it is the newest, or takes the new one and shows its date.
2. Close and open yfme. The log names the same version as Sites.

## 7. Videos (T2; Android, iPhone, macOS, Windows)

Take a video of 20 seconds with the device's own camera, held upright, with somebody clapping. On an iPhone leave HDR on.

1. Trim from second 5 to second 10. The new one is 5 seconds long, stands upright, and claps are heard when they are seen.
2. Shrink to 720. The size is within 15% of the one shown before. Colours look like the original, not grey.
3. As GIF, 3 seconds. It moves, repeats, stands upright, and its colours are right.
4. Only the sound. It plays.
5. Start to shrink a video of 5 minutes and stop at once, and again at half. Nothing new is in the chat, and Storage has not grown.
6. The original is still there and plays after each of them.
7. Drop a video from another app. Its card gets a small picture.
8. On Windows do 2 with and without a graphics card's own driver. The log says when an encoder did not work.

If one fails: `lib/system/films_system.dart` on phones and macOS, `lib/system/films_ffmpeg.dart` on Windows.
