import 'package:flutter_map/flutter_map.dart' show TileCoordinates, TileLayer, TileProvider;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/more/coming.dart';
import 'package:yfme/more/remember.dart';
import 'package:yfme/ui/old_card.dart';
import 'package:yfme/more/remind.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/notify.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/ui/when_text.dart';

import '../support/fake_bell.dart';
import '../support/pump.dart';
import '../support/checks.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

class _NoTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class FakePlaces implements Places {
  AppFailure? fails;
  PlaceRight right = PlaceRight.always;
  int asked = 0;
  int opened = 0;
  ValueChanged<Spot>? moved;

  @override
  Future<Spot> here() async => fails == null ? (lat: 54.97, lon: -1.61) : throw fails!;

  /// The system was not asked yet.
  bool fresh = false;
  @override
  Future<PlaceRight?> given() async => fresh ? null : right;
  @override
  Future<PlaceRight> askAlways() async {
    asked++;
    return right;
  }

  @override
  Future<void> openSettings() async => opened++;
  @override
  Widget map({
    required Spot at,
    required bool known,
    required int metres,
    required Color colour,
    required ValueChanged<Spot> onMoved,
    ValueKey<Object>? key,
  }) {
    moved = onMoved;
    return const ColoredBox(color: Color(0xFFDDE5DD));
  }
}

