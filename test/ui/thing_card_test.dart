import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/ui/bubble.dart';
import 'package:yfme/ui/thing_card.dart';
import 'package:yfme/ui/thing_picture.dart';

import '../support/pump.dart';

void main() {
  final core = FakeCore.full();
  final devices = CardDevices([...core.now.all]);

  Future<void> show(
    WidgetTester t,
    Thing thing, {
    CardActions on = const CardActions(),
    Transfer? transfer,
    CardProblem? problem,
    String origin = '',
    double text = 1,
    Size size = const Size(390, 844),
  }) => pumpScreen(
    t,
    Scaffold(
      body: SingleChildScrollView(
        child: ThingCard(
          thing,
          devices: devices,
          on: on,
          transfer: transfer,
          problem: problem,
          origin: origin,
          wave: const [.2, .8, .5],
        ),
      ),
    ),
    text: text,
    size: size,
  );

  Future<Thing> thing(String id) async => (await core.thing(id))!;

  const says = {
    'contract': ['PDF', 'Rent contract.pdf', '2.1 MB, 14 pages', 'Desk PC', '9:12', '4'],
    'pasta': ['Reel', '0:42', 'One-pot tomato pasta, 15 minutes', 'For Sunday. Buy basil.'],
    'wifi': ['Wi-Fi at the cabin: pinecone-742', 'Copied on Desk PC'],
    'cabin': ['12 photos', 'Cabin weekend', '18:02'],
    'tinyhouse': ['How to build a tiny house for less', 'Saved, works offline', 'iPad'],
    'voice': ['0:38', '“Ask Sam about the car, and book the dentist before Friday.”'],
    'dentist': ['Dentist', 'Friday, 9:30'],
    'shopping': ['Shopping', 'Tomatoes', 'Basil', 'Pasta'],
    'headphones': ['Receipt, headphones, 129.00', 'Warranty ends 12 March 2028'],
    'studio': ['Studio project', '1,204 files, 212 GB', 'On Desk PC'],
    'parked': ['Parked here', 'Level 2, near the lift'],
    'stash': ['git stash pop'],
    'sum': ['18% of 129', '23.22'],
    'demo': ['MP3', 'Demo mix.mp3', '9 MB'],
    'poster': ['PSD', 'Poster.psd', '640 MB', 'On Desk PC'],
    'basil': ['Buy basil', 'At the market'],
    'letter': ['A note to you', 'Opens on 1 January 2027'],
    'cabinnote': ['Cabin weekend'],
  };

  for (final MapEntry(key: id, value: words) in says.entries) {
    testWidgets('$id says what it is', (t) async {
      await show(t, await thing(id));
      for (final w in words) {
        expect(find.text(w), findsOneWidget, reason: w);
      }
    });
  }

  testWidgets('every kind fits a small phone with large text', (t) async {
    for (final id in says.keys) {
      await show(
        t,
        await thing(id),
        text: 1.6,
        size: const Size(320, 844),
        transfer: Transfer(thing: id, size: 100, done: 40, state: TransferState.moving),
        on: CardActions(open: () {}, pause: (_, _) {}, copy: () {}, play: () {}),
        problem: CardProblem('It failed for a long reason.', fix: 'Sign in', onFix: () {}),
      );
      expect(t.takeException(), isNull, reason: id);
    }
  });

  testWidgets('a kind from a newer yfme shows as a file', (t) async {
    await show(t, Thing(kind: 'hologram', at: Clock.now(), f: const {'title': 'Deck'}));
    expect(find.text('Deck'), findsOneWidget);
  });

  testWidgets('mine is right and tinted, another one left with its device', (t) async {
    await show(t, await thing('pasta'));
    expect(t.getRect(find.byType(Bubble)).right, 390);
    final p = t.element(find.byType(Bubble)).yf;
    Color color() => t
        .widgetList<Material>(
          find.descendant(of: find.byType(Bubble), matching: find.byType(Material)),
        )
        .first
        .color!;
    expect(color(), p.accentSoft);
    await show(t, await thing('contract'));
    expect(t.getRect(find.byType(Bubble)).left, 0);
    expect(color(), p.surface);
  });

  testWidgets('on its way it fills with the tide and can be stopped', (t) async {
    final told = <(String, bool)>[];
    final on = CardActions(pause: (t, stop) => told.add((t.id, stop)));
    final holiday = await thing('holiday');
    final move = core.now.transfers.first;
    await show(t, holiday, transfer: move, on: on);
    expect(find.text('48 GB, 62% to Desk PC'), findsOneWidget);
    expect(t.widget<YfTide>(find.byType(YfTide)).fraction, closeTo(.62, .01));
    // The number of devices is not said before all of it is there.
    expect(find.byIcon(Ph.checks), findsNothing);
    await t.tap(find.byIcon(Ph.pause));
    await show(
      t,
      holiday,
      transfer: move.copyWith(state: TransferState.paused),
      on: on,
    );
    expect(find.text('48 GB, paused at 62%'), findsOneWidget);
    await t.tap(find.byIcon(Ph.play));
    expect(told, [('holiday', true), ('holiday', false)]);
  });

  testWidgets('waiting says for what', (t) async {
    final holiday = await thing('holiday');
    for (final (why, text) in [
      ('wifi', 'waits for Wi-Fi'),
      ('battery', 'waits for the charger'),
      ('relay', 'waits for a direct way'),
      ('asleep', 'waits until iPad wakes'),
    ]) {
      await show(
        t,
        holiday,
        transfer: Transfer(thing: 'holiday', to: 'ipad', size: 9, why: why),
      );
      expect(find.text('48 GB, $text'), findsOneWidget);
    }
  });

  testWidgets('a link being saved says so', (t) async {
    final failed = await thing('failed');
    await show(
      t,
      failed.copyWith(
        f: {
          ...failed.f,
          'save': const {'state': 'saving'},
        },
      ),
    );
    expect(find.text('Saving it now'), findsOneWidget);
    expect(t.widget<YfTide>(find.byType(YfTide)).fraction, isNull);
  });

  testWidgets('what failed says why, and offers the fix and another try', (t) async {
    var (fixed, again) = (0, 0);
    await show(
      t,
      await thing('failed'),
      on: CardActions(again: () => again++),
      problem: CardProblem(
        'The site wants you to sign in first.',
        fix: 'Sign in',
        onFix: () => fixed++,
      ),
    );
    expect(find.text('From instagram.com'), findsOneWidget);
    expect(find.text('Mum sent this'), findsOneWidget);
    expect(find.text('The site wants you to sign in first.'), findsOneWidget);
    await t.tap(find.text('Sign in'));
    await t.tap(find.text('Try again'));
    expect((fixed, again), (1, 1));
  });

  testWidgets('a line of a list is ticked in place', (t) async {
    final told = <(String, bool)>[];
    await show(
      t,
      await thing('shopping'),
      on: CardActions(tick: (f, on) => told.add((f, on)), open: () => fail('it opened')),
    );
    await t.tap(find.text('Basil'));
    await t.tap(find.text('Tomatoes'));
    expect(told, [(tickLines('Basil').first.$1, true), (tickLines('Tomatoes').first.$1, false)]);
  });

  testWidgets('it says what it was made from', (t) async {
    await show(t, await thing('dentist'), origin: 'voice');
    expect(find.text('Made from your voice note'), findsOneWidget);
  });

  testWidgets('copies are one line with the newest', (t) async {
    var opened = 0;
    await pumpScreen(
      t,
      Scaffold(
        body: CopiesCard(await thing('copy1'), devices: devices, count: 3, onTap: () => opened++),
      ),
    );
    expect(find.text('Copied on Desk PC'), findsOneWidget);
    expect(find.textContaining('and 2 more'), findsOneWidget);
    await t.tap(find.text('Copied on Desk PC'));
    expect(opened, 1);
  });

  testWidgets('without a picture there is the icon of the kind', (t) async {
    await pumpScreen(
      t,
      const Center(child: ThingPicture(null, kind: 'reel', width: 72, height: 72)),
    );
    expect(find.byIcon(Ph.filmStrip), findsOneWidget);
  });
}
