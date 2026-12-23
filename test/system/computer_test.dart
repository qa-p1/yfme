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

  test('where the command line is, for a terminal that does not know it', () {
    String? at(String system, String app, [Map<String, String> env = const {}]) =>
        SystemComputer(system: system, env: env, app: app).commandLine;
    expect(
      at('macos', '/Applications/yfme.app/Contents/MacOS/yfme'),
      '/Applications/yfme.app/Contents/Resources/bin/yfme',
    );
    expect(at('windows', r'C:\Users\Mia L\yfme\yfme.exe'), r'"C:\Users\Mia L\yfme\bin\yfme.exe"');
    expect(at('linux', '/home/mia/yfme/yfme'), '/home/mia/yfme/bin/yfme');
    // The AppImage takes the words itself, and a package has put yfme where every terminal looks.
    expect(
      at('linux', '/tmp/.mount/yfme', {'APPIMAGE': '/home/mia/y.AppImage'}),
      '/home/mia/y.AppImage',
    );
    expect(at('linux', '/usr/lib/yfme/yfme'), isNull);
    expect(at('android', '/system/bin/app_process'), isNull);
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

  test('Windows: links that begin with yfme: open this one, and it is written once', () async {
    final did = <String>[];
    var had = '';
    final c = SystemComputer(
      system: 'windows',
      env: const {},
      app: r'C:\Apps\yfme\yfme.exe',
      run: (program, args) async {
        did.add(args.join(' '));
        return ProcessResult(1, args.first == 'query' && had.isEmpty ? 1 : 0, had, '');
      },
    );
    await c.openLinks();
    expect(did, hasLength(4));
    expect(
      did.last,
      r'add HKCU\Software\Classes\yfme\shell\open\command /ve /d "C:\Apps\yfme\yfme.exe" "%1" /f',
    );
    did.clear();
    had = r'    (Default)    REG_SZ    "C:\Apps\yfme\yfme.exe" "%1"';
    await c.openLinks();
    expect(did, hasLength(1), reason: 'it only looked');
  });

  test('Linux: links open the yfme that was only unpacked, but never beside a package', () async {
    final ran = <String>[];
    SystemComputer make({String dirs = '/nowhere', String? image}) => SystemComputer(
      system: 'linux',
      env: {'HOME': home.path, 'XDG_DATA_DIRS': dirs, 'APPIMAGE': ?image},
      app: '${home.path}/100% mine/yfme',
      run: (program, args) async {
        ran.add(program);
        return ProcessResult(1, 0, '', '');
      },
    );
    final entry = File('${home.path}/.local/share/applications/io.github.qap1.yfme.desktop');
    final own = Directory('${home.path}/packages/applications')..createSync(recursive: true);
    final package = File('${own.path}/io.github.qap1.yfme.desktop')..writeAsStringSync('x');
    await make(dirs: '${home.path}/packages').openLinks();
    expect(entry.existsSync(), isFalse);
    package.deleteSync();
    await make().openLinks();
    expect(entry.readAsStringSync(), contains('Exec="${home.path}/100%% mine/yfme" %u'));
    expect(entry.readAsStringSync(), contains('MimeType=x-scheme-handler/yfme;'));
    expect(ran, ['update-desktop-database', 'xdg-mime']);
    await make().openLinks();
    expect(ran, hasLength(2));
    await make(image: '/home/me/yfme.AppImage').openLinks();
    expect(entry.readAsStringSync(), contains('Exec="/home/me/yfme.AppImage" %u'));
  }, skip: Platform.isWindows);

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
