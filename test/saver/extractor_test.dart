import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/log.dart';
import 'package:yfme/saver/extractor.dart';

import 'support.dart';

void main() {
  late FakePython python;
  late Extractor x;
  setUp(() {
    python = FakePython();
    x = Extractor(
      dir: '${folderFor().path}/a "quoted" folder',
      js: (s) async => s == 'bad' ? throw StateError('no') : 'out of $s',
      launch: python.launch,
      patience: const Duration(milliseconds: 400),
      ffmpeg: '/x/ffmpeg',
    );
    addTearDown(() async {
      await x.dispose();
      await python.stop();
    });
  });

  Matcher fails(String code) =>
      throwsA(isA<ExtractorFailure>().having((e) => e.code, 'code', code));

  test('it starts once, with a word that only the two know', () async {
    await Future.wait([x.start(), x.start()]);
    await x.start();
    expect(python.starts, 1);
    expect(python.settings['YFME_TOKEN'], hasLength(32));
    expect(python.settings['YFME_FFMPEG'], '/x/ffmpeg');
    expect(python.settings.containsKey('YFME_YTDLP'), false);
    expect(x.version, '2026.12.12');
  });

  test('without Python every question says so', () async {
    await expectLater(x.probe('https://a.example'), fails('offline'));
    python.dead = true;
    await expectLater(x.start(), fails('offline'));
    await expectLater(x.probe('https://a.example'), fails('offline'));
  });

  test('scripts are run by the app', () async {
    await x.start();
    python
      ..say({'id': 's1', 'op': 'js', 'script': 'one'})
      ..say({'id': 's2', 'op': 'js', 'script': 'bad'});
    await until(() => python.scripts.length == 2, 'an answer');
    expect(python.scripts.firstWhere((s) => s['re'] == 's1')['result'], 'out of one');
    expect(python.scripts.firstWhere((s) => s['re'] == 's2')['ok'], false);
  });

  test('a line that breaks ends its questions, and the next one connects again', () async {
    await x.start();
    python.other['probe'] = (_) {
      python.other.remove('probe');
      python.dropLine();
      return true;
    };
    await expectLater(x.probe('https://a.example'), fails('offline'));
    python.answers['https://a.example'] = {'kind': 'playlist'};
    expect((await x.probe('https://a.example'))['kind'], 'playlist');
    expect(python.starts, 1);
  });

  test('what a site says in an error never reaches the log', () async {
    await x.start();
    python.answers['https://a.example/very-private'] = {
      'error': {'code': 'failed', 'message': 'cannot read https://a.example/very-private'},
    };
    await expectLater(x.probe('https://a.example/very-private'), fails('failed'));
    expect(Log.last.join('\n'), isNot(contains('very-private')));
  });

  test('a download tells how far it is and can be stopped', () async {
    await x.start();
    final steps = <(int, int)>[];
    python.other['download'] = (q) {
      python.say({'re': q['id'], 'event': 'progress', 'done': 5, 'total': 10});
      return {'path': '${q['dir']}/${q['stem']}.mkv'};
    };
    final path = await x.download(
      'j',
      url: 'https://a.example',
      format: 'v+a',
      folder: '/tmp',
      name: 'it',
      onStep: (d, t) => steps.add((d, t)),
    );
    expect(path, '/tmp/it.mkv');
    expect(steps, [(5, 10)]);
    await x.stop('j');
    expect(python.asked.last['target'], 'j');
  });

  test('which sites a browser is signed in to', () async {
    await x.start();
    python.other['signed'] = (q) => ['x'];
    expect(await x.signed('firefox', const {}), {'x'});
  });

  test('its folder is made', () async {
    await x.start();
    expect(File('${x.dir}/port').existsSync(), true);
  });
}
