import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/core/core_api.dart';
import 'package:yfme/saver/engine.dart';
import 'package:yfme/saver/extractor.dart';
import 'package:yfme/saver/saver.dart';

import 'support.dart';

/// The saver with the real engine and the real yt-dlp, and a website on this computer.
///
/// `cargo build --manifest-path rust/Cargo.toml -p yfme_saver --example ask`
/// `pip install yt-dlp yt-dlp-ejs certifi`, and YFME_PYTHON when it is in an environment of its own.
String? _ask() {
  final target = Platform.environment['CARGO_TARGET_DIR'] ?? 'rust/target';
  final f = File(p.join(target, 'debug', 'examples', Platform.isWindows ? 'ask.exe' : 'ask'));
  return f.existsSync() ? f.path : null;
}

String? _python() {
  for (final x in [?Platform.environment['YFME_PYTHON'], 'python3', 'python']) {
    try {
      if (Process.runSync(x, ['-c', 'import yt_dlp']).exitCode == 0) return x;
    } on ProcessException {
      continue;
    }
  }
  return null;
}

String? _ffmpeg() {
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0 ? 'ffmpeg' : null;
  } on ProcessException {
    return null;
  }
}

class RealEngine {
  RealEngine(this._p) {
    _p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      final j = jsonDecode(l) as Map<String, Object?>;
      _out[j['n']]?.add(jsonEncode(j['a']));
    });
  }
  static Future<RealEngine> start(String program) async =>
      RealEngine(await Process.start(program, const [], environment: const {'YFME_OFFLINE': '1'}));
  final Process _p;
  final _out = <Object?, StreamController<String>>{};
  Stream<String> call(String json) {
    final n = _out.length;
    final c = _out[n] = StreamController<String>();
    _p.stdin.writeln(jsonEncode({'n': n, 'q': jsonDecode(json)}));
    return c.stream;
  }

  Future<int> stop() {
    _p.kill();
    return _p.exitCode;
  }
}

