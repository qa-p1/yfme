import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/film.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/save_again.dart';
import 'package:yfme/system/sound.dart';
import 'package:yfme/thing/reel/stage.dart';
import 'package:yfme/system/shopping.dart';
import 'package:yfme/thing/thing_page.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart' show ToldCore;

void main() {
  late ToldCore core;
  late FakeOpener opener;
  late List<FakeFilm> films;
  late List<String> again;
  FakeFilm film() => films.last;
  setUp(() {
    core = ToldCore()..still();
    opener = FakeOpener();
    films = [];
    again = [];
  });

  List<Override> stand() => [
    fileOpenerProvider.overrideWithValue(opener),
    soundProvider.overrideWithValue(FakeSound()),
    saveAgainProvider.overrideWithValue((thing, url) async => again.add(url)),
    filmProvider.overrideWithValue(() {
      films.add(FakeFilm());
      return films.last;
    }),
  ];
  Future<void> show(WidgetTester t, String id, {int? ms, Size size = const Size(390, 1200)}) =>
      pumpScreen(
        t,
        Pushed(ThingPage(thing: id, ms: ms)),
        core: core,
        size: size,
        overrides: stand(),
      );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    // The video waits to see whether a second tap comes.
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
  }

  testWidgets('Reel', (t) async {
    const page = Pushed(ThingPage(thing: 'pasta'));
    await shoot(t, 'Reel', page, size: const Size(390, 1162), light: false, overrides: stand());
    await shoot(
      t,
      'Reel-wide',
      page,
      size: const Size(1100, 760),
      light: false,
      overrides: stand(),
    );
    await shoot(
      t,
      'Reel-failed',
      const Pushed(ThingPage(thing: 'failed')),
      light: false,
      overrides: stand(),
    );
  });

  testWidgets('plays on where it was stopped, and remembers the place', (t) async {
    await show(t, 'pasta');
    expect(find.text('0:18 of 0:42'), findsOneWidget);
    await tap(t, find.byType(FilmStage));
    expect(film().did, ['open 18000']);
    expect(core.told.whereType<Playing>().last.on, isTrue);
    film().run(const Duration(seconds: 25));
    await t.pump();
    expect(find.text('0:25 of 0:42'), findsOneWidget);
    await tap(t, find.byType(FilmStage));
    expect(film().did.last, 'pause');
    expect((await core.thing('pasta'))!.f['played'], 25000);
    await tap(t, find.byType(FilmStage));
    film().run(const Duration(seconds: 30));
    // The page goes.
    await pumpScreen(t, const Text('elsewhere'), core: core);
    expect((await core.thing('pasta'))!.f['played'], 30000);
    expect(films.first.closed, isTrue);
    expect(core.told.whereType<Playing>().last.on, isFalse);
  });

  testWidgets('begins at a second that was asked for', (t) async {
    await show(t, 'pasta', ms: 6000);
    expect(film().did, ['open 6000']);
  });

  testWidgets('its words follow the time, and a tap jumps', (t) async {
    await show(t, 'pasta', ms: 1000);
    await tap(t, find.text('Words'));
    Finder line(String s) => find.ancestor(
      of: find.text(s),
      matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected != null),
    );
    bool on(String s) => t.widget<Semantics>(line(s).first).properties.selected!;
    film().run(const Duration(seconds: 7));
    await t.pump();
    expect(on('six hundred grams of tomato'), isTrue);
    film().run(const Duration(seconds: 12));
    await t.pump();
    expect(on('six hundred grams of tomato'), isFalse);
    expect(on('Now the basil, tear it, don’t cut it.'), isTrue);
    await tap(t, find.text('Fifteen minutes. That’s it.'));
    expect(film().did, contains('seek 29000'));
  });

  testWidgets('the ingredients are ticked, and the rest goes on the shopping list', (t) async {
    await show(t, 'pasta');
    await tap(t, find.text('Handful of basil'));
    expect((await core.thing('pasta'))!.yes(tickLines('Handful of basil').first.$1), isTrue);
    await tap(t, find.text('Handful of basil'));
    await tap(t, find.text('Add to shopping'));
    expect(find.text('Added 2 to Shopping'), findsOneWidget);
    expect(
      (await core.thing('shopping'))!.words,
      'Tomatoes\nBasil\nPasta\nHandful of basil\n2 cloves of garlic',
    );
    await tap(t, find.text('Open'));
    expect(find.text('/thing/shopping'), findsOneWidget);
  });

  testWidgets('its caption, in another language after a download', (t) async {
    await show(t, 'pasta');
    await tap(t, find.text('Caption'));
    expect(find.textContaining('One pot, no draining'), findsOneWidget);
    await tap(t, find.text('Translate'));
    await tap(t, find.text('Deutsch'));
    expect(find.textContaining('104 MB'), findsOneWidget);
    await tap(t, find.text('Get the language'));
    core.become(
      (s) => s.copyWith(
        jobs: {
          ...s.jobs,
          'translate:en-de': const JobState(on: true, size: 104 << 20, here: 104 << 20),
        },
      ),
    );
    await settle(t);
    expect(find.textContaining('Heb dir das'), findsOneWidget);
    await tap(t, find.text('Show the original'));
    expect(find.textContaining('Save this for a lazy Sunday'), findsOneWidget);
  });

  testWidgets('its buttons', (t) async {
    await show(t, 'pasta');
    await tap(t, button('Pin'));
    expect((await core.thing('pasta'))!.pinned, isTrue);
    await tap(t, find.text('Original'));
    expect(opener.did.single, 'link https://www.instagram.com/reel/C5nonna15min/');
    await tap(t, find.byType(FilmStage));
    film().run(const Duration(seconds: 21));
    await t.pump();
    await tap(t, find.text('Open on PC'));
    final d = core.last<DoOn>();
    expect(d.device, 'pc');
    expect(d.what, {'t': 'open', 'thing': 'pasta', 'ms': 21000});
    expect(film().did.last, 'pause');
    expect(find.text('It goes on at Desk PC'), findsOneWidget);
    await tap(t, find.text('For Sunday. Buy basil.'));
    await t.enterText(find.byType(TextField), 'For Monday');
    await tap(t, find.text('Keep the note'));
    expect((await core.thing('pasta'))!.note, 'For Monday');
    await t.pump(const Duration(seconds: 1));
    for (final (what, to) in [
      (find.text('Edit'), '/edit/pasta'),
      (find.text('Share'), '/friend/pasta'),
      (button('More'), '/hold/pasta'),
    ]) {
      await show(t, 'pasta');
      await tap(t, what);
      expect(find.text(to), findsOneWidget);
    }
  });

  testWidgets('sound, whole screen, the line below and the keys', (t) async {
    await show(t, 'pasta');
    await tap(t, find.byType(FilmStage));
    await tap(t, button('Sound off'));
    expect(film().did.last, 'sound false');
    await tap(t, button('Whole screen'));
    expect(find.text('Original'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.text('Original'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(film().did.last, 'seek 23000');
    final box = t.getRect(find.byType(FilmStage));
    await t.tapAt(Offset(box.center.dx, box.bottom - 4));
    await settle(t);
    expect(film().did.last, 'seek 21000');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(film().did.last, 'pause');
  });

  testWidgets('one that could not be saved says why, and is tried again', (t) async {
    await show(t, 'failed');
    expect(find.text('The site wants you to sign in first.'), findsOneWidget);
    expect(find.text('Mum sent this'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(again, ['https://www.instagram.com/reel/C4private/']);
    await tap(t, find.text('Sign in'));
    expect(find.text('/sites'), findsOneWidget);
    final id = await core.drop(const Drop(text: 'https://www.instagram.com/reel/new/'));
    await show(t, id);
    expect(find.text('Saving it now'), findsOneWidget);
  });

  testWidgets('several in one post', (t) async {
    final x = (await core.thing('cabin'))!;
    await core.run(
      SetFields('pasta', {
        'files': [...listOf((await core.thing('pasta'))!.f['files'], object), x.main!.toJson()],
      }),
    );
    await show(t, 'pasta');
    expect(find.text('1 of 2'), findsOneWidget);
    await tap(t, button('The next one'));
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.byType(FilmStage), findsNothing);
    await tap(t, button('The one before'));
    expect(find.byType(FilmStage), findsOneWidget);
  });

  test('the shopping list: made once, nothing twice, ticked things open again', () async {
    final core = FakeCore.full()..still();
    final basil = tickLines('Tomatoes').first.$1;
    expect((await core.thing('shopping'))!.yes(basil), isTrue);
    var done = await addToShopping(core, ['tomatoes', 'Basil', ' Salt ', 'salt']);
    expect(done, (list: 'shopping', came: 2));
    var list = (await core.thing('shopping'))!;
    expect(list.words, 'Tomatoes\nBasil\nPasta\nSalt');
    expect(list.yes(basil), isFalse);
    await core.run(const Remove(['shopping']));
    done = await addToShopping(core, ['Oil']);
    list = (await core.thing(done.list))!;
    expect((list.kind, list.title, list.words), ('list', 'Shopping', 'Oil'));
    await core.run(SetField(list.id, 'title', 'Einkauf'));
    expect((await addToShopping(core, ['Salt'])).list, list.id);
  });

  testWidgets('fits everywhere', (t) async {
    for (final id in ['pasta', 'failed', 'tour']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        overrides: stand(),
        sizes: const [Size(320, 640), Size(390, 844), Size(844, 390), Size(1100, 760)],
      );
    }
    expect(find.byIcon(Ph.dotsThree), findsWidgets);
  });
}
