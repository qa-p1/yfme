import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/saver/saver.dart';

import 'support.dart';

const index = 'https://pypi.org/pypi/yt-dlp/json';
const ejs = 'https://pypi.org/pypi/yt-dlp-ejs/0.9.0/json';
const files = 'https://files.pythonhosted.org/packages';

void main() {
  late Bench b;
  setUp(() => b = Bench());

  List<int> js(Object? v) => utf8.encode(jsonEncode(v));
  Map<String, Object?> wheel(String name, {String? sum, String host = files}) => {
    'packagetype': 'bdist_wheel',
    'filename': name,
    'url': '$host/$name',
    'digests': {'sha256': sum ?? 'a' * 64},
  };

  void offer(String v, {String? sum, String host = files}) {
    b.web[index] = js({
      'info': {
        'version': v,
        'requires_dist': ['certifi; extra == "default"', 'yt-dlp-ejs==0.9.0; extra == "default"'],
      },
      'urls': [
        {'packagetype': 'sdist', 'filename': 'yt_dlp-$v.tar.gz', 'url': '$files/s'},
        wheel('yt_dlp-$v-py3-none-any.whl', sum: sum, host: host),
      ],
    });
    b.web[ejs] = js({
      'info': {'version': '0.9.0'},
      'urls': [wheel('yt_dlp_ejs-0.9.0-py3-none-any.whl')],
    });
    b.web['$files/yt_dlp-$v-py3-none-any.whl'] = utf8.encode('wheel $v');
    b.web['$files/yt_dlp_ejs-0.9.0-py3-none-any.whl'] = utf8.encode('ejs');
  }

  /// Unpacks as Python would, and says it is the new one.
  void takes() {
    b.python.other['unpack'] = (q) {
      Directory('${q['to']}').createSync(recursive: true);
      return true;
    };
    b.python.other['use'] = (q) =>
        b.python.info = {...b.python.info, 'ytdlp': p.basename('${q['folder']}'), 'newer': true};
  }

  test('a newer one is checked, unpacked, started and used the next time', () async {
    offer('2027.01.05');
    takes();
    final u = b.make().updates;
    expect(await u.check(), UpdateAnswer.updated);
    expect(u.version, '2027.01.05');
    final unpack = b.python.asked.firstWhere((q) => q['op'] == 'unpack');
    expect(unpack['to'], p.join(b.dir, '2027.01.05'));
    expect([for (final w in unpack['wheels']! as List) (w as Map)['sha256']], ['a' * 64, 'a' * 64]);
    expect(Directory(p.join(b.dir, 'new')).existsSync(), false, reason: 'tidied up');
    expect(u.updated, isNotNull);

    final next = Bench(dir: b.folder)..make();
    await next.saver.updates.start();
    expect(next.python.settings['YFME_YTDLP'], p.join(b.dir, '2027.01.05'));
    expect(next.saver.updates.version, '2027.01.05');
  });

  test('a wheel with a wrong hash is refused, and the one before goes on', () async {
    offer('2027.01.05');
    takes();
    b.python.other['unpack'] = (_) => 'wrong_hash';
    final u = b.make().updates;
    expect(await u.check(), UpdateAnswer.refused);
    expect(u.version, '2026.12.12');
    expect(b.python.asked.where((q) => q['op'] == 'use'), isEmpty);
    final next = Bench(dir: b.folder)..make();
    await next.saver.updates.start();
    expect(next.python.settings['YFME_YTDLP'], null);
  });

  test('without a hash, or from somewhere else, nothing is even fetched', () async {
    takes();
    final u = b.make().updates;
    offer('2027.01.05', sum: '');
    expect(await u.check(), UpdateAnswer.refused);
    offer('2027.01.05', host: 'https://evil.example');
    expect(await u.check(), UpdateAnswer.refused);
    offer('../../2027');
    expect(await u.check(), UpdateAnswer.newest);
    expect(b.python.asked, isEmpty);
  });

  test('one that does not start is given back and not tried again by itself', () async {
    offer('2027.01.05');
    takes();
    b.python.other['use'] = (_) => 'does_not_start';
    final u = b.make().updates;
    expect(await u.check(), UpdateAnswer.refused);
    expect(Directory(p.join(b.dir, '2027.01.05')).existsSync(), false);
    b.at = DateTime.now().add(const Duration(days: 8));
    b.python.asked.clear();
    expect(await u.check(quiet: true), UpdateAnswer.newest);
    expect(b.python.asked, isEmpty);
    takes();
    expect(await u.check(), UpdateAnswer.updated, reason: 'the person pressed Check');
  });

  test('while something is saved, it waits for the next start', () async {
    offer('2027.01.05');
    takes();
    b.python.other['use'] = (_) => 'busy';
    expect(await b.make().updates.check(), UpdateAnswer.later);
    final next = Bench(dir: b.folder)..make();
    await next.saver.updates.start();
    expect(next.python.settings['YFME_YTDLP'], endsWith('2027.01.05'));
  });

  test('once a week by itself, and always when asked', () async {
    offer('2026.12.12');
    b.at = DateTime(2026, 12, 22);
    final u = b.make().updates;
    expect(await u.check(quiet: true), UpdateAnswer.newest);
    expect(u.checked, b.at);
    offer('2027.01.05');
    takes();
    b.at = DateTime(2026, 12, 28);
    expect(await u.check(quiet: true), UpdateAnswer.newest);
    expect(u.version, '2026.12.12');
    b.at = DateTime(2026, 12, 29);
    expect(await u.check(quiet: true), UpdateAnswer.updated);
    b.at = DateTime(2020);
    offer('2027.02.01');
    expect(await u.check(quiet: true), UpdateAnswer.updated, reason: 'the clock was set back');
  });

  test('no network says so and is tried again soon', () async {
    final u = b.make().updates;
    expect(await u.check(), UpdateAnswer.offline);
    expect(u.checked, null);
  });

  test('one that takes the app down with it is given up after two starts', () async {
    offer('2027.01.05');
    takes();
    await b.make().updates.check();
    for (var i = 0; i < 2; i++) {
      final crash = Bench(dir: b.folder);
      crash.python.dead = true;
      crash.make();
      await expectLater(crash.saver.updates.start(), throwsA(anything));
      expect(crash.python.settings['YFME_YTDLP'], isNotNull);
    }
    final last = Bench(dir: b.folder)..make();
    await last.saver.updates.start();
    expect(last.python.settings['YFME_YTDLP'], null);
    expect(Directory(p.join(b.dir, '2027.01.05')).existsSync(), false);
  });
}
