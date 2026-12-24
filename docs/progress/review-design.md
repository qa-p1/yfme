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

- **Main**: good. Stays different: Sentence in the kit's largest size, a little larger.
- **First**: good. Changed: On a computer without an empty side.
- **Chat**: good. Changed: A line that scrolls away is no longer cut right under the chips.
- **Kinds**: good. Stays different: Code has the copy button of the spec.
- **Drop**: good. Changed: The arrow stays at the edge at 320; says how this device really unlocks.
- **Hold**: good. Changed: Gone and failed have a next step. Stays different: One button more: picking several (spec).
- **Menu**: good. Changed: "Opens with" names what this device has, or the PIN. Stays different: Real names of collections, so a second line.
- **Search**: good.
- **Library**: good. Changed: The chosen shelf scrolls into view; empty offers to drop; tiles cut no line in half. Stays different: Sort button (spec).
- **Collections**: good. Changed: "None yet" in place of "0, with totals".
- **Collection**: good. Changed: The two switches stand below the first four things, not below all; beside the picture on a computer.
- **Days**: good. Stays different: A small arrow at "9 things", which shows them all.
- **Share**: good. Stays different: A cross to close it, see S5-2.
- **Reel, Photo**: good.
- **Link**: good.
- **Voice**: good. Stays different: Words come after Stop, see S5.
- **Note**: good. Changed: Tab reaches the second row of buttons. Stays different: Undo is faint while there is nothing to undo.
- **File**: good. Changed: On a computer buttons and page have a widest size. Stays different: Folders come first, see F3.
- **Edit**: good. Changed: Gone and failed have a next step. Stays different: Undo and a sign to play.
- **Scan**: good. Stays different: A light button, see S6.
- **Tablet**: good. Changed: Shot with the drawing open; its margin to the chat is smaller. Stays different: Menu button and "More"; the page keeps its own margins; no dots on a kept drawing.
- **Clipboard**: good. Changed: On a computer "Paste several in order" is as wide as its words. Stays different: "Links" is a fifth chip; "Picture", see S7.
- **Keyboard**: read, not seen. Stays different: Native: `KeysView.kt` and `KeyboardViewController.swift` were compared with the picture as code only.
- **Remember, Remind**: good. Changed: "On this day" has full lines only. Stays different: In order of time; a plus at "For later".
- **Transfers**: good. Changed: Two columns on a computer; the button goes below with large letters.
- **Devices**: good. Changed: "Nothing is kept here yet" on the first day.
- **Device**: good. Changed: Two columns on a computer.
- **Pair**: good. Stays different: Plain ground behind the camera's frame.
- **Storage**: good. Changed: Two columns on a computer. Stays different: "Space it may use" (spec).
- **Friend**: good. Stays different: Share button; says who can get it (spec).
- **Rules**: good. Changed: An empty card said nothing on a phone without folders. Stays different: Arrows on lines that open something.
- **Hidden**: good.
- **History**: good. Changed: "Bring back" goes below on narrow phones.
- **Settings**: good. Changed: "Up to 1080p", before "1080 lines"; "Up to 4K". Stays different: More rows, see S10-2.
- **Sites**: good. Changed: Sidebar can be reached by keys. Stays different: Reddit, Vimeo, "Another site".
- **Backup**: good. Stays different: "Use another disk", "Bring a backup back".
- **Extras**: good. Stays different: Only the side of this phone; a line for the keyboard, see S7.
- **PCPair**: good. Stays different: Two lines more, see S9.
- **PCChat**: good. Changed: Escape closes the thing at the side.
- **PCLibrary**: good.
- **PCDrop**: good. Stays different: Cannot name what is dragged, see S12.
- **PCPicker, PCPopup**: good. Stays different: Shot without another app behind.
- **PCDevices**: good. Stays different: "Away from home"; not "checked last night", which the story does not say.
- **PCRules, PCRemember, PCSettings**: good. Stays different: "Add a folder", "For later" and more settings below what the picture shows.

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
