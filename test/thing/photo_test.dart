import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/thing/photo_view.dart';
import 'package:yfme/thing/thing_page.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakePaste paste;
  setUp(() {
    core = FakeCore.full()..still();
    paste = FakePaste();
  });

  Future<void> show(
    WidgetTester t, {
    String thing = 'headphones',
    Size size = const Size(390, 1000),
  }) => pumpScreen(
    t,
    ThingPage(thing: thing),
    core: core,
    size: size,
    overrides: [pasteProvider.overrideWithValue(paste)],
  );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    // A picture waits to see whether a second tap comes.
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
  }

  Finder mark(String text) =>
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == text);

  testWidgets('what was read, and its marks', (t) async {
    await show(t);
    for (final text in ['Sound Corner', '12 March 2026', '129.00', '2 year warranty']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(mark('Total 129.00'), findsOneWidget);
    expect(mark('2 year warranty'), findsWidgets);
    expect(mark('Headphones 129.00'), findsNothing);
  });

  testWidgets('words are chosen on the picture and copied', (t) async {
    await show(t);
    await tap(t, find.text('Copy text'));
    expect(paste.got?['text'], contains('Headphones 129.00\nTotal'));
    await tap(t, find.text('Words found'));
    await tap(t, mark('Headphones 129.00'));
    await tap(t, mark('Sound Corner').first);
    await tap(t, find.text('Copy 2 lines'));
    expect(paste.got?['text'], 'Sound Corner\nHeadphones 129.00');
    await tap(t, mark('Sound Corner').first);
    expect(find.text('Copy 1 line'), findsOneWidget);
    await tap(t, find.text('Tap the words you want'));
    expect(find.text('Copy text'), findsOneWidget);
  });

  testWidgets('marks stay on their words when it is made larger', (t) async {
    await show(t);
    Rect at() => t.getRect(mark('Total 129.00'));
    final (before, picture) = (at(), t.getRect(find.byType(PhotoView)));
    final where = picture.center;
    await t.tapAt(where);
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(where);
    await settle(t);
    final after = at();
    expect(after.width, closeTo(before.width * 2.5, 1));
    expect(after.center.dy - where.dy, closeTo((before.center.dy - where.dy) * 2.5, 1));
    // Larger, a drag moves the picture and does not turn to the next.
    await t.dragFrom(where, const Offset(-120, 0));
    await settle(t);
    expect(find.text('Receipt, headphones'), findsOneWidget);
    expect(at().center.dx, lessThan(after.center.dx - 60));
  });

  testWidgets('a swipe goes to the next one of the chat', (t) async {
    await show(t);
    final photos = (await core.things(const Query(kinds: {'photo'}), limit: 5)).things;
    final here = photos.indexWhere((x) => x.id == 'headphones');
    await t.drag(find.byType(PageView), const Offset(-300, 0));
    await settle(t);
    final next = photos[here + 1];
    expect(find.text(next.name), findsOneWidget);
    expect(find.text('1 of ${next.mains.length}'), findsOneWidget);
    await t.drag(find.byType(PageView), const Offset(-300, 0));
    await settle(t);
    expect(find.text('2 of ${next.mains.length}'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(t);
    expect(find.text('Receipt, headphones'), findsOneWidget);
  });

  testWidgets('a tap shows it alone', (t) async {
    await show(t);
    await tap(t, find.byType(PageView));
    expect(find.text('Share'), findsNothing);
    await tap(t, button('Older one'));
    await tap(t, button('Newer one'));
    await tap(t, button('Close'));
    expect(find.text('Share'), findsOneWidget);
  });

  testWidgets('the warning before the warranty ends', (t) async {
    await show(t);
    expect(find.text('12 February 2028'), findsOneWidget);
    await tap(t, find.text('Warn me before the warranty ends'));
    expect((await core.thing('headphones'))!.remind, isNull);
    await tap(t, find.text('Warn me before the warranty ends'));
    final r = (await core.thing('headphones'))!.remind!;
    expect(r.at, DateTime(2028, 2, 12, 9));
    expect(r.text, 'The warranty from Sound Corner ends');
    // One that the person set stays.
    final own = Remind(at: DateTime(2026, 5), text: 'Bring them back');
    await core.run(SetField('headphones', 'remind', own.toJson()));
    await settle(t);
    await tap(t, find.text('Warn me before the warranty ends'));
    expect((await core.thing('headphones'))!.remind!.text, 'Bring them back');
    await tap(t, find.text('Look at it'));
    expect(find.text('/remind?thing=headphones'), findsOneWidget);
  });

  testWidgets('its buttons', (t) async {
    await show(t);
    await tap(t, button('Pin'));
    expect((await core.thing('headphones'))!.pinned, isTrue);
    await tap(t, button('Unpin'));
    expect((await core.thing('headphones'))!.pinned, isFalse);
    await tap(t, find.text('To PDF'));
    final made = (await core.things(const Query(), limit: 1)).things.single;
    expect(made.main!.name, 'Receipt, headphones.pdf');
    await tap(t, find.text('Open'));
    expect(find.text('/thing/${made.id}'), findsOneWidget);
    for (final (what, to) in [
      (find.text('Edit'), '/edit/headphones'),
      (find.text('Share'), '/friend/headphones'),
      (button('More'), '/hold/headphones'),
    ]) {
      await show(t);
      await tap(t, what);
      expect(find.text(to), findsOneWidget);
    }
  });

  testWidgets('opening it is remembered, and one that is gone says so', (t) async {
    await core.run(const SetField('sunset', 'opened', null));
    await show(t, thing: 'sunset');
    expect((await core.thing('sunset'))!.yes('opened'), isTrue);
    expect(find.text('Read from the photo'), findsNothing);
    expect(find.text('Copy text'), findsNothing);
    await show(t, thing: 'nowhere');
    expect(find.text('It is not there any more'), findsOneWidget);
    expect(find.byIcon(Ph.trash), findsOneWidget);
  });

  testWidgets('fits everywhere', (t) async {
    for (final id in ['headphones', 'cabin']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        sizes: const [Size(320, 640), Size(390, 844), Size(860, 700), Size(1920, 1080)],
      );
    }
  });
}
