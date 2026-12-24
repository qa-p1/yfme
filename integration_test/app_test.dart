// The whole app on the real core, as a person uses it: the first start, writing, finding, opening, reminding, hiding, a
// restart, and a second device beside it.
//
//   flutter test integration_test/app_test.dart -d linux --dart-define=YFME_CLI=<path of the program yfme>
//
// The second device is the program `yfme`, so that it is a process of its own as in real life: `cargo build -p yfme`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/core/core_api.dart';

import 'real_app.dart';

const _cli = String.fromEnvironment('YFME_CLI');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Directory top;

  setUp(() => top = Directory.systemTemp.createTempSync('yfme app'));
  tearDown(() async {
    try {
      top.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows lets go of a file a moment later than it is closed. What is left then goes with the machine.
      await Future<void>.delayed(const Duration(seconds: 5));
      try {
        if (top.existsSync()) top.deleteSync(recursive: true);
      } on FileSystemException catch (e) {
        debugPrint('Still in use: ${e.osError?.errorCode}');
      }
    }
  });

  RealApp make(WidgetTester t) {
    t.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(endCore);
    return RealApp(t, Directory(p.join(top.path, 'chat')));
  }

  Finder box() => find.widgetWithText(TextField, 'Write, paste or drop anything here, or @');
  Future<void> write(RealApp app, String text) async {
    await app.until(() => box().evaluate().isNotEmpty, 'the box to write in');
    await app.t.enterText(box(), text);
    await app.key(LogicalKeyboardKey.enter);
  }

  testWidgets('an @ does what it says', (t) async {
    final app = make(t);
    await app.start();
    await app.core.run(const Setting('set_up', true));
    await app.go('/chat');
    Future<Thing> newest() async => (await app.core.things(const Query(), limit: 1)).things.single;
    Future<Thing> comes(String title) async {
      late Thing got;
      var there = false;
      for (var i = 0; i < 40 && !there; i++) {
        await app.rest(250);
        final all = (await app.core.things(const Query(), limit: 1)).things;
        there = all.isNotEmpty && all.single.title == title;
        if (there) got = all.single;
      }
      expect(there, isTrue, reason: '$title is in the chat');
      return got;
    }

    // What there is to choose.
    await app.until(() => box().evaluate().isNotEmpty, 'the box to write in');
    await t.enterText(box(), '@');
    await app.see('@reminder');
    await t.enterText(box(), '');

    await write(app, '@reminder call Mum tomorrow at 17:00');
    var got = await comes('Call Mum');
    expect((got.kind, got.remind!.at!.hour), ('event', 17));
    // The day alone brings it back, so it counts from now on.
    await app.until(() => app.core.now.counts.reminders == 1, 'the reminder is counted');

    await write(app, '@todo book the train');
    got = await comes('Book the train');
    expect((got.kind, got.remind!.at), ('event', null));

    await write(app, '@list Camping: tent, torch, rope');
    got = await comes('Camping');
    expect((got.kind, got.words), ('list', 'Tent\nTorch\nRope'));

    await write(app, '@shopping oat milk, eggs');
    await app.see('to Shopping');
    await write(app, '@list of names');
    await comes('');
    expect((await newest()).words, 'Of names');

    // The machine of a test does not know where it is, so the map is asked, with the name in place.
    await write(app, '@location home');
    await app.tapText('Choose on the map');
    await app.see('Drop it');
    // The system's own keyboard takes no text for a second field, so it is put there as pasting does.
    final link = t.widget<TextField>(find.widgetWithText(TextField, 'Or a link from a maps app'));
    link.controller!.text = 'https://www.google.com/maps?q=51.5,-0.12';
    link.onSubmitted!('');
    await app.see('Found it.');
    await app.tapText('Drop it');
    got = await comes('Home');
    expect((got.kind, got.place!.lat, got.tags.contains('home')), ('place', 51.5, true));
    await app.stop();
  });

  testWidgets('from the first start to a chat that stays', (t) async {
    final app = make(t);
    // The system's own keyboard is in use here. It takes no second text for a field that was emptied by the page.
    Future<void> pin(String digits) async {
      await app.until(() => find.byType(TextField).evaluate().isNotEmpty, 'a field for the PIN');
      t.widget<TextField>(find.byType(TextField).last).controller!.text = digits;
    }

    await app.start();
    await app.tapText('Start');
    await app.see('Drop your first thing');

    // Writing.
    await write(app, 'The gate code of the cabin is under the stone');
    await app.see('under the stone');
    await write(app, '18% of 129');
    await app.see('23.22');

    // A file from the disk, as dropping it on the window does.
    final song = app.file('Winter song.txt', utf8.encode('snow on the roof'));
    final id = await app.core.drop(Drop(files: [DropFile(path: song.path)]));
    await app.see('Winter song.txt');

    // Finding.
    await app.go('/search');
    await t.enterText(find.byType(TextField).first, 'stone');
    await app.see('1 found in');
    await app.go('/thing/$id');
    await app.see('Winter song.txt');

    // Reminding.
    await app.go('/remind?thing=$id');
    await t.enterText(find.byType(TextField).first, 'tomorrow at half nine');
    await app.rest(1500);
    await app.tap(find.textContaining('Set reminder'));
    await app.until(() => app.core.now.counts.reminders == 1, 'the reminder is counted');
    await app.go('/remember');
    await app.see('Winter song');

    // Hiding, with a PIN of its own.
    await app.go('/hidden');
    await app.tapText('Choose a PIN');
    await pin('2468');
    await app.tapText('Go on');
    await pin('2468');
    await app.tapText('Use this PIN');
    await app.until(() => app.core.now.lock.pin, 'the PIN is set');
    final secret = (await app.core.find('stone')).words.single.thing.id;
    await app.go('/hold/$secret');
    await app.tapText('Hide');
    await app.until(() => app.core.now.counts.hidden == 1, 'it is hidden');
    expect((await app.core.find('stone')).words, isEmpty);
    await app.go('/chat');
    expect(find.textContaining('under the stone'), findsNothing);

    // Everything is there after a restart, and what is hidden is locked.
    await app.stop();
    await app.start();
    await app.see('Winter song.txt');
    await app.see('23.22');
    expect(app.core.now.counts.reminders, 1);
    expect(app.core.now.lock.open, isFalse);
    await app.go('/hidden');
    await pin('1111');
    await app.tapText('Unlock');
    expect(app.core.now.lock.open, isFalse);
    await pin('2468');
    await app.tapText('Unlock');
    await app.see('under the stone');
    await app.stop();
  });

  testWidgets('two devices become one chat', (t) async {
    if (_cli.isEmpty) fail('Say where the program yfme is: --dart-define=YFME_CLI=<path>');
    final other = p.join(top.path, 'other');
    Future<String> cli(List<String> words) async {
      final r = await t.runAsync(() => Process.run(_cli, ['--dir', other, ...words]));
      expect(r!.exitCode, 0, reason: '$words: ${r.stdout}${r.stderr}');
      return '${r.stdout}';
    }

    final app = make(t);
    await app.start();
    await app.tapText('Start');
    await write(app, 'Written before they met');
    await app.see('Written before they met');

    final home = await Process.start(_cli, ['--dir', other, 'home', '--name', 'Attic']);
    addTearDown(home.kill);
    final said = StringBuffer();
    home.stdout.transform(utf8.decoder).listen(said.write);
    home.stderr.transform(utf8.decoder).listen(said.write);
    await app.until(() => said.toString().contains('#p='), 'the other one runs: $said');

    // The code on the screen of the app, taken by the other one.
    await app.go('/pair');
    await app.until(() => app.core.now.offer != null, 'the app shows a code');
    await cli(['pair', app.core.now.offer!.link]);
    await app.until(() => app.core.now.devices.length == 1, 'they know each other');

    // Both ways, words and files.
    await cli(['send', 'Greetings from the attic']);
    await app.go('/chat');
    await app.see('Greetings from the attic');
    final film = app.file('film.bin', List.generate(9000000, (i) => (i * 31 + i ~/ 977) & 255));
    final id = await app.core.drop(Drop(files: [DropFile(path: film.path)]));
    var there = 0.0;
    await app.until(
      () {
        app.core.thing(id).then((x) => there = (x?.devices ?? 0).toDouble()).ignore();
        return there == 2;
      },
      'the file is on both',
      seconds: 60,
    );
    final got = File(p.join(top.path, 'back.bin'));
    await cli(['get', id, got.path]);
    expect(got.readAsBytesSync(), film.readAsBytesSync());
    expect(await cli(['find', 'before', 'they', 'met']), contains('Written before they met'));

    await app.stop();
    home.kill();
    await home.exitCode.timeout(const Duration(seconds: 20));
  });
}
