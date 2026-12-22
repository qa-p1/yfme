import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/popup.dart';
import 'package:yfme/system/windows.dart';
import 'package:yfme/ui/kind_chips.dart';

import '../support/fake_window.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/told.dart';

const _page = PopupPage(
  things: ChatThings(shelf: Shelf.all, short: true),
  box: ChatBox(paste: false),
);

void main() {
  late ToldCore core;
  late FakeWindow window;
  setUp(() {
    core = ToldCore(on: 'pc');
    window = FakeWindow();
  });

  Future<void> open(WidgetTester t, {bool small = true, Size? size, double text = 1}) => pumpScreen(
    t,
    small ? _page : behind(_page),
    core: core,
    size: size ?? (small ? PopupPage.size : const Size(1280, 820)),
    text: text,
    overrides: [if (small) smallWindowProvider.overrideWithValue(window)],
  );

  testWidgets('drops what is written, from its own window', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField), 'Buy basil');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
    expect(find.text('Buy basil'), findsOneWidget);
  });

  testWidgets('its buttons show pages in yfme itself, or close it', (t) async {
    await open(t);
    await t.tap(iconButton('Search'));
    await t.tap(iconButton('Open yfme'));
    await t.tap(iconButton('Close'));
    expect(window.did, ['open /search', 'open /chat', 'hide']);
    await t.tap(find.byType(TextField));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(window.did.last, 'hide');
  });

  testWidgets('as a page of yfme', (t) async {
    await pumpScreen(t, _page, core: core, size: const Size(1280, 820));
    expect(iconButton('Close'), findsNothing);
    await t.tap(iconButton('Search'));
    await settle(t);
    expect(find.text('/search'), findsOneWidget);
    await pumpScreen(t, _page, core: core, size: const Size(1280, 820));
    await t.tap(iconButton('Open yfme'));
    await settle(t);
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('empty, small, with large letters', (t) async {
    final s = t.ensureSemantics();
    await squeeze(
      t,
      ({required size, required text, required dark}) => open(t, size: size, text: text),
    );
    checkButtons(t);
    core = ToldCore(empty: true);
    await open(t);
    expect(find.text('Nothing here'), findsOneWidget);
    expect(const Drop().isEmpty, isTrue);
    s.dispose();
  });

  testWidgets('PCPopup', (t) async {
    await shoot(t, 'PCPopup', _page, core: core, size: const Size(1280, 820));
  });
}
