// A real Android: the chat is written outside of the app, the app is deleted, and a new one brings it back. `.github/phone_test.sh`
// runs the two parts, and the app is deleted in between.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yfme/app/services.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/outside.dart';

import 'real_app.dart';

const _part = int.fromEnvironment('PART', defaultValue: 1);

/// One white dot, because Android has rules of its own for pictures.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final outside = SystemOutside();

  Future<RealApp> start(WidgetTester t) async {
    addTearDown(endCore);
    final app = RealApp(t, await getApplicationSupportDirectory(), name: 'Phone');
    await app.start(
      services: (core) async {
        final copy = CopyOutside(core, outside);
        return AppServices([Service('outside', start: copy.start, stop: copy.dispose)]);
      },
    );
    return app;
  }

  Future<Map<String, Object?>> copied(RealApp app, int things) async {
    var c = const <String, Object?>{};
    for (var i = 0; i < 90; i++) {
      c = object((await app.core.ask(const Ask('backup')))['copy']);
      if (whole(c['things']) >= things && c['problem'] == null) return c;
      await app.core.run(const CopyNow());
      await app.rest(1000);
    }
    fail('no copy of $things things: $c');
  }

  Future<List<String>> texts(RealApp app) async => [
    for (final t in (await app.core.things(const Query())).things) str(t.f['text']),
  ];

  if (_part == 1) {
    testWidgets('the chat goes outside of the app by itself', (t) async {
      final app = await start(t);
      expect(await outside.found(), isEmpty);
      await app.core.run(const Setting('set_up', true));
      await app.core.drop(const Drop(kind: 'note', text: 'written before it was deleted'));
      final tmp = await getTemporaryDirectory();
      for (final (name, bytes) in [
        ('dot.png', _png),
        ('paper.txt', utf8.encode('the only copy')),
      ]) {
        final f = File(p.join(tmp.path, name))..writeAsBytesSync(bytes);
        await app.core.drop(Drop(files: [DropFile(path: f.path, take: true)]));
      }
      final at = (await outside.at())!;
      debugPrint('PHONE: writes ${at.writes}, sees ${at.sees}, ${at.folder}');
      expect(at.writes, isTrue);
      final c = await copied(app, 3);
      expect(c['folder'], at.folder);
      final there = [
        for (final f in Directory(at.folder).listSync(recursive: true))
          if (f is File) p.basename(f.path),
      ];
      expect(there, containsAll(['dot.png', 'paper.txt', 'keys.json', 'head.json']));
    });
    return;
  }

  testWidgets('a new yfme finds it and brings it back', (t) async {
    final app = await start(t);
    expect(app.core.now.setUp, isFalse, reason: 'nothing of the old one is inside the app');
    final found = await outside.found();
    debugPrint('PHONE: found $found');
    expect(found, hasLength(1));
    await app.see('Bring your chat back');
    final look = await app.core.ask(Ask('copy_look', {'folder': found.single}));
    debugPrint('PHONE: before the right ${look['hidden']}');
    expect(look['hidden'], isTrue);
    // Begun anew all the same. That is safe too, and does not touch the old one.
    await app.core.run(const Setting('set_up', true));
    await app.core.drop(const Drop(kind: 'note', text: 'written after'));
    expect((await copied(app, 1))['folder'], '${found.single} 2');

    // The person allows it, as `.github/phone_test.sh` does here.
    Directory(p.join(p.dirname(found.single), 'yfme-asks')).createSync();
    for (var i = 0; i < 120 && !(await outside.at())!.sees; i++) {
      await app.rest(1000);
    }
    expect((await outside.at())!.sees, isTrue);
    final seen = await app.core.ask(Ask('copy_look', {'folder': found.single}));
    expect((seen['things'], seen['mine']), (3, false));
    final r = await app.core.run(RestoreBackup(found.single, here: true));
    expect(r['damaged'], 0);
    expect(await texts(app), containsAll(['written before it was deleted', 'written after']));
    final c = await copied(app, 4);
    expect(c['folder'], found.single);
    expect(Directory('${found.single} 2').existsSync(), isFalse);
    final paper = Directory(found.single)
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => p.basename(f.path) == 'paper.txt');
    expect(paper.readAsStringSync(), 'the only copy');
  });
}
