# yfme: how it looks

The look is finished. It is the prototype in `prototype/`, and its parts are ready in
`packages/yf_kit`. Building a screen means putting kit parts together until it matches its picture.

- `prototype/screens/<Name>.png`: every screen, light.
- `prototype/source/<Name>.dc.html`: the same screens as code. Read them for exact sizes, spacing and
  words. They need the viewer they were made in, so open the pictures to look at them.
- `packages/yf_kit/README.md`: every component and when to use it.
- `cd packages/yf_kit && flutter test` writes pictures of all components in light and dark to
  `build/gallery/`.

## The idea

**One quiet chat, everything in it.** The chat is calm: white cards on a soft orchid page, all from you, so all on one side. The
one loud thing is the drop box. Anything moving between devices fills its card with the **tide**, a slow wave.
Nothing else moves by itself.

## Setup

```dart
MaterialApp.router(
  theme: yfTheme(YfBrand.yfme.light),
  darkTheme: yfTheme(YfBrand.yfme.dark),
);
```

## Colour

Always `context.yf.<name>`, never a literal.

### Surfaces and lines

- `bg`: light `#F2E9F3`, dark `#150A18`. Page.
- `surface`: light `#FFFFFF`, dark `#211226`. Card.
- `raised`: light `#F9F3FA`, dark `#2F1C35`. A field or tile inside a card.
- `line`: light `#E3D3E6`, dark `#452C4D`. Lines, tracks.

### Text

- `ink`: light `#240F29`, dark `#F7EAF9`. Text.
- `inkSoft`: light `#65506B`, dark `#C5ADCB`. Second line of text.
- `inkFaint`: light `#A08BA6`, dark `#80688A`. Decoration only, never text.

### Accent and warning

- `accent`: light `#9C2BB0`, dark `#E79BF5`. The one loud button, what is on.
- `onAccent`: light `#FFFFFF`, dark `#2A0A31`. On top of accent.
- `accentSoft`: light `#F5DAF9`, dark `#55245F`. Soft fill, badges.
- `accentText`: light `#7B1C8C`, dark `#F3C2FB`. Accent-coloured text.
- `warn` / `warnSoft`: light `#B92E1A` / `#FBE0DB`, dark `#FF8A78` / `#43211F`. Recording, remove, failed.

Collections use `YfSwatch`: `cobalt`, `night`, `sun`, `brick`, `pine`, `plum`, `apricot`, `mist`, each with `.color` and `.on`
for what sits on it. Pictures and videos bring their own colour; the page around them stays quiet.

**Always dark:** pages where a picture or a camera fills the screen, and the two that open over other apps. Wrap them in
`Theme(data: yfTheme(YfBrand.yfme.dark))`: Pair, Share, Reel, Photo, Voice, Edit, Remind, Friend, Hidden, Scan, PCPicker.
All other pages follow the light or dark setting.

## Type

One font, Bricolage Grotesque, in the kit. Always a `YfType` style: `display` (44) for a page's one
sentence, `headline` (28), `heading` (22), `title` (19), `body` and `strong` (15), `caption` (13),
`small` (12), `number` (17), `numberSmall` (13), `big` (64) for a clock. Another weight:
`YfType.body.weight(600)`. `copyWith(fontWeight:)` has no effect on this font.

## Space and size

Gaps from `YfSpace`: `xs` 4, `s` 8, `m` 12, `l` 16, `xl` 20, `xxl` 28, `cards` 10, `blocks` 14.
Corners from `YfRadii`: pill 10, chip and badge 14, quiet button 16, main button 18, card 22, picture
26, sheet 28. Nothing tappable under 44. A phone page is at most 560 wide and centred. From 860 wide
the app shows the sidebar.

## Page patterns

- **The chat** (Chat, Kinds, First, PCChat, PCPopup, Tablet): `ThingList` and `DropBox` from `lib/ui`.
- **Normal page** (most): `YfPage(title:, actions:, bottom:, children:)`.
- **Page over a picture** (Reel, Photo, Scan, Edit): full-screen `Stack`, `YfPill(onPicture: true)`, `YfIconButton(filled: true)`.
- **Over another app** (Share, PCPicker, PCPopup): its own small window or activity, nothing behind it.
- **Computer page** (all other PC screens): `YfShell(items:, footer:)` with the page inside.
- **Sheet** (Drop, Hold, small settings): `showYfSheet`.

Computer pages use the same cards in 2 or 3 columns. Below 860 wide they become the phone layout.

## Parts yfme adds

These are built from kit parts and live in `lib/ui/`: `ThingList` (days, scrolling, loading more), `ThingCard` (one widget with a
body for each kind), `DropBox`, `KindChips`, `SearchBar`, `HitRow` (a result and why it was found), `ThingPicture`, `SoundWave`,
`WordsView` (words with times), `DeviceCard`, `WhereItIs`, `QrCard`, `DigitsCard`, `WhenField` (write a time, see
what was understood), `RuleSentence`, `PenCanvas`, `PageBlocks` (a saved page). If two screens need the same thing, it goes there.

## Motion

`YfMotion`: press 110 ms, quick 160, standard 240, tide 450. Things a person starts may move. When
`context.yfCalm` is true, the tide stands still and pages switch without sliding.

Haptics: a light tick when something is dropped or ticked off, a firmer one when a long press opens, two on a problem. All off with
the Haptics setting.

## Words

- Sentence case, plain verbs, no exclamation marks, no "please" or "sorry".
- Say what is happening and what to do: "Desk PC is asleep. Holiday videos will come when it wakes."
- The logo is `yfme`, always lowercase, drawn with `YfWordmark('yfme')`; its dot pulses (`live: true`)
  while something is moving between devices.

## Accessibility

Every icon button has a label. State is never told by colour alone. Text contrast is at least 4.5 to
1, which the kit's colours already give when used as named above. Everything on the computer works
with the keyboard, with a visible focus ring. Test at 1.6 text size.

## Icon

`assets/icon/icon.svg` and `icon.png`: three messages from yourself, and you, on a black tile. Android gets it as an adaptive icon (tile
`#0F0F11` as background, the bars as foreground and as the one-colour themed icon). The tray uses only the bars: one colour on macOS,
accent on the others.
