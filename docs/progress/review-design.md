# The look, reviewed

Every picture of `prototype/screens/` was laid beside a shot of the app on the story, by somebody who did not build the pages. Everything here
was seen in pictures made by tests. **Nothing was tried on a device or in a running app.**

- `test/app/every_page_test.dart` opens every page 320 and 390 wide, with 1.6 text size, dark, at 1024 and 1920, and on the first day, with
  a core that fails and one that does not answer. It fails on any overflow and writes `build/shots/at/<how>/<page>.png`.
- `test/app/keys_test.dart`: Ctrl K, Escape, and that Tab reaches all that is on the screen, on every page but the welcome and Shot.
- `test/ui/states_test.dart`: gone and failed are told apart; rows with large letters.

## In general

These differ on many pages and stay, because they are the kit's: the bar at the top stands 8 higher on pages made with `YfPage`, switches are a
little smaller, a label on a picture is dark blue and not black, the sidebar is 208 wide and begins 18 lower. Lines to tick are 44 high to press,
so lists are longer. Pink is mixed from the kit's colours, which have none. Times, names and QR codes are the story's.

## Page by page

| Page | Verdict | Changed | Stays different, and why |
|---|---|---|---|
| Main | good | | Sentence in the kit's largest size, a little larger |
| First | good | On a computer without an empty side | |
| Chat | good | A line that scrolls away is no longer cut right under the chips | |
| Kinds | good | | Code has the copy button of the spec |
| Drop | good | The arrow stays at the edge at 320; says how this device really unlocks | |
| Hold | good | Gone and failed have a next step | One button more: picking several (spec) |
| Menu | good | "Opens with" names what this device has, or the PIN | Real names of collections, so a second line |
| Search | good | | |
| Library | good | The chosen shelf scrolls into view; empty offers to drop; tiles cut no line in half | Sort button (spec) |
| Collections | good | "None yet" in place of "0, with totals" | |
| Collection | good | The two switches stand below the first four things, not below all; beside the picture on a computer | |
| Days | good | | A small arrow at "9 things", which shows them all |
| Share | good | | A cross to close it, see S5-2 |
| Reel, Photo | good | | |
| Link | good | | |
| Voice | good | | Words come after Stop, see S5 |
| Note | good | Tab reaches the second row of buttons | Undo is faint while there is nothing to undo |
| File | good | On a computer buttons and page have a widest size | Folders come first, see F3 |
| Edit | good | Gone and failed have a next step | Undo and a sign to play |
| Scan | good | | A light button, see S6 |
| Tablet | good | Shot with the drawing open; its margin to the chat is smaller | Menu button and "More"; the page keeps its own margins; no dots on a kept drawing |
| Clipboard | good | On a computer "Paste several in order" is as wide as its words | "Links" is a fifth chip; "Picture", see S7 |
| Keyboard | read, not seen | | Native: `KeysView.kt` and `KeyboardViewController.swift` were compared with the picture as code only |
| Remember, Remind | good | "On this day" has full lines only | In order of time; a plus at "For later" |
| Transfers | good | Two columns on a computer; the button goes below with large letters | |
| Devices | good | "Nothing is kept here yet" on the first day | |
| Device | good | Two columns on a computer | |
| Pair | good | | Plain ground behind the camera's frame |
| Storage | good | Two columns on a computer | "Space it may use" (spec) |
| Friend | good | | Share button; says who can get it (spec) |
| Rules | good | An empty card said nothing on a phone without folders | Arrows on lines that open something |
| Hidden | good | | |
| History | good | "Bring back" goes below on narrow phones | |
| Settings | good | "Up to 1080p", before "1080 lines"; "Up to 4K" | More rows, see S10-2 |
| Sites | good | Sidebar can be reached by keys | Reddit, Vimeo, "Another site" |
| Backup | good | | "Use another disk", "Bring a backup back" |
| Extras | good | | Only the side of this phone; a line for the keyboard, see S7 |
| PCPair | good | | Two lines more, see S9 |
| PCChat | good | Escape closes the thing at the side | |
| PCLibrary | good | | |
| PCDrop | good | | Cannot name what is dragged, see S12 |
| PCPicker, PCPopup | good | | Shot without another app behind |
| PCDevices | good | | "Away from home"; not "checked last night", which the story does not say |
| PCRules, PCRemember, PCSettings | good | | "Add a folder", "For later" and more settings below what the picture shows |

## Found and mended everywhere

- **Keys.** Ctrl K worked only in the chat. On a page with nothing to press, Tab stood still and never came to the sidebar; in the library it had
  to go through every tile first. Now Shift Tab from the top of a page goes to the sidebar. Escape goes back and closes the side.
- **A page kept what it showed before** when its address changed to another thing or tab. It begins anew now; the library keeps its words.
- **Large letters.** Names of sliders were cut (`SliderRow`), words beside a button broke into single syllables (`ButtonRow`), numbers in the
  sidebar pushed the names out.
- **Waiting.** Ten pages were blank for as long as the answer took. After 0.4 s they show that they read (`Waiting`).
- **Failed is not gone.** A thing that could not be read was said to be removed (`NoThing`).
- **Ink in the dark** could not be seen among the colours of the pen.

Searched for in our own code: `TODO`, `FIXME`, "coming soon", "not implemented", exclamation marks, "please", "sorry" and dashes on the screen.
None, but for a comment of Flutter's Linux template and code that a tool writes; the bundled QuickJS has its own. The empty callbacks in `lib`
swallow a click or a key on purpose (`picker.dart`, `drop_box.dart`, `note.dart`, `pen_canvas.dart`) or belong to a sidebar list that is empty.