void main() {
  final (ask, python, ffmpeg) = (_ask(), _python(), _ffmpeg());
  final missing = ask == null
      ? 'the saver is not built: cargo build -p yfme_saver --example ask'
      : python == null
      ? 'no Python with yt-dlp'
      : ffmpeg == null
      ? 'no ffmpeg to make a test video'
      : null;
  late Directory dir;
  late HttpServer web;
  late String at;
  late Uint8List film;
  final ranges = <int>[];

  /// How many pieces of a file may still go out before the line stands still. Null: all.
  int? pieces;

  setUp(() async {
    dir = folderFor();
    ranges.clear();
    pieces = null;
    final made = Process.runSync(ffmpeg!, [
      '-v', 'error', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=25:d=5', //
      '-f', 'lavfi', '-i', 'sine=d=5', '-c:v', 'mpeg4', '-b:v', '6M', '-c:a', 'aac', '-shortest',
      '${dir.path}/film.mp4',
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    // Large enough for six pieces of 4 MiB: the rest is a box that players skip.
    final small = File('${dir.path}/film.mp4').readAsBytesSync();
    final free = ByteData(8)
      ..setUint32(0, (24 << 20) - small.length)
      ..setUint32(4, 0x66726565);
    film = Uint8List(24 << 20)
      ..setAll(0, small)
      ..setAll(small.length, free.buffer.asUint8List());
    web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    at = 'http://127.0.0.1:${web.port}';
    web.listen((q) async {
      final a = q.response;
      if (q.uri.path == '/clip') {
        a.headers.contentType = ContentType.html;
        a.write(
          '<html><head><title>Sea trial</title><meta property="og:type" content="video">'
          '<meta property="og:title" content="Sea trial / day 1: &quot;wind&quot;"></head>'
          '<body><video src="/film.mp4"></video></body></html>',
        );
        return a.close();
      }
      if (q.uri.path != '/film.mp4') {
        a.statusCode = 404;
        return a.close();
      }
      var (from, to) = (0, film.length - 1);
      final r = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(q.headers.value('range') ?? '');
      a.headers
        ..set('accept-ranges', 'bytes')
        ..set('etag', '"film"')
        ..contentType = ContentType('video', 'mp4');
      if (r != null) {
        from = int.parse(r[1]!);
        if (r[2]!.isNotEmpty) to = int.parse(r[2]!).clamp(0, film.length - 1);
        a.statusCode = 206;
        a.headers.set('content-range', 'bytes $from-$to/${film.length}');
      }
      final piece = r != null && r[2]!.isNotEmpty;
      if (piece) {
        ranges.add(from);
        if (pieces == 0) return; // It never answers.
        if (pieces != null) pieces = pieces! - 1;
      }
      a.contentLength = to - from + 1;
      if (q.method == 'HEAD') return a.close();
      try {
        a.add(Uint8List.sublistView(film, from, to + 1));
        await a.close();
      } on Object {
        // The saver went away, which is what the test is about.
      }
    });
  });
  tearDown(() => web.close(force: true));

  Future<(Saver, RealEngine, FakeCore, Future<void> Function())> make() async {
    final engine = await RealEngine.start(ask!);
    final core = FakeCore();
    final home = p.join(dir.path, 'saver');
    Directory(home).createSync();
    Process? service;
    final e = SaverEngine(dir: home, call: engine.call);
    final x = Extractor(
      dir: p.join(home, 'python'),
      js: e.js,
      launch: (settings) async {
        service = await Process.start(
          python!,
          ['python/src/main.py'],
          environment: {...settings, 'YFME_OFFLINE': '1', 'PYTHONDONTWRITEBYTECODE': '1'},
        );
        unawaited(service!.stdout.drain<void>());
        unawaited(service!.stderr.drain<void>());
      },
    );
    final s = Saver(
      core: core,
      dir: home,
      engine: e,
      extractor: x,
      signIns: SignIns(folder: dir.path, writePrivate: e.private),
      updates: SaverUpdates(dir: home, extractor: x),
      pace: Duration.zero,
      rest: const Duration(milliseconds: 100),
    );
    var over = false;
    Future<void> stop() async {
      if (over) return;
      over = true;
      await s.dispose();
      await engine.stop();
      service?.kill();
      await service?.exitCode;
    }

    addTearDown(stop);
    return (s, engine, core, stop);
  }

  test('a page with a film is saved whole, with a name every system takes', () async {
    final (saver, _, core, _) = await make();
    core.onRun = (c) {
      if (c is! Saved || c.result['state'] != 'done') return;
      final f = (c.result['files']! as List).first as Map;
      expect(File('${f['path']}').readAsBytesSync(), film);
    };
    await saver.save('t', '$at/clip');
    final r = core.last('t');
    expect((r['state'], r['kind']), ('done', 'video'));
    final name = '${((r['files']! as List).first as Map)['name']}';
    expect(name, startsWith('Sea trial'));
    expect(name, endsWith('.mp4'));
    expect(name, isNot(matches(r'[/\\:"]')));
  }, skip: missing);

  test('a stop at half goes on where it was, in a new yfme', () async {
    pieces = 3;
    final (saver, _, core, stop) = await make();
    unawaited(saver.save('t', '$at/film.mp4'));
    await until(() => core.told('t').any((r) => ((r['part'] ?? 0.0) as double) == 0.5), 'half');
    await stop();
    expect(core.last('t')['state'], 'saving');

    final before = {...ranges};
    ranges.clear();
    pieces = null;
    final (again, _, core2, _) = await make();
    core2.onRun = (c) {
      if (c is! Saved || c.result['state'] != 'done') return;
      expect(
        File('${((c.result['files']! as List).first as Map)['path']}').readAsBytesSync(),
        film,
      );
    };
    await again.save('t', '$at/film.mp4');
    expect(core2.last('t')['state'], 'done');
    expect(before, hasLength(6));
    expect(ranges, hasLength(3), reason: 'only what was not there');
  }, skip: missing);

  test('the cookie file is for its owner only', () async {
    final (saver, _, _, _) = await make();
    await saver.engine.start();
    await saver.signIns.keep(signInSites.first, const [SiteCookie(name: 'sessionid', value: 'x')]);
    expect(File(saver.signIns.cookieFile!).statSync().mode & 0x1ff, 0x180); // rw-------
  }, skip: missing ?? (Platform.isWindows ? 'Windows has no such bits' : null));

  test('nothing there', () async {
    final (saver, _, core, _) = await make();
    await saver.save('t', '$at/gone');
    expect(core.last('t'), {'state': 'failed', 'code': 'cannot_save'});
  }, skip: missing);
}
