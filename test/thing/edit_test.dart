import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/film.dart';
import 'package:yfme/system/film_edits.dart';
import 'package:yfme/system/passing.dart';
import 'package:yfme/system/pdf_book.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/thing/draw/board.dart';
import 'package:yfme/thing/edit.dart';
import 'package:yfme/thing/edit/crop_box.dart';
import 'package:yfme/thing/edit/film_edit.dart' show overPictureProvider;
import 'package:yfme/thing/edit/signature.dart';
import 'package:yfme/thing/edit/trim_bar.dart';
import 'package:yfme/ui/night.dart';
import 'package:yfme/ui/pen_canvas.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart' show ToldCore;

/// Remembers what the page asked, too.
class _Asked extends ToldCore {
  final asked = <Ask>[];
  AppFailure? cannot;
  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    asked.add(a);
    if (a.name == 'edit_picture' && cannot != null) throw cannot!;
    return super.ask(a);
  }

  Iterable<Map<String, Object?>> of(String name) =>
      asked.where((a) => a.name == name).map((a) => a.args);
  List<Object?> get steps => of('edit_picture').last['steps']! as List;
}

void main() {
  late _Asked core;
  late FakeEdits edits;
  late FakeFilm film;
  late FakePassing passing;
  late FakePicker picker;
  late List<FakeBook> books;
  AppFailure? locked;
  setUp(() {
    core = _Asked()..still();
    edits = FakeEdits();
    film = FakeFilm();
    passing = FakePassing();
    picker = FakePicker();
    books = [];
    locked = null;
  });

  List<Override> stand() => [
    filmProvider.overrideWithValue(() => film = FakeFilm()),
    filmEditsProvider.overrideWithValue(edits),
    passingProvider.overrideWithValue(passing),
    pickerProvider.overrideWithValue(picker),
    overPictureProvider.overrideWithValue((s) async => [s.items.length]),
    sheetPictureProvider.overrideWithValue((s) async => [1]),
    pdfBookProvider.overrideWithValue((at) async {
      if (locked != null) throw locked!;
      books.add(FakeBook());
      return books.last;
    }),
  ];
  Widget page(String id, [String? tool]) => Night(
    child: Pushed(EditPage(thing: id, tool: tool)),
  );
  Future<void> show(WidgetTester t, String id, {String? tool, Size size = const Size(390, 1100)}) =>
      pumpScreen(t, page(id, tool), core: core, size: size, overrides: stand());
  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label);
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<void> trim(WidgetTester t) async {
    final bar = t.getRect(find.byType(TrimBar));
    await t.dragFrom(bar.centerLeft + const Offset(4, 0), Offset(bar.width * 4 / 31, 0));
    await t.pump();
    await t.dragFrom(bar.centerRight - const Offset(4, 0), Offset(-bar.width * 6 / 31, 0));
    await settle(t);
  }

  /// A line across what is drawn on.
  Future<void> line(WidgetTester t) async {
    final r = t.getRect(find.byType(PenCanvas));
    final g = await t.startGesture(r.center - Offset(r.width / 4, 0));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(Offset(r.width / 16, i.isEven ? 6 : -6));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t);
  }

  Future<void> save(WidgetTester t) => tap(t, 'Save');

  testWidgets('Edit', (t) async {
    await shoot(
      t,
      'Edit',
      page('lifting'),
      core: core,
      light: false,
      overrides: stand(),
      before: () => trim(t),
    );
    for (final (name, thing, tool, size) in const [
      ('Edit-crop', 'lifting', 'crop', Size(390, 844)),
      ('Edit-picture', 'headphones', 'crop', Size(390, 1000)),
      ('Edit-pdf', 'contract', 'pages', Size(390, 844)),
      ('Edit-wide', 'contract', 'sign', Size(1100, 760)),
    ]) {
      await shoot(
        t,
        name,
        page(thing, tool),
        core: core,
        size: size,
        light: false,
        overrides: stand(),
      );
    }
  });

  group('a video', () {
    testWidgets('is trimmed, kept as a new one, and the old one stays', (t) async {
      await show(t, 'lifting');
      expect(find.text('0:31 kept'), findsOneWidget);
      await tap(t, 'Save');
      expect(edits.wishes, isEmpty, reason: 'nothing to save yet');
      await trim(t);
      expect(find.text('0:04'), findsOneWidget);
      expect(find.text('0:21 kept'), findsOneWidget);
      expect(find.text('0:25'), findsOneWidget);
      expect(film.did.last, startsWith('seek 2'));
      await save(t);
      final w = edits.wishes.single;
      expect((w.from.inSeconds, w.to.inSeconds), (4, 25));
      expect((w.lines, w.part, w.over, w.as), (1080, null, null, FilmAs.video));
      expect(find.text('It was 84 MB and is 9 MB now.'), findsOneWidget);
      await tap(t, 'Keep it as a new one');
      expect(core.last<KeepEdit>().version, isFalse);
      expect(core.last<KeepEdit>().name, endsWith('.mp4'));
      expect(find.text('the page before'), findsOneWidget);
      await tap(t, 'Open');
      expect(find.textContaining('/thing/'), findsOneWidget);
    });

    testWidgets('plays only what stays', (t) async {
      await show(t, 'lifting');
      await trim(t);
      await t.tapAt(t.getCenter(find.bySemanticsLabel('Play what stays')));
      await settle(t);
      expect(film.now.value.playing, isTrue);
      expect(film.now.value.at.inSeconds, 4);
      film.run(const Duration(seconds: 26));
      expect(film.now.value.at.inSeconds, 4);
    });

    testWidgets('gets smaller, and says how large it will be about', (t) async {
      await show(t, 'lifting', tool: 'shrink');
      expect(find.textContaining('From 84 MB to about '), findsOneWidget);
      expect(find.text('70%'), findsOneWidget);
      await save(t);
      expect(edits.wishes.single.lines, 828);
      await tap(t, 'Put it in place of the old one');
      expect(core.last<KeepEdit>().version, isTrue);
    });

    testWidgets('is cropped at its corners, and drawn on where it is cropped', (t) async {
      await show(t, 'lifting', tool: 'crop');
      final box = t.getRect(find.byType(CropBox));
      await t.dragFrom(box.topLeft + const Offset(3, 3), Offset(box.width / 4, box.height / 4));
      await settle(t);
      await tap(t, 'Draw');
      await line(t);
      await save(t);
      final w = edits.wishes.single;
      expect(w.part!.left, closeTo(.25, .01));
      expect(w.part!.top, closeTo(.25, .01));
      expect(w.part!.bottomRight, const Offset(1, 1));
      expect(w.over, contains('over.png'));
      expect(passing.files.values.first, [1]);
    });

    testWidgets('becomes a GIF or its sound, which never take its place', (t) async {
      await show(t, 'lifting', tool: 'type');
      await tap(t, 'As a GIF');
      await tap(t, 'Only the sound');
      await save(t);
      expect(edits.wishes.single.as, FilmAs.sound);
      expect(find.text('Put it in place of the old one'), findsNothing);
      await tap(t, 'Keep it as a new one');
      expect(core.last<KeepEdit>().name, endsWith('.m4a'));
    });

    testWidgets('says how far it is, and stops', (t) async {
      edits.holds = Completer();
      await show(t, 'lifting', tool: 'shrink');
      await save(t);
      edits.steps.add(.43);
      await t.pump();
      expect(find.text('Working on it, 43%'), findsOneWidget);
      await tap(t, 'Stop');
      expect(edits.stopped, isTrue);
      expect(find.text('Quality'), findsOneWidget);
      expect(core.told.whereType<KeepEdit>(), isEmpty);
    });

    testWidgets('that cannot be read says so', (t) async {
      edits.fails = const AppFailure('damaged');
      await show(t, 'lifting');
      expect(find.text(const AppFailure('damaged').text), findsOneWidget);
    });
  });

  testWidgets('leaving with changes asks once', (t) async {
    await show(t, 'lifting');
    await t.tap(button('Back'));
    await settle(t);
    expect(find.text('the page before'), findsOneWidget);
    await show(t, 'lifting');
    await trim(t);
    await t.tap(button('Back'));
    await settle(t);
    await tap(t, 'Stay here');
    expect(find.text('0:21 kept'), findsOneWidget);
    await t.tap(button('Back'));
    await settle(t);
    await tap(t, 'Leave it');
    expect(find.text('the page before'), findsOneWidget);
  });

  group('a picture', () {
    testWidgets('is changed step by step, and a step is taken back', (t) async {
      await show(t, 'headphones');
      await tap(t, 'Turn');
      expect(core.steps, [
        {'do': 'turn', 'quarters': 1},
        {'do': 'size', 'most': 1600},
      ]);
      final box = t.getRect(find.byType(CropBox));
      await t.dragFrom(box.bottomRight - const Offset(3, 3), Offset(-box.width / 2, 0));
      await tap(t, 'Draw');
      expect((core.steps[1]! as Map)['do'], 'crop');
      expect((core.steps[1]! as Map)['w'], closeTo(.5, .01));
      await line(t);
      await tap(t, 'Crop');
      final drawn = core.steps[2]! as Map;
      expect((drawn['lines'] as List).length, 1);
      await t.tap(button('Undo'));
      await settle(t);
      expect(core.steps.map((s) => (s! as Map)['do']), ['turn', 'crop', 'size']);
      await save(t);
      expect(core.steps.map((s) => (s! as Map)['do']), ['turn', 'crop']);
      await tap(t, 'Put it in place of the old one');
      expect(core.last<KeepEdit>().version, isTrue);
    });

    testWidgets('is blurred only where the frame was put', (t) async {
      await show(t, 'headphones', tool: 'blur');
      await tap(t, 'Change type');
      expect(core.of('edit_picture').expand((a) => a['steps']! as List), isEmpty);
      await tap(t, 'Blur');
      await tap(t, 'Blur this');
      expect((core.steps.first! as Map)['do'], 'blur');
    });

    testWidgets('says its real size after shrinking and in another sort', (t) async {
      await show(t, 'headphones', tool: 'shrink');
      final asked = core.of('edit_picture').last;
      expect(asked['quality'], 74);
      final made = await core.ask(Ask('edit_picture', asked));
      expect(find.textContaining('${made['w']} × ${made['h']}'), findsOneWidget);
      await tap(t, 'Change type');
      await tap(t, 'WebP');
      expect(core.of('edit_picture').last['type'], 'webp');
      await save(t);
      await tap(t, 'Keep it as a new one');
      expect(core.last<KeepEdit>().name, endsWith('.webp'));
    });

    testWidgets('stays as it was when a step fails', (t) async {
      await show(t, 'headphones');
      core.cannot = const AppFailure('damaged');
      await tap(t, 'Mirror');
      expect(find.text(const AppFailure('damaged').text), findsOneWidget);
      core.cannot = null;
      await tap(t, 'Turn');
      expect(core.steps.length, 2);
    });
  });

  group('a PDF', () {
    testWidgets('is signed with a signature that is drawn once and kept hidden', (t) async {
      await show(t, 'contract');
      // The story is locked, and so is what is hidden.
      await tap(t, 'Use your signature');
      await t.enterText(find.byType(TextField), '1111');
      await tap(t, 'Unlock');
      expect(find.text('That PIN is wrong.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '2580');
      await tap(t, 'Unlock');
      expect(find.byType(DrawSignature), findsOneWidget);
      await line(t);
      await tap(t, 'Keep');
      expect(find.byType(PlaceBox), findsOneWidget);
      expect(core.now.lock.open, isFalse, reason: 'it was opened only for this');
      await core.run(const Unlock(pin: '2580'));
      final kept = (await core.things(const Query(kinds: {'drawing'}, hidden: true))).things
          .where((t) => t.yes('signature'));
      expect(kept.single.yes('hidden'), isTrue);
      final before = t.widget<PlaceBox>(find.byType(PlaceBox)).value;
      await t.drag(find.byType(PlaceBox), const Offset(-30, -20));
      await t.pump();
      expect(t.widget<PlaceBox>(find.byType(PlaceBox)).value.at.dx, lessThan(before.at.dx));
      await save(t);
      final asked = core.of('pdf').single;
      expect(asked['do'], 'stamp');
      final stamp = (asked['stamps']! as List).single as Map;
      expect((stamp['page'], stamp['w']), (1, 1));
      expect((stamp['lines'] as List).length, 1);
      await tap(t, 'Keep it as a new one');
      expect(core.last<KeepEdit>().name, 'Rent contract.pdf');
      // The next time it is there.
      await show(t, 'contract');
      await tap(t, 'Use your signature');
      expect(find.byType(DrawSignature), findsNothing);
      expect(find.byType(PlaceBox), findsOneWidget);
    });

    testWidgets('loses a page, gets another order and other pages', (t) async {
      await show(t, 'contract', tool: 'pages');
      await tap(t, 'Take page 1 out');
      await t.tap(button('One place back'));
      await settle(t);
      expect(find.text('Page 2 of 13'), findsOneWidget);
      await tap(t, 'Add pages');
      picker.picks = const [
        DropFile(path: '/x/more.pdf', name: 'more.pdf'),
        DropFile(path: '/x/a.txt', name: 'a.txt'),
      ];
      await tap(t, 'Choose files');
      expect(find.text('more.pdf'), findsOneWidget);
      expect(find.text('Only PDFs and pictures can be added'), findsOneWidget);
      await save(t);
      final [order, join] = core.of('pdf').toList();
      expect((order['pages']! as List).take(3), [3, 2, 4]);
      expect(join['do'], 'join');
      expect((join['paths']! as List).last, '/x/more.pdf');
      expect((join['paths']! as List).length, 2);
      expect(join['things'], isNull);
    });

    testWidgets('becomes pictures, all in one thing', (t) async {
      await show(t, 'contract', tool: 'pictures');
      await tap(t, 'Make pictures');
      final page = await core.things(const Query(kinds: {'photo'}), limit: 5);
      final made = page.things.where((t) => t.title == 'Rent contract').single;
      expect(made.mains.length, 14);
      expect(core.of('pdf'), isEmpty);
    });

    testWidgets('with a password says why it cannot be changed', (t) async {
      locked = const AppFailure('locked');
      await show(t, 'contract');
      expect(find.textContaining('It has a password'), findsOneWidget);
    });
  });

  testWidgets('what is elsewhere is fetched first, and a text is not for here', (t) async {
    final far = (await core.thing('file301'))!;
    expect(far.isHere, isFalse);
    await show(t, far.id);
    await tap(t, 'Get it');
    expect(core.told.whereType<Get>().single.toJson().toString(), contains(far.id));
    final zip = (await core.things(const Query(ext: 'zip'), limit: 5)).things.first;
    await show(t, zip.id);
    expect(find.text('This cannot be changed here'), findsOneWidget);
    expect(find.byType(YfPrimaryButton), findsNothing);
  });

  testWidgets('fits everywhere', (t) async {
    for (final (id, tool) in const [
      ('lifting', 'trim'),
      ('lifting', 'type'),
      ('lifting', 'draw'),
      ('headphones', 'crop'),
      ('headphones', 'blur'),
      ('headphones', 'type'),
      ('contract', 'pages'),
      ('contract', 'sign'),
      ('contract', 'join'),
    ]) {
      await everywhere(
        t,
        () => page(id, tool),
        overrides: stand(),
        sizes: const [Size(320, 640), Size(1100, 700)],
      );
    }
  });
}
