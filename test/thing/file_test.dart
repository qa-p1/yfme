import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/sound.dart';
import 'package:yfme/thing/file_inside.dart';
import 'package:yfme/thing/thing_page.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

/// The story, on a day when a file was changed on its computer.
class _Changed extends FakeCore {
  _Changed() : super.of(Story.full());

  @override
  Future<Map<String, Object?>> ask(Ask a) async => {
    ...await super.ask(a),
    if (a.name == 'where') 'problem': 'changed',
  };
}

void main() {
  late FakeCore core;
  late FakeOpener opener;
  late FakeSound sound;
  setUp(() {
    core = FakeCore.full()..still();
    opener = FakeOpener();
    sound = FakeSound();
  });

  Future<void> show(WidgetTester t, String thing, {Size size = const Size(390, 1200)}) =>
      pumpScreen(
        t,
        ThingPage(thing: thing),
        core: core,
        size: size,
        overrides: [
          fileOpenerProvider.overrideWithValue(opener),
          soundProvider.overrideWithValue(sound),
        ],
      );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Iterable<String> coming() => core.now.transfers.map((x) => x.title);

  testWidgets('a folder: where it is and what is inside', (t) async {
    await show(t, 'studio');
    for (final text in [
      'Studio project',
      '212 GB',
      '1,204 files, dropped on Desk PC yesterday',
      'All of it, original', //
      '3 files, 1.2 GB', 'Only shows it', '1,120 files, 126 GB', 'On this phone',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await tap(t, find.text('Send'));
    // The iPad sleeps, and the toast says so.
    expect(find.text(const AppFailure('no_link', why: 'asleep').text), findsOneWidget);
    await tap(t, find.bySemanticsLabel('Get Final cut v7.mov'));
    expect(coming(), contains('Final cut v7.mov'));
    await tap(t, find.text('Mix.wav'));
    expect(opener.did.single, allOf(startsWith('open '), endsWith('Mix.wav')));
  });

  testWidgets('1,204 files: in a folder of it only what is seen is built', (t) async {
    await show(t, 'studio');
    await tap(t, find.text('Raw'));
    expect(find.text('Raw'), findsOneWidget);
    expect(find.text('Clip 0001.mov'), findsOneWidget);
    expect(find.byType(InsideRow).evaluate().length, lessThan(40));
    for (var i = 0; i < 40; i++) {
      await t.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await t.pump(const Duration(milliseconds: 60));
    }
    await settle(t);
    expect(find.text('Clip 1120.mov'), findsOneWidget);
    expect(find.byType(InsideRow).evaluate().length, lessThan(60));
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Inside'), findsOneWidget);
    await tap(t, find.text('Raw'));
    await tap(t, button('Up'));
    expect(find.text('Inside'), findsOneWidget);
  });

  testWidgets('getting everything, and stopping it', (t) async {
    await show(t, 'poster');
    await tap(t, find.text('Get it'));
    expect(coming(), contains('Poster.psd'));
    await tap(t, find.text('Pause'));
    await tap(t, find.text('Go on'));
    final move = core.now.transfers.firstWhere((x) => x.thing == 'poster');
    expect(move.state, TransferState.moving);
  });

  testWidgets('one that is here is opened, shown, and taken off again', (t) async {
    await show(t, 'ticket');
    expect(find.text('PDF, 1 page, dropped here 26 March'), findsOneWidget);
    await tap(t, find.text('Open'));
    await tap(t, find.text('Show file'));
    expect(opener.did.map((x) => x.split(' ').first), ['open', 'show']);
    await tap(t, find.text('Take it off this phone'));
    expect((await core.thing('ticket'))!.isHere, isFalse);
    for (final (what, to) in [('Edit', '/edit/ticket'), ('Share', '/friend/ticket')]) {
      await show(t, 'ticket');
      await tap(t, find.text(what));
      expect(find.text(to), findsOneWidget);
    }
  });

  testWidgets('a song plays on its page', (t) async {
    await show(t, 'demo');
    expect(find.text('3:34'), findsOneWidget);
    await tap(t, button('Play'));
    expect(sound.now.value.thing, 'demo');
    expect(sound.now.value.playing, isTrue);
    await tap(t, button('Pause'));
    expect(sound.now.value.playing, isFalse);
  });

  testWidgets('a changed original says so and offers another device', (t) async {
    core = _Changed()..still();
    await show(t, 'studio');
    expect(find.textContaining('was moved or changed on its computer'), findsOneWidget);
    await tap(t, find.text('Get it from Desk PC'));
    expect(coming(), contains('Studio project'));
  });

  testWidgets('fits everywhere', (t) async {
    for (final id in ['studio', 'ticket', 'poster', 'demo']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        overrides: [
          fileOpenerProvider.overrideWithValue(opener),
          soundProvider.overrideWithValue(sound),
        ],
        sizes: const [Size(320, 640), Size(390, 844), Size(1100, 700)],
      );
    }
    expect(find.byIcon(Ph.dotsThree), findsOneWidget);
  });
}
