import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String read(String path) => File(path).readAsStringSync();

/// The names of yfme's files in a text.
Set<String> names(String text) => {
  for (final m in RegExp(
    r'yfme-(?:android|ios|windows|macos|linux|cli)-?[\w-]*\.(?:apk|ipa|exe|zip|dmg|deb|AppImage|tar\.gz)',
  ).allMatches(text))
    m[0]!,
};

void main() {
  final python = Platform.isWindows ? 'python' : 'python3';
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('yfme-release-'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('the files of a release', () {
    // `{a,b}` is written out in the workflow's list of what has to be there.
    final built = {
      for (final n in ['arm64', 'arm32', 'x86_64', 'universal']) 'yfme-android-$n.apk',
      'yfme-ios-unsigned.ipa',
      'yfme-windows-setup.exe',
      'yfme-windows-x64.zip',
      'yfme-macos.dmg',
      'yfme-linux-amd64.deb',
      'yfme-linux-x86_64.AppImage',
      'yfme-linux-x64.tar.gz',
      'yfme-cli-linux-x64.tar.gz',
      'yfme-cli-linux-arm64.tar.gz',
    };

    test('have the same names on the site', () => expect(names(read('site/index.html')), built));

    test('and in every text that names one', () {
      for (final f in ['docs/release.md', 'docs/home.md', 'packaging/linux/pack.sh']) {
        final said = names(read(f));
        expect(said, isNotEmpty, reason: f);
        expect(built.containsAll(said), isTrue, reason: '$f: ${said.difference(built)}');
      }
    });

    test('are all asked for before a release is made', () {
      final flow = read('.github/workflows/build.yml');
      final list = flow.substring(
        flow.indexOf('for f in yfme-android'),
        flow.indexOf('is missing'),
      );
      expect(list, contains('yfme-android-{arm64,arm32,x86_64,universal}.apk'));
      expect(list, contains('yfme-cli-linux-{x64,arm64}.tar.gz'));
      for (final n in built.where((n) => !n.contains('-android-') && !n.contains('-cli-'))) {
        expect(list, contains(n));
      }
    });
  });

  group('the site', () {
    final page = read('site/index.html');

    test('loads nothing: no address in it but links to press', () {
      final links = RegExp(r'''<a [^>]*href="[^"]*"''');
      final script = RegExp(r"'https://github\.com/qa-p1/yfme/releases/latest/download/'");
      final rest = page
          .replaceAll(RegExp('base64,[A-Za-z0-9+/=]+'), '')
          .replaceAll(links, '')
          .replaceAll(script, '')
          .replaceAll('http://www.w3.org/2000/svg', '')
          .replaceAll('yfme://', '');
      expect(RegExp('(https?:)?//[a-z]').allMatches(rest).map((m) => m[0]), isEmpty);
      expect(RegExp(r'\bsrc\s*=|@import|fetch\(|XMLHttp|sendBeacon').hasMatch(page), isFalse);
      expect(page, contains("default-src 'none'"));
      expect(page, contains('<meta name="referrer" content="no-referrer">'));
    });

    test('only ever hands the part after # to yfme on this device', () {
      expect(page, contains("href = 'yfme://pair' + h"));
      expect(page, contains("href = 'yfme://gift' + h"));
      expect(RegExp(r'\+ h\b').allMatches(page), hasLength(2));
      expect('location.hash'.allMatches(page), hasLength(1));
    });

    test('works without a script: every file is a plain link', () {
      final plain = page.substring(0, page.indexOf('<script>'));
      expect(names(plain), names(page));
    });
  });

  group('the source for AltStore', () {
    const plist =
        '<?xml version="1.0"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>';

    Future<File> ipa(String version) async {
      final app =
          '$plist<key>CFBundleIdentifier</key><string>io.github.qap1.yfme</string>'
          '<key>CFBundleDisplayName</key><string>yfme</string>'
          '<key>CFBundleShortVersionString</key><string>$version</string>'
          '<key>CFBundleVersion</key><string>7</string><key>MinimumOSVersion</key><string>15.0</string>'
          '<key>NSCameraUsageDescription</key><string>To scan.</string></dict></plist>';
      const part =
          '$plist<key>CFBundleIdentifier</key><string>io.github.qap1.yfme.share</string>'
          '<key>NSMicrophoneUsageDescription</key><string>To record.</string></dict></plist>';
      for (final (at, text) in [
        ('', app),
        ('PlugIns/Share.appex/', part),
        // What packages bring along has lists of its own, which are not the app's.
        ('Frameworks/A.framework/', 'x'),
      ]) {
        File(p.join(dir.path, 'Payload/Runner.app', '${at}Info.plist'))
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      final file = File(p.join(dir.path, 'yfme-ios-unsigned.ipa'));
      final made = await Process.run(python, [
        '-m',
        'zipfile',
        '-c',
        file.path,
        'Payload',
      ], workingDirectory: dir.path);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      return file;
    }

    Future<ProcessResult> make(File ipa, String tag) => Process.run(python, [
      'tool/altstore.py',
      ipa.path,
      tag,
      p.join(dir.path, 'altstore.json'),
      '--date',
      '2026-12-24T10:00:00Z',
    ]);

    test('says what the app says', () async {
      final file = await ipa('1.0.0');
      final r = await make(file, 'v1.0.0');
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final made = jsonDecode(read(p.join(dir.path, 'altstore.json'))) as Map<String, Object?>;
      final app = (made['apps']! as List).single as Map<String, Object?>;
      expect(app['bundleIdentifier'], 'io.github.qap1.yfme');
      final version = (app['versions']! as List).single as Map<String, Object?>;
      expect(version, {
        'version': '1.0.0',
        'buildVersion': '7',
        'date': '2026-12-24T10:00:00Z',
        'localizedDescription': isNotEmpty,
        'downloadURL':
            'https://github.com/qa-p1/yfme/releases/download/v1.0.0/yfme-ios-unsigned.ipa',
        'size': file.lengthSync(),
        'minOSVersion': '15.0',
      });
      expect(app['appPermissions'], {
        'entitlements': ['com.apple.security.application-groups'],
        'privacy': {
          'NSCameraUsageDescription': 'To scan.',
          'NSMicrophoneUsageDescription': 'To record.',
        },
      });
    });

    test('is not made for another version than the tag', () async {
      final r = await make(await ipa('1.0.0'), 'v1.0.1');
      expect(r.exitCode, isNot(0));
      expect(r.stderr, contains('The app is 1.0.0 and the release is v1.0.1'));
    });
  });

  test('the text of a release names every check that is still open', () async {
    final out = p.join(dir.path, 'text.md');
    final r = await Process.run(python, ['tool/release_text.py', 'v1.0.0', out]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final text = read(out);
    expect(text, contains('blob/v1.0.0/docs/device-tests.md'));
    expect(text, isNot(contains('{tag}')));
    expect(text, isNot(contains('<!--')));
    final open = RegExp(
      r'^### \d+\. (.+)$',
      multiLine: true,
    ).allMatches(read('docs/device-tests.md'));
    for (final m in open) {
      expect(text, contains(m[1]));
    }
  });
}
