# V: speaking to it, and more to keep

What was built in this part, and what the next person must know.

## V1: more to keep

- Commit: `feat: timers, birthdays, a diary, spending, secrets, shop cards and the parked car`.
- `flutter test test/ui/bar_code_test.dart test/chat test/thing test/more`: 478 pass.
- 21 codes drawn by `barsOf` were read back right by zbar 0.23, and the page of a shop card from its pictures in light and dark. No till has read one yet: `docs/device-tests.md`, 50.
- No new kind: a timer and a birthday are an `event`, a diary, spending and a secret are a `note`, a card is a `code`, the car is a `place`. An older chat
  shows them too, and nothing in the core had to learn them.
- Each line of the diary is a field of its own (`p/<id>`), so lines written on two devices on one day are all there. Two devices that both begin the
  day before they meet make two notes of it.
- `dropSecret` unlocks before it asks for the words. The other way round, a PIN that is not given would lose what was written.
