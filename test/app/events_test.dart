import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/ring_page.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/thing/reel.dart';

import '../support/pump.dart';

/// Remembers what it was told.
class _Told extends FakeCore {
  _Told() : super.of(Story.full());
  final told = <Command>[];

  @override
  Future<Map<String, Object?>> run(Command c) async {
    told.add(c);
    return c is AnswerJoin ? const {} : super.run(c);
  }
}

void main() {
  setUpAll(loadFonts);
  tearDown(Clock.reset);

  Future<_Told> open(WidgetTester t, {Size size = const Size(390, 844)}) async {
    final core = _Told()..still();
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Yfme(core: core));
    await settle(t);
    return core;
  }

  testWidgets('a word from the core shows on any page, for a moment', (t) async {
    final core = await open(t);
    core.raise(const Toast('A device joined'));
    await settle(t);
    expect(find.text('A device joined'), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
    await settle(t);
    expect(find.text('A device joined'), findsNothing);
  });

  testWidgets('what was printed for another device is said, also when it did not work', (t) async {
    final core = await open(t);
    core.raise(const Printed('wifi', from: 'My phone'));
    await settle(t);
    expect(find.text('Printed for My phone'), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
    core.raise(const Printed('wifi', from: 'My phone', problem: 'not_supported'));
    await settle(t);
    expect(find.textContaining('could not be printed for My phone'), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
    await settle(t);
  });

  testWidgets('what another device opens here opens at its second', (t) async {
    final core = await open(t);
    core.raise(const OpenThing('pasta', ms: 6000, from: 'pc'));
    await settle(t);
    expect(t.widget<ReelPage>(find.byType(ReelPage)).ms, 6000);
    Navigator.of(t.element(find.byType(ReelPage))).pop();
    await settle(t);
    expect(find.byType(ChatPage), findsOneWidget);
  });

  testWidgets('a ring is one page, however often it is asked, and a tap stops it', (t) async {
    final core = await open(t);
    core
      ..raise(const RingRequest('Desk PC'))
      ..raise(const RingRequest('Desk PC'));
    await settle(t);
    expect(find.byType(RingPage), findsOneWidget);
    expect(find.textContaining('Desk PC'), findsOneWidget);
    await t.tapAt(const Offset(200, 700));
    await settle(t);
    expect(find.byType(RingPage), findsNothing);
    core.raise(const RingRequest(''));
    await settle(t);
    expect(find.textContaining('Another device'), findsOneWidget);
    await t.pump(const Duration(seconds: 61));
    await settle(t);
    expect(find.byType(RingPage), findsNothing);
  });

  testWidgets('two chats become one only on a yes', (t) async {
    final core = await open(t);
    core.raise(const PairAsk('iPad', theirs: 1, ours: 4218));
    await settle(t);
    expect(find.text('Put both chats together?'), findsOneWidget);
    expect(find.textContaining('iPad has 1 thing, this device has 4,218 things'), findsOneWidget);
    await t.tap(find.text('Put them together'));
    await settle(t);
    expect((core.told.single as AnswerJoin).toJson(), const AnswerJoin(true).toJson());

    core.raise(const PairAsk('iPad', theirs: 3, ours: 4218));
    await settle(t);
    await t.tapAt(const Offset(200, 20));
    await settle(t);
    expect((core.told.last as AnswerJoin).toJson(), const AnswerJoin(false).toJson());
    expect(core.told, hasLength(2));
  });

  testWidgets('a backup and a printer that failed say so', (t) async {
    final core = await open(t);
    core.raise(const BackedUp());
    core.raise(const BackedUp(problem: 'stopped'));
    core.raise(const Printed('receipt'));
    await settle(t);
    expect(find.textContaining('did not work'), findsNothing);
    core.raise(const BackedUp(problem: 'disk_full'));
    await settle(t);
    expect(find.textContaining('The backup did not work. The disk is full'), findsOneWidget);
    await t.tap(find.text('Look'));
    await settle(t);
    expect(find.text('Your stuff'), findsOneWidget);
    core.raise(const Printed('receipt', problem: 'not_supported'));
    await settle(t);
    expect(find.textContaining('It could not be printed'), findsOneWidget);
  });
}
