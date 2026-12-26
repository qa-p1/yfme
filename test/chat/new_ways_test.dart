import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/chat/drop.dart';
import 'package:yfme/chat/new_ways.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/more/scan_code.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/system/scanner.dart';
import 'package:yfme/thing/note/plain.dart';
import 'package:yfme/ui/bar_code.dart';
import 'package:yfme/ui/qr_card.dart';
import 'package:yfme/ui/thing_body.dart' show noteLines;

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakePicker picker;
  late FakeScanner scanner;
  setUp(() {
    core = FakeCore.full()..still();
    picker = FakePicker();
    scanner = FakeScanner();
  });

  Future<void> show(WidgetTester t, Widget page) => pumpScreen(
    t,
    page,
    core: core,
    size: const Size(390, 1200),
    overrides: [
      pickerProvider.overrideWithValue(picker),
      placesProvider.overrideWithValue(FakePlaces()),
      scannerProvider.overrideWithValue(scanner),
    ],
  );
  Future<void> box(WidgetTester t) => show(
    t,
    const Scaffold(
      body: Column(mainAxisAlignment: MainAxisAlignment.end, children: [ChatBox()]),
    ),
  );
  Future<void> say(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField).first, text);
    await settle(t);
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
  }

  Future<void> tap(WidgetTester t, String text) async {
    await Scrollable.ensureVisible(t.element(find.text(text).last), alignment: .5);
    await t.pump();
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  Future<Thing> newest([Query q = const Query()]) async =>
      (await core.things(q, limit: 1)).things.single;
  Future<void> quiet(WidgetTester t) => t.pump(const Duration(seconds: 6));

  testWidgets('a timer, said at once or put together', (t) async {
    await box(t);
    await t.enterText(find.byType(TextField), '@timer 10 minutes for the pasta');
    await settle(t);
    expect(find.text('Rings in 10 minutes'), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
    var got = await newest();
    expect((got.kind, got.title), ('event', 'The pasta'));
    expect(got.remind!.at!.difference(Clock.now()).inSeconds, inInclusiveRange(590, 600));
    expect(find.text('It rings in 10 minutes'), findsOneWidget);
    await quiet(t);

    await show(t, const DropPage());
    await tap(t, 'Timer');
    await tap(t, '5 minutes');
    await tap(t, 'Start it');
    got = await newest();
    expect(got.title, 'Timer, 5 minutes');
    await quiet(t);
    await show(t, const DropPage());
    await tap(t, 'Timer');
    await t.enterText(field('Or another time, like 25 minutes'), 'soon');
    await tap(t, 'Start it');
    expect(find.text('Write how long, like 25 minutes'), findsOneWidget);
    await t.enterText(field('Or another time, like 25 minutes'), '25 minutes');
    await t.enterText(field('What for'), 'Bread');
    await tap(t, 'Start it');
    got = await newest();
    expect(got.title, 'Bread');
    expect(got.remind!.at!.difference(Clock.now()).inMinutes, inInclusiveRange(24, 25));
    await quiet(t);
  });

  testWidgets('a timer can be neither hidden nor gone before it rings', (t) async {
    await show(t, const DropPage());
    await tap(t, 'Remove it after a day');
    await tap(t, 'Timer');
    expect(find.textContaining('It has to stay until its day'), findsOneWidget);
    expect(find.text('A timer'), findsNothing);
    await quiet(t);
  });

  testWidgets('the diary is one note a day, with a line for each time', (t) async {
    await box(t);
    await say(t, '@diary swam in the lake');
    final first = await newest(const Query(tag: 'diary'));
    expect(first.kind, 'note');
    expect(first.title, startsWith('Diary, '));
    await say(t, '@diary and it was cold');
    final again = await newest(const Query(tag: 'diary'));
    expect(again.id, first.id);
    expect(
      [for (final l in noteLines(again)) l.split('  ').last],
      ['swam in the lake', 'and it was cold'],
    );
    await quiet(t);
    Clock.start(Clock.now().add(const Duration(days: 1)));
    await say(t, '@diary a new day');
    expect((await newest(const Query(tag: 'diary'))).id, isNot(first.id));
    await quiet(t);

    await show(t, const DropPage());
    await tap(t, 'Diary');
    await t.enterText(field('What happened?'), 'Rain');
    await settle(t);
    await tap(t, 'Write it down');
    expect(noteLines(await newest(const Query(tag: 'diary'))).last, endsWith('Rain'));
    await quiet(t);
  });

  testWidgets('what was spent stands under Receipts', (t) async {
    await box(t);
    await say(t, '@spent £12.50 on lunch');
    var got = await newest(const Query(fact: 'total'));
    expect((got.title, got.words, got.fact('total')), ('Lunch', '£12.50', '12.50'));
    await quiet(t);
    await say(t, '@spent lunch');
    expect(find.text('What you spent'), findsOneWidget);
    await tap(t, 'Drop it');
    expect(find.text('Write an amount, like 12.50'), findsOneWidget);
    await t.enterText(field('How much'), '3');
    await tap(t, 'Drop it');
    got = await newest(const Query(fact: 'total'));
    expect((got.title, got.fact('total')), ('Lunch', '3.00'));
    await quiet(t);
  });

  testWidgets('a birthday comes every year', (t) async {
    await box(t);
    await say(t, '@birthday Ana’s birthday is on 3 May');
    final got = await newest();
    expect(got.title, 'Ana’s birthday');
    final r = got.remind!;
    expect((r.every, r.at!.month, r.at!.day, r.at!.hour), ('year', 5, 3, 9));
    expect(r.at!.isAfter(Clock.now()), isTrue);
    await quiet(t);
    await say(t, '@birthday Sam');
    expect(find.text('A birthday'), findsOneWidget);
    await tap(t, 'Drop it');
    expect(find.text('The day is missing'), findsOneWidget);
    await tap(t, 'Pick the day');
    await t.tap(find.text('OK'));
    await settle(t);
    await tap(t, 'Drop it');
    expect((await newest()).title, 'Sam’s birthday');
    await quiet(t);
  });

  testWidgets('a birthday on 29 February stays there', (t) async {
    await box(t);
    await say(t, '@birthday Leo 29 February');
    final got = await newest();
    final at = got.remind!.at!;
    expect((at.month, at.day, at.hour), (2, 29, 9));
    // It comes in the years between too, counted from the last one, which does not ring any more.
    expect((at.year, got.yes('remind_done')), (2024, true));
    await quiet(t);
  });

  testWidgets('where the car stands, and the way back to it', (t) async {
    await box(t);
    await say(t, '@parked level 3, by the lift');
    final got = await newest();
    expect((got.kind, got.title, got.note), ('place', 'Car', 'level 3, by the lift'));
    expect(got.place!.lat, 54.97);
    expect(got.tags, contains('car'));
    await quiet(t);
  });

  testWidgets('a secret is hidden from the start', (t) async {
    await box(t);
    await say(t, '@secret the door code is 4711');
    // It is locked, and hiding needs the key.
    await t.enterText(find.byType(TextField).last, '2580');
    await tap(t, 'Unlock');
    expect(find.text('A secret'), findsOneWidget);
    await t.enterText(field('A name for it'), 'Door');
    await tap(t, 'Hide it');
    expect((await newest()).title, isNot('Door'));
    final got = core.story.things.values.where((x) => x.title == 'Door').single;
    expect((got.words, got.yes('hidden')), ('the door code is 4711', true));
    expect(core.now.lock.open, isFalse, reason: 'it was unlocked only for this');
    await quiet(t);
  });

  testWidgets('a shop card, written down', (t) async {
    await box(t);
    await say(t, '@card Corner shop 4006 3813 33931');
    await tap(t, 'Drop it');
    final got = await newest();
    expect((got.kind, got.title, got.words), ('code', 'Corner shop', '4006381333931'));
    await show(t, PlainPage(got));
    expect(find.byType(BarCard), findsOneWidget);
    await tap(t, 'Show a square');
    await show(t, PlainPage((await core.thing(got.id))!));
    expect(find.byType(QrCard), findsOneWidget);
    // The number stands nowhere in the chat, only on its page.
    await show(t, const DropPage());
    await tap(t, 'Shop card');
    await tap(t, 'Drop it');
    expect(find.text('Scan the card, or write its number'), findsOneWidget);
    expect(find.text('Scan the card'), findsOneWidget);
  });

  testWidgets('the camera gives the code of a card to the page that asked', (t) async {
    String? got;
    await show(
      t,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              got = await Navigator.of(context)
                  .push<String>(MaterialPageRoute(builder: (_) => const ScanCodePage(only: true))),
          child: const Text('go'),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await settle(t);
    scanner.code('https://a.example/1');
    scanner.code('https://a.example/1');
    await settle(t);
    expect(got, 'https://a.example/1');
    expect(find.text('go'), findsOneWidget);
  });

  testWidgets('their sheets fit everywhere', (t) async {
    await everywhere(t, () => const Scaffold(body: SingleChildScrollView(child: ShopCardSheet())));
  });

  testWidgets('pictures', (t) async {
    await shoot(
      t,
      'Shop-card',
      PlainPage(
        Thing(
          id: 'card',
          kind: 'code',
          at: Clock.now(),
          f: const {'title': 'Corner shop', 'text': '4006381333931', 'card': 'bars'},
        ),
      ),
    );
  });
}
