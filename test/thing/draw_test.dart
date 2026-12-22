import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/passing.dart';
import 'package:yfme/thing/draw.dart';
import 'package:yfme/thing/draw/board.dart';
import 'package:yfme/thing/draw/to_text.dart';
import 'package:yfme/thing/photo_view.dart' show Mark;
import 'package:yfme/ui/pen_canvas.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart' show ToldCore;

void main() {
  late ToldCore core;
  late FakePassing passing;
  setUp(() {
    core = ToldCore()..still();
    passing = FakePassing();
  });
  List<Override> stand() => [
    passingProvider.overrideWithValue(passing),
    sheetPictureProvider.overrideWithValue((s) async => [s.items.length]),
    overPictureProvider.overrideWithValue((s) async => [9, s.items.length]),
  ];
  Widget page([String? id]) => Pushed(DrawPage(thing: id));
  Future<void> show(WidgetTester t, [String? id]) =>
      pumpScreen(t, page(id), core: core, overrides: stand());
  Future<void> line(WidgetTester t, {double y = 0}) async {
    final r = t.getRect(find.byType(PenCanvas));
    final g = await t.startGesture(r.center + Offset(-100, y));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(Offset(25, i.isEven ? 9 : -9));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t);
  }

  PenSheet sheet(WidgetTester t) => t.widget<PenCanvas>(find.byType(PenCanvas)).sheet;
  Future<void> press(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  Future<Thing> newest() async =>
      (await core.things(const Query(kinds: {'drawing'}), limit: 1)).things.single;

  testWidgets('Draw', (t) async {
    await shoot(
      t,
      'Draw',
      const DrawPage(thing: 'cabinmap'),
      size: const Size(727, 796),
      dark: false,
      overrides: stand(),
    );
    await shoot(t, 'Draw-new', page(), overrides: stand());
  });

  testWidgets('a new one is kept with its lines, and drawn on later', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'Way to the lake');
    await line(t);
    await press(t, find.text('Keep'));
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('The drawing is in your chat'), findsOneWidget);
    final made = await newest();
    expect(made.title, 'Way to the lake');
    expect(made.main!.name, 'Way to the lake.png');
    expect(made.mains.length, 1);
    expect(made.files.map((f) => f.name), contains('lines.json'));

    await show(t, made.id);
    expect(sheet(t).lines.length, 1);
    await line(t, y: 80);
    await press(t, find.text('Keep'));
    expect(core.last<KeepEdit>().version, isTrue);
    expect(core.last<Attach>().files.single.name, 'lines.json');
    // The words are read again from the new picture.
    expect(core.last<SetFields>().fields.keys, contains('job/words'));
    await show(t, made.id);
    expect(sheet(t).lines.length, 2);
  });

  testWidgets('undo and redo, and leaving asks once', (t) async {
    await show(t);
    await line(t);
    await line(t, y: 60);
    await press(t, button('Undo'));
    expect(sheet(t).items.length, 1);
    await press(t, button('Redo'));
    expect(sheet(t).items.length, 2);
    await press(t, button('Back'));
    await press(t, find.text('Stay here'));
    expect(sheet(t).items.length, 2);
    await press(t, button('Back'));
    await press(t, find.text('Leave it'));
    expect(find.text('the page before'), findsOneWidget);
    expect(core.told.whereType<KeepEdit>(), isEmpty);
  });

  testWidgets('one that is only a picture gets the new lines on it', (t) async {
    await show(t, 'cabinmap');
    expect(find.text('Cabin map'), findsOneWidget);
    await line(t);
    await press(t, find.text('Keep'));
    expect(passing.files['map'], [9, 1]);
    expect(core.last<KeepEdit>().version, isTrue);
    expect(core.told.whereType<Attach>(), isEmpty);
  });

  testWidgets('its name is changed by itself', (t) async {
    await show(t, 'cabinmap');
    await t.enterText(find.byType(TextField), 'Map');
    await press(t, button('Back'));
    expect((await core.thing('cabinmap'))!.title, 'Map');
  });

  testWidgets('more leads to everything else', (t) async {
    await show(t, 'cabinmap');
    await press(t, button('More'));
    expect(find.text('/hold/cabinmap'), findsOneWidget);
  });

  group('writing becomes text', () {
    testWidgets('in its place, once the words are read', (t) async {
      await show(t);
      await line(t);
      await line(t, y: 160);
      await press(t, button('Turn into text'));
      expect(find.text('Reading what you wrote'), findsOneWidget);
      final made = await newest();
      final one = sheet(t).lines.first.box(const Size(1, 1));
      core.story.boxes[made.id] = [
        {
          'text': 'keys umder the pot',
          'box': [one.left, one.top, one.width, one.height],
        },
      ];
      await core.run(
        SetFields(made.id, const {
          'job/words': {'done': 1},
        }),
      );
      await settle(t);
      await t.enterText(find.byType(TextField).last, 'keys under the pot');
      await press(t, find.text('Put it in place of the writing'));
      final now = sheet(t).items;
      expect(now.whereType<PenText>().single.text, 'keys under the pot');
      expect(now.whereType<PenLine>().length, 1);
      // It is a change like any other.
      await press(t, button('Undo'));
      expect(sheet(t).lines.length, 2);
    });

    testWidgets('or is written by hand when nothing was read', (t) async {
      await show(t);
      await line(t);
      await press(t, button('Turn into text'));
      await t.pump(WordsSheet.patience);
      await settle(t);
      expect(find.text('No words found'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'lake');
      await t.pump();
      await press(t, find.text('Put it in the drawing'));
      expect(sheet(t).items.whereType<PenText>().single.text, 'lake');
      expect(sheet(t).lines.length, 1);
    });

    test('goes line by line, or all to the first', () {
      PenLine at(double y) =>
          PenLine(color: '#112233', width: .01, points: [PenPoint(.2, y), PenPoint(.4, y + .02)]);
      final found = [
        const Mark('one', Rect.fromLTWH(.15, .1, .3, .05)),
        const Mark('two', Rect.fromLTWH(.15, .5, .3, .05)),
      ];
      final a = PenSheet(shape: 1, items: [at(.11), at(.51), at(.9)]);
      textInPlace(a, found, 'eins\n\nzwei');
      expect(a.lines.length, 1);
      final [x as PenText, y as PenText] = a.items.sublist(1);
      expect((x.text, x.at, x.color), ('eins', const Offset(.15, .1), '#112233'));
      expect((y.text, y.at), ('zwei', const Offset(.15, .5)));
      final b = PenSheet(shape: 1, items: [at(.11)]);
      textInPlace(b, found, 'only one');
      expect(b.items.whereType<PenText>().single.at, const Offset(.15, .1));
    });
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(t, page, overrides: stand());
    await everywhere(t, () => page('cabinmap'), overrides: stand());
  });
}
