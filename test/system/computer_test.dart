import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/failure.dart';
import 'package:yfme/system/about_app.dart';
import 'package:yfme/system/computer.dart';

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('yfme computer'));
  tearDown(() => home.deleteSync(recursive: true));

  test('Linux: the entry of each file manager comes and goes', () async {
    final app = File('${home.path}/an app/yfme')..createSync(recursive: true);
    final c = SystemComputer(
      system: 'linux',
      env: {'HOME': home.path, 'XDG_DATA_HOME': '${home.path}/data'},
      app: app.path,
    );
    expect(await c.rightClick, isFalse);
    await c.setRightClick(on: true);
    expect(await c.rightClick, isTrue);
    expect(c.files().keys.every((f) => File(f).existsSync()), isTrue);
    final script = File('${home.path}/data/nautilus/scripts/Send to yfme');
    expect(script.statSync().mode & 0x49, 0x49, reason: 'it may be run');
    await c.setRightClick(on: false);
    expect(await c.rightClick, isFalse);
    expect(c.files().keys.any((f) => File(f).existsSync()), isFalse);
  });

  test('Linux: the script gives every file on, whatever its name', () async {
    final app = File("${home.path}/an app's/yfme")..createSync(recursive: true);
    final got = File('${home.path}/got');
    File("${home.path}/an app's/bin/yfme")
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\nprintf "%s|%s\\n" "\$1" "\$2" >> "${got.path}"\n');
    Process.runSync('chmod', ['755', "${home.path}/an app's/bin/yfme"]);
    final c = SystemComputer(system: 'linux', env: {'HOME': home.path}, app: app.path);
    await c.setRightClick(on: true);
    final script = c.files().keys.first;
    final r = await Process.run(
      script,
      const [],
      environment: {'NAUTILUS_SCRIPT_SELECTED_FILE_PATHS': '/a b.txt\n/\$(touch x) `y`.txt\n'},
    );
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(got.readAsLinesSync(), ['send|/a b.txt', r'send|/$(touch x) `y`.txt']);
  }, skip: Platform.isWindows);

  test('an AppImage has no place that stays', () async {
    final c = SystemComputer(
      system: 'linux',
      env: {'HOME': home.path, 'APPIMAGE': '/x'},
      app: '/y',
    );
    expect(c.noRightClick, isNotNull);
    await expectLater(c.setRightClick(on: true), throwsA(isA<AppFailure>()));
  });

  test('macOS: a Quick Action, and nothing is left of it', () async {
    final c = SystemComputer(
      system: 'macos',
      env: {'HOME': home.path},
      app: '/Applications/yfme & co.app/Contents/MacOS/yfme',
    );
    await c.setRightClick(on: true);
    final flow = c.files().keys.last;
    expect(
      File(flow).readAsStringSync(),
      contains('yfme &amp; co.app/Contents/Resources/bin/yfme'),
    );
    await c.setRightClick(on: false);
    expect(Directory('${home.path}/Library/Services/Send to yfme.workflow').existsSync(), isFalse);
  });

  test('Windows: the same keys as the installer', () async {
    final did = <String>[];
    var code = 0;
    final c = SystemComputer(
      system: 'windows',
      env: const {},
      app: r'C:\Apps\yfme\yfme.exe',
      run: (program, args) async {
        did.add('$program ${args.join(' ')}');
        return ProcessResult(1, code, '', '');
      },
    );
    await c.setRightClick(on: true);
    expect(
      did,
      contains(
        r'reg add HKCU\Software\Classes\*\shell\yfme\command /ve /d "C:\Apps\yfme\bin\yfme.exe" send "%1" /f',
      ),
    );
    did.clear();
    await c.setRightClick(on: false);
    expect(did.where((d) => d.startsWith('reg delete')), hasLength(2));
    code = 1;
    expect(await c.rightClick, isFalse);
    await expectLater(c.setRightClick(on: true), throwsA(isA<AppFailure>()));
  });

  test('the list of licences names what is not from Dart', () {
    final all = readLicences(File(licencesAsset).readAsStringSync());
    expect(all.length, greaterThan(100));
    expect(all.every((l) => l.names.isNotEmpty && l.text.isNotEmpty), isTrue);
    final names = all.expand((l) => l.names).join('\n').toLowerCase();
    for (final n in ['ffmpeg', 'whisper', 'iroh']) {
      expect(names, contains(n));
    }
  });
}