void main() {
  late ToldCore core;
  late FakePlaces places;
  late FakeOpener opener;
  late List<Override> overrides;
  setUp(() {
    core = ToldCore();
    overrides = [
      placesProvider.overrideWithValue(places = FakePlaces()),
      fileOpenerProvider.overrideWithValue(opener = FakeOpener()),
    ];
  });

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await settle(t);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Future<void> remind(WidgetTester t, {String? thing, String? text}) => pumpScreen(
    t,
    RemindPage(thing: thing, text: text),
    core: core,
    overrides: overrides,
  );

  /// The reminder that was made last.
  Remind made() => core.story.things.values.lastWhere((t) => t.id.startsWith('new')).remind!;

  group('Remember', () {
    testWidgets('pictures', (t) async {
      await shoot(
        t,
        'Remember',
        behind(const RememberPage()),
        core: core,
        size: const Size(390, 979),
      );
      t.view
        ..physicalSize = const Size(1280, 820)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: Yfme(
            core: ToldCore(on: 'pc')..still(),
            first: '/remember',
          ),
        ),
      );
      await settle(t);
      await save(t, key, 'PCRemember-light');
    });

    testWidgets('everywhere', (t) async {
      await everywhere(t, () => const RememberPage());
      await everywhere(t, () => const RememberPage(), core: FakeCore.empty);
      await everywhere(
        t,
        () => const RememberPage(),
        core: () => FakeCore.full(on: 'pc'),
        sizes: const [Size(860, 700), Size(1920, 1000)],
      );
    });

    testWidgets('the next one is ticked off, and the next moves up', (t) async {
      await pumpScreen(t, const RememberPage(), core: core);
      expect(find.text('5 things coming up'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Done'));
      await settle(t);
      expect(core.last<RemindDone>().thing, 'dentist');
      expect(find.text('4 things coming up'), findsOneWidget);
      expect(find.text('Dentist'), findsNothing);
      // The ticket is next now, and has nothing to tick.
      expect(find.bySemanticsLabel('Done'), findsNothing);
    });

    testWidgets('ticking moves a to-do to the done ones, and back', (t) async {
      await pumpScreen(t, const RememberPage(), core: core);
      expect(find.text('2 of 5'), findsOneWidget);
      await tapText(t, 'Firewood');
      expect(find.text('3 of 5'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Firewood')).dy,
        lessThan(t.getTopLeft(find.text('Ask Sam about the car')).dy),
      );
      await tapText(t, 'Firewood');
      expect(find.text('2 of 5'), findsOneWidget);
    });

    test('a line of a list is ticked in the list', () {
      final line = ToDo.fromJson(const {
        'thing': 'shopping',
        'line': 'tick/1',
        'text': 'Basil',
        'done': false,
        'list': 'Shopping',
      });
      expect(line.tick(), const SetField('shopping', 'tick/1', true));
    });

    testWidgets('a tap opens the thing, or the reminder itself', (t) async {
      await pumpScreen(t, const RememberPage(), core: core);
      await tapText(t, 'One-pot tomato pasta');
      expect(find.text('/thing/pasta'), findsOneWidget);
      await pumpScreen(t, const RememberPage(), core: core);
      await tapText(t, 'Buy basil');
      expect(find.text('/remind?thing=basil'), findsOneWidget);
    });

    testWidgets('a note for later is written, and stays closed', (t) async {
      await pumpScreen(t, const RememberPage(), core: core);
      await tapText(t, 'A note to you');
      expect(find.text('It stays closed until 1 January'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Write something for later'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'Did it rain?');
      await settle(t);
      await tapText(t, 'In a month');
      await tapText(t, 'Close it until then');
      final kept = core.story.things.values.last;
      expect(kept.f['opens'], DateTime(2026, 5, 2, 0).millisecondsSinceEpoch);
      expect(find.text('Opens on 2 May'), findsOneWidget);
      expect(find.text('Did it rain?'), findsNothing);
    });

    testWidgets('one old thing is brought back, until that is switched off', (t) async {
      await pumpScreen(t, const RememberPage(), core: core);
      expect(find.byType(OldCard), findsOneWidget);
      await tapText(t, 'Open');
      expect(find.textContaining('/thing/'), findsOneWidget);
      await pumpScreen(t, const RememberPage(), core: core);
      await tapText(t, 'Let it go');
      expect(core.last<Remove>().ids, hasLength(1));
      await tapText(t, 'Bring back old things');
      expect(core.now.on('bring_back_old'), isFalse);
      expect(find.byType(OldCard), findsNothing);
    });

    testWidgets('nothing to remember says how to begin', (t) async {
      core = ToldCore(empty: true);
      await pumpScreen(t, const RememberPage(), core: core);
      expect(find.text('Nothing to remember'), findsOneWidget);
      await tapText(t, 'New reminder');
      expect(find.text('/remind'), findsOneWidget);
    });

    testWidgets('a computer shows this day of other years', (t) async {
      await pumpScreen(
        t,
        const RememberPage(),
        core: ToldCore(on: 'pc'),
        size: const Size(1280, 820),
      );
      expect(find.text('2 years ago'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('The shoes you didn’t buy'));
      await settle(t);
      expect(find.text('/thing/shoes'), findsOneWidget);
    });
  });

  group('Remind', () {
    testWidgets('pictures', (t) async {
      Widget page() => behind(const RemindPage(text: 'dentist tomorrow at half nine'));
      const size = Size(390, 847);
      await shoot(t, 'Remind', page(), core: core, size: size, light: false, overrides: overrides);
      await shoot(
        t,
        'Remind-place',
        page(),
        core: core,
        size: size,
        light: false,
        overrides: overrides,
        before: () => tapText(t, 'At a place'),
      );
      await shoot(
        t,
        'Remind-pc',
        page(),
        core: core,
        size: size,
        light: false,
        overrides: overrides,
        before: () => tapText(t, 'On my PC'),
      );
      await shoot(
        t,
        'Remind-map',
        page(),
        core: core,
        size: size,
        light: false,
        overrides: overrides,
        before: () async {
          await tapText(t, 'At a place');
          await tapText(t, 'Another place');
        },
      );
    });

    testWidgets('everywhere', (t) async {
      for (final text in ['', 'dentist tomorrow at half nine', 'bread when I get home']) {
        await everywhere(t, () => RemindPage(text: text), overrides: overrides);
      }
    });

    testWidgets('what is written shows below within 50 ms', (t) async {
      await remind(t);
      expect(find.text('What is it?'), findsOneWidget);
      for (final (text, title, line) in const [
        ('dentist tomorrow at half nine', 'Dentist', 'Tomorrow, Friday, 9:30'),
        ('dentist tomorrow at half ten', 'Dentist', 'Tomorrow, Friday, 10:30'),
        ('call mum on sunday at 11', 'Call mum', 'Sunday, 5 April, 11:00'),
        ('water the plants every day at 8', 'Water the plants', 'Every day, from tomorrow, 8:00'),
        ('buy stamps', 'Buy stamps', 'No time yet. It goes to your to-dos.'),
      ]) {
        await t.enterText(find.byType(TextField), text);
        await t.pump(const Duration(milliseconds: 25));
        await t.pump(const Duration(milliseconds: 25));
        expect(find.text(title), findsOneWidget, reason: text);
        expect(find.text(line), findsOneWidget, reason: text);
      }
    });

    testWidgets('each quick time changes the words', (t) async {
      await remind(t, text: 'dentist tomorrow at half nine');
      for (final (chip, line) in const [
        ('In 1 hour', 'Today, Thursday, 11:24'),
        ('Tonight', 'Today, Thursday, 20:00'),
        ('Tomorrow', 'Tomorrow, Friday, 9:00'),
        ('Next week', 'Monday, 6 April, 9:00'),
      ]) {
        await tapText(t, chip);
        expect(find.text('Dentist'), findsOneWidget, reason: chip);
        expect(find.text(line), findsOneWidget, reason: chip);
      }
    });

    testWidgets('set at a time', (t) async {
      await remind(t, text: 'dentist tomorrow at half nine');
      expect(find.text('9:30'), findsOneWidget);
      await tapText(t, 'Set reminder');
      expect(made().at, DateTime(2026, 4, 3, 9, 30));
      expect(made().text, 'Dentist');
      expect(find.text('/remember'), findsOneWidget);
    });

    testWidgets('without a time it is a to-do', (t) async {
      await remind(t, text: 'buy stamps');
      await tapText(t, 'Put it in to do');
      expect(made().toJson(), {'text': 'Buy stamps'});
    });

    testWidgets('again: every day, and never again', (t) async {
      await remind(t, text: 'vitamins tomorrow at 8');
      await tapText(t, 'Again');
      await tapText(t, 'Every day');
      expect(find.text('Every day, from tomorrow, 8:00'), findsOneWidget);
      await tapText(t, 'Again');
      await tapText(t, 'Never');
      await tapText(t, 'Again');
      await tapText(t, 'Monday to Friday');
      await tapText(t, 'Set reminder');
      expect(made().every, 'weekdays');
    });

    testWidgets('the time can be picked', (t) async {
      await remind(t, text: 'dentist');
      await tapText(t, 'Dentist');
      await tapText(t, '9');
      await tapText(t, 'OK');
      await tapText(t, 'OK');
      expect(find.textContaining('Thursday, 9 April'), findsOneWidget);
      await tapText(t, 'Set reminder');
      expect(made().at!.day, 9);
    });

    testWidgets('at a place that is known, by a tap or by its words', (t) async {
      await remind(t, text: 'buy basil');
      await tapText(t, 'At a place');
      expect(find.text('Pick a place below'), findsOneWidget);
      expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
      await tapText(t, 'Near the market');
      expect(find.text('When I’m near the market'), findsOneWidget);
      await tapText(t, 'When I leave');
      expect(find.text('When I leave the market'), findsOneWidget);
      await tapText(t, 'Set reminder');
      expect(made().place!.name, 'the market');
      expect(made().place!.leaving, isTrue);
      expect(places.asked, 1);

      await remind(t, text: 'water plants when I get home');
      expect(find.text('Water plants'), findsOneWidget);
      await tapText(t, 'Set reminder');
      expect(made().place!.name, 'home');
      expect(made().text, 'Water plants');
    });

    testWidgets('a place nobody knows is asked for once', (t) async {
      await remind(t, text: 'post the letter when I am near the station');
      expect(find.text('Where is the station?'), findsOneWidget);
      await tapText(t, 'Show where the station is');
      expect(t.widget<TextField>(find.byType(TextField).last).controller!.text, 'the station');
      places.moved!((lat: 54.96, lon: -1.6));
      await settle(t);
      await t.tap(find.text('© OpenStreetMap contributors'));
      expect(opener.did.single, contains('openstreetmap.org/copyright'));
      await tapText(t, 'Keep this place');
      expect(find.text('When I’m near the station'), findsOneWidget);
      final kept = listOf(core.now.settings['places'], object).last;
      expect((kept['name'], kept['lat']), ('the station', 54.96));
      await tapText(t, 'Set reminder');
      expect(made().place!.lat, 54.96);

      await remind(t, text: 'flowers when I am near the station');
      expect(find.text('When I’m near the station'), findsOneWidget);
    });

    testWidgets('without a position the map is moved by hand', (t) async {
      places.fails = const AppFailure('no_permission');
      await remind(t, text: 'x');
      await tapText(t, 'At a place');
      await tapText(t, 'Another place');
      expect(find.textContaining('may not know where you are'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'the pool');
      await settle(t);
      expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton).last).onTap, isNull);
      places.fails = null;
      await tapText(t, 'I am there now');
      await tapText(t, 'Keep this place');
      expect(find.text('When I’m near the pool'), findsOneWidget);
    });

    testWidgets('a place is changed and forgotten', (t) async {
      await remind(t, text: 'x');
      await tapText(t, 'At a place');
      await tapText(t, 'When I get home');
      await t.tap(find.bySemanticsLabel('Change home'));
      await settle(t);
      await tapText(t, 'Forget home');
      expect(listOf(core.now.settings['places'], object).single['name'], 'the market');
      expect(find.text('Pick a place below'), findsOneWidget);
    });

    testWidgets('a phone that may not know where it is says so', (t) async {
      places.right = PlaceRight.whenOpen;
      await remind(t, text: 'x when I get home');
      await tapText(t, 'Set reminder');
      expect(find.text('It rings only while yfme is open'), findsOneWidget);
      await tapText(t, 'Open the settings');
      expect(places.opened, 1);
      expect(find.text('/remember'), findsOneWidget);
    });

    testWidgets('it says what for before the system asks where this phone is', (t) async {
      places.fresh = true;
      await remind(t, text: 'x when I get home');
      await tapText(t, 'Set reminder');
      expect(places.asked, 0);
      await tapText(t, 'Not now');
      expect(places.asked, 0);
      expect(find.text('This phone will not ring there'), findsOneWidget);
      await tapText(t, 'Leave it like this');
      expect(made().place!.name, 'home');

      await remind(t, text: 'x');
      await tapText(t, 'At a place');
      await tapText(t, 'Another place');
      expect(find.text('Go on'), findsNothing, reason: 'the map alone asks nothing');
      await tapText(t, 'I am there now');
      expect(find.text('Show the map where you are'), findsOneWidget);
      await tapText(t, 'Go on');
      expect(places.moved, isNotNull);
    });

    testWidgets('on my PC', (t) async {
      await remind(t, text: 'scan the letter');
      await tapText(t, 'On my PC');
      expect(find.text('Waits until you sit down at Desk PC'), findsOneWidget);
      await tapText(t, 'Set reminder');
      expect(made().on, 'pc');
      core = ToldCore(empty: true);
      await remind(t);
      expect(find.text('On my PC'), findsNothing);
    });

    testWidgets('which devices ring', (t) async {
      await remind(t, text: 'x');
      await tapText(t, 'Rings on');
      await tapText(t, 'Desk PC');
      expect(core.last<Wants>().toJson(), {
        't': 'device.wants',
        'id': 'pc',
        'what': 'rings',
        'on': true,
      });
    });

    testWidgets('for a thing: made, changed and taken away', (t) async {
      await remind(t, thing: 'budget');
      expect(find.text('Budget.xlsx'), findsOneWidget);
      await tapText(t, 'Tomorrow');
      await tapText(t, 'Set reminder');
      expect(core.story.things['budget']!.remind!.at, DateTime(2026, 4, 3, 9));

      await remind(t, thing: 'dentist');
      expect(find.text('Tomorrow, Friday, 9:30'), findsOneWidget);
      await tapText(t, 'Remove reminder');
      expect(core.last<Remove>().ids, ['dentist']);

      await remind(t, thing: 'pasta');
      await tapText(t, 'Remove reminder');
      expect(core.story.things['pasta']!.remind, isNull);
      expect(core.story.things['pasta']!.yes('removed'), isFalse);
    });
  });

  test('places in a sentence', () {
    WrittenPlace? sure(String s) => readPlace(s, sure: true);
    expect(sure('dentist at half nine'), isNull);
    expect(sure('buy basil when I’m near the market')!.name, 'the market');
    expect(sure('buy basil when I’m near the market')!.text, 'buy basil');
    expect(sure('lock the door when I leave work')!.leaving, isTrue);
    expect(sure('keys as soon as I get to the cabin.')!.name, 'the cabin');
    expect(readPlace('milk near the station')!.name, 'the station');
  });

  testWidgets('the real map moves, and asks for nothing when offline is wanted', (t) async {
    Spot? to;
    await pumpScreen(
      t,
      Scaffold(
        body: PlaceMap(
          at: const (lat: 54.97, lon: -1.61),
          metres: 200,
          colour: Colors.purple,
          onMoved: (s) => to = s,
          tiles: _NoTiles(),
        ),
      ),
      core: core,
    );
    await t.drag(find.byType(PlaceMap), const Offset(100, 0));
    await settle(t);
    expect(to!.lon, lessThan(-1.61));
  });

  group('ringing', () {
    late ToldCore core;
    late FakeBell bell;
    setUp(() {
      core = ToldCore();
      bell = FakeBell(may: BellRight.none);
    });
    Future<void> open(WidgetTester t, Widget page) => pumpScreen(
      t,
      behind(page),
      core: core,
      overrides: [
        notifyProvider.overrideWithValue(Notify(core, bell, FakeMemory(), where: FakeWhere())),
      ],
    );

    testWidgets('Remember says when nothing can ring, and asks', (t) async {
      await open(t, const RememberPage());
      expect(find.text('Reminders cannot ring here'), findsOneWidget);
      bell.afterAsking = BellRight.late;
      await t.tap(find.text('Allow'));
      await settle(t);
      expect((bell.asked, bell.opened), (1, 0));
      expect(find.text('Reminders may ring some minutes late'), findsOneWidget);
      // Refused again: only the settings help.
      await t.tap(find.text('Allow'));
      await settle(t);
      expect((bell.asked, bell.opened), (2, 1));
      bell.afterAsking = BellRight.exact;
      await t.tap(find.text('Allow'));
      await settle(t);
      expect(find.text('Allow'), findsNothing);
    });

    testWidgets('the first reminder asks the system, the next one not', (t) async {
      for (var i = 0; i < 2; i++) {
        await open(t, const RemindPage(text: 'dentist tomorrow at half nine'));
        await tapText(t, 'Set reminder');
        if (i == 0) {
          expect(bell.asked, 0, reason: 'first it says what for');
          await tapText(t, 'Go on');
        }
        expect(bell.asked, 1);
        expect(find.text('/remember'), findsOneWidget);
      }
    });

    testWidgets('fits small with large letters', (t) async {
      await pumpScreen(
        t,
        const RememberPage(),
        core: core,
        size: const Size(320, 640),
        text: 1.6,
        overrides: [
          notifyProvider.overrideWithValue(Notify(core, bell, FakeMemory(), where: FakeWhere())),
        ],
      );
      expect(t.takeException(), isNull);
    });
  });
}
