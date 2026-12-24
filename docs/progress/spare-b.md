# Nearby on phones (L2), and the camera roll (A7)

What was built in this part, and what the next person must know.

- `lib/system/nearby.dart`: `nearbyProvider`: `Nearness` (`start`, `stop`) over `NearbySystem`, with bonsoir as the real one.
- `lib/system/camera_roll.dart`: `cameraRollProvider`: `CameraRoll` (`start`, `stop`, `look`) over `PhotoRoll` and `RollMemory`.

**Nearby.** Both are null on computers. A phone says what `ask('near')` gives, under a new random name each time, and hands what it hears to the
core with `Near`, at most five times a second. The name of the phone is said only while its pairing page is open, because the core gives
it only then. It is looked at again after `OfferChanged` and every 30 seconds, since the port can change with the network. In the background it
stops searching; Android goes on saying who it is. **The core has no `ask('near')` yet**: until then phones hear and are not heard.

**Camera roll.** An album counts from the moment it was chosen in Rules; older photos stay out. "New" goes by the time a photo was
taken, not by when it was changed, or every heart on an iPhone would send an old photo. So a photo that was taken before and is put into the
album later does not come by itself. What was taken in is kept in `camera_roll.json` in the app's folder and written after every photo.
It asks for no permission itself. Of a live photo only the picture comes.

**Not tried: needs real devices.** Both, on Android and iPhones: finding each other over a real Wi-Fi, iOS's question for the local network, large
libraries, photos that lie in iCloud, and how long Android lets it run in the background.
