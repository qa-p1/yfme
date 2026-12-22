import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/picker.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/windows.dart';
import 'package:yfme/ui/night.dart';

import '../support/fake_window.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

/// Says `pasted: false`, as where no app may type into another.
class Refuses extends ToldCore {
  Refuses() : super(on: 'pc');
  @override
  Future<Map<String, Object?>> run(Command c) async {
    final got = await super.run(c);
    return c is PasteThing ? {...got, 'pasted': false} : got;
  }
}

void main() {
  late ToldCore core;
  late FakeWindow window;
  setUp(() {
    core = ToldCore(on: 'pc');
    window = FakeWindow();
  });

  Future<List<Thing>> copies() async =>
      (await core.things(const Query(kinds: {'clip'}, clips: true))).things;

  Future<void> open(
    WidgetTester t, {
    bool small = true,
    Size size = const Size(560, 414),
    double text = 1,
  }) => pumpScreen(
    t,
    small ? const Night(child: PickerPage()) : behind(const Night(child: PickerPage())),
    core: core,
    size: size,
    text: text,
    dark: true,
    overrides: [
      if (small) smallWindowProvider.overrideWithValue(window),
      pasteProvider.overrideWithValue(FakePaste()),
    ],
  );

  Future<void> press(WidgetTester t, LogicalKeyboardKey k, {bool shift = false}) async {
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(t);
  }

  testWidgets('Enter pastes the first one, after the window is gone', (t) async {
    final all = await copies();
    await open(t);
    expect(find.text('Here, just now'), findsOneWidget);
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteThing>().toJson(), PasteThing(all.first.id).toJson());
    expect(window.did, ['hide']);
  });

  testWidgets('Shift Enter, and the pill, paste without styling', (t) async {
    await open(t);
    await press(t, LogicalKeyboardKey.enter, shift: true);
    expect(core.last<PasteThing>().plain, isTrue);
    await t.tap(find.text('Plain text'));
    await settle(t);
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteThing>().plain, isTrue);
    await t.tap(find.text('Plain text'));
    await settle(t);
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteThing>().plain, isFalse);
  });

  testWidgets('a number pastes its row; with words written it is a letter', (t) async {
    final all = await copies();
    await open(t);
    await press(t, LogicalKeyboardKey.digit3);
    expect(core.last<PasteThing>().id, all[2].id);
    core.told.clear();
    await t.enterText(find.byType(TextField), 'mill');
    await settle(t);
    expect(find.textContaining('14 Mill Lane'), findsNWidgets(2));
    expect(find.text('Picture'), findsNothing);
    await press(t, LogicalKeyboardKey.digit1);
    await press(t, LogicalKeyboardKey.space);
    expect(core.told, isEmpty);
    expect(find.text('2 picked'), findsNothing);
    // Once the arrows were used, they mean rows again.
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.digit1);
    expect(core.last<PasteThing>().id, all.first.id);
  });

  testWidgets('the arrows walk, and a tap pastes', (t) async {
    final all = await copies();
    await open(t);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteThing>().id, all[1].id);
    for (var i = 0; i < 30; i++) {
      await press(t, LogicalKeyboardKey.pageDown);
    }
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteThing>().id, all.last.id);
    window.comes.add(null);
    await settle(t);
    await t.tap(find.text('Picture'));
    await settle(t);
    expect(core.last<PasteThing>().id, all[2].id);
  });

  testWidgets('Space picks several, which are pasted in that order', (t) async {
    final all = await copies();
    await open(t);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.space);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.space);
    await press(t, LogicalKeyboardKey.digit3);
    await press(t, LogicalKeyboardKey.digit3);
    expect(find.text('Paste 2 in order'), findsOneWidget);
    await press(t, LogicalKeyboardKey.enter);
    expect(core.last<PasteInOrder>().ids, [all[1].id, all[0].id]);
    expect(find.text('The first is ready. Each paste gives the next one.'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(window.did, ['hide', 'peek', 'hide']);
  });

  testWidgets('a long press picks too, and the button pastes them', (t) async {
    await open(t);
    await t.longPress(find.text('Picture'));
    await settle(t);
    await t.tap(find.text('Budget.xlsx and 2 more'));
    await settle(t);
    await t.tap(find.text('Paste 2 in order'));
    await settle(t);
    expect(core.last<PasteInOrder>().ids, hasLength(2));
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('Esc closes, and it comes up anew', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField), 'cabin');
    await settle(t);
    await press(t, LogicalKeyboardKey.escape);
    expect(window.did, ['hide']);
    window.comes.add(null);
    await settle(t);
    expect(find.text('Picture'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('says so where it cannot paste by itself, and when it fails', (t) async {
    core = Refuses();
    await open(t);
    await press(t, LogicalKeyboardKey.enter);
    expect(find.text('It is copied. Press Ctrl V to paste it.'), findsOneWidget);
    expect(window.did, ['hide', 'hide', 'peek']);
    await t.pump(const Duration(seconds: 3));
    window.comes.add(null);
    await settle(t);
    core.fails = const AppFailure('not_here');
    await press(t, LogicalKeyboardKey.enter);
    expect(find.text(const AppFailure('not_here').text), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('as a page of yfme it copies and goes back', (t) async {
    await open(t, small: false, size: const Size(1280, 820));
    await t.tap(find.text('Picture'));
    await settle(t);
    expect(core.last<CopyThing>().id, (await copies())[2].id);
    expect(find.byType(PickerPage), findsNothing);
    await open(t, small: false, size: const Size(1280, 820));
    await press(t, LogicalKeyboardKey.escape);
    expect(find.byType(PickerPage), findsNothing);
  });

  testWidgets('empty: nothing copied, not kept, nothing like that', (t) async {
    core = ToldCore(empty: true);
    await open(t);
    expect(find.text('Nothing copied yet'), findsOneWidget);
    await core.run(const Setting('clip_watch', false));
    await settle(t);
    await t.tap(find.text('Keep what I copy'));
    await settle(t);
    expect(core.last<Setting>().toJson(), const Setting('clip_watch', true).toJson());
    await t.enterText(find.byType(TextField), 'zebra');
    await settle(t);
    expect(find.text('Nothing like that'), findsOneWidget);
  });

  testWidgets('fits small and with large letters, and every button has a name', (t) async {
    final s = t.ensureSemantics();
    for (final small in [true, false]) {
      await squeeze(
        t,
        ({required size, required text, required dark}) =>
            open(t, small: small, size: size, text: text),
      );
    }
    checkButtons(t);
    s.dispose();
  });

  testWidgets('PCPicker', (t) async {
    await shoot(
      t,
      'PCPicker',
      const Night(child: PickerPage()),
      core: core,
      size: const Size(1280, 820),
      light: false,
    );
  });
}
