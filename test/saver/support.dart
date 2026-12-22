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

/// A folder of its own for one test.
Directory folderFor() {
  final d = Directory.systemTemp.createTempSync('yfme-saver');
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  return d;
}

/// Waits until something is true, or fails.
Future<void> until(bool Function() ready, [String what = 'it']) async {
  final end = Stopwatch()..start();
  while (!ready()) {
    if (end.elapsed > const Duration(seconds: 20)) fail('$what did not happen');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A recorded answer, as `python/src/yfme_service.py` gives it. The Python tests check that it does.
Map<String, Object?> recorded(String name) =>
    object(jsonDecode(File('test/saver/fixtures/$name.json').readAsStringSync()));

final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...List.filled(60, 1)]);
final webp = Uint8List.fromList([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8 '.codeUnits, 0, 0]);

const phone = Device(id: 'aa', name: 'Pixel', kind: DeviceKind.android);
const desk = Device(id: 'bb', name: 'Desk PC', kind: DeviceKind.linux);

class FakeCore implements CoreApi {
  FakeCore({this.me = phone, this.devices = const [], Map<String, Object?>? settings})
    : settings = settings ?? {};
  Device me;
  List<Device> devices;
  Map<String, Object?> settings;
  final things_ = <String, Thing>{};
  final ran = <Command>[];

  /// Throws to refuse a command.
  FutureOr<void> Function(Command c)? onRun;
  final _events = StreamController<CoreEvent>.broadcast();
  final _changed = StreamController<Set<String>>.broadcast();

  void add(CoreEvent e) => _events.add(e);
  void change(Set<String> ids) => _changed.add(ids);

  void put(String id, String url, {String by = 'aa', Object? save, bool removed = false}) {
    things_[id] = Thing(
      id: id,
      kind: 'link',
      at: DateTime.now(),
      by: by,
      f: {
        'link': {'url': url},
        'save': ?save,
        if (removed) 'removed': 1,
      },
    );
  }

  /// What was told about a thing, in order.
  List<Map<String, Object?>> told(String id) => [
    for (final c in ran)
      if (c is Saved && c.thing == id) c.result,
  ];
  Map<String, Object?> last(String id) => told(id).last;

  @override
  CoreState get now => CoreState(me: me, devices: devices, settings: settings);
  @override
  Stream<CoreState> get states => const Stream.empty();
  @override
  Stream<Set<String>> get changed => _changed.stream;
  @override
  Stream<CoreEvent> get events => _events.stream;
  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) async =>
      Page(things: things_.values.toList());
  @override
  Future<Thing?> thing(String id) async => things_[id];
  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) =>
      throw UnimplementedError();
  @override
  Future<Map<String, Object?>> ask(Ask a) => throw UnimplementedError();
  @override
  Uri file(String root, String name) => throw UnimplementedError();
  @override
  Future<String> drop(Drop d) => throw UnimplementedError();
  @override
  Future<Map<String, Object?>> run(Command c) async {
    ran.add(c);
    await onRun?.call(c);
    return const {};
  }

  @override
  Future<void> dispose() async {}
}

/// What the Rust saver would do, without a network.
class FakeEngine {
  final pages = <String, Map<String, Object?>>{};
  final streams = <String, List<Map<String, Object?>>>{};

  /// What an address gives. Pictures and videos have something by themselves.
  final bytes = <String, List<int>>{};

  /// How the next tries of an address end: `expired`, `http`, `network`, `disk`, `protected`.
  final trouble = <String, List<String>>{};

  /// These stop at half until [release].
  final held = <String>{};
  final started = <Map<String, Object?>>[];
  final stopped = <String>[];
  final forgotten = <String>[];
  final probed = <String>[];

  /// The most that went on at the same time.
  int most = 0;

  /// Jobs whose sound could not be joined.
  bool apart = false;
  final _running = <String, Map<String, Object?>>{};
  StreamController<String>? _events;

  List<String> get urls => [
    for (final s in started) str(object((s['parts']! as List).first)['url']),
  ];

  Stream<String> call(String json) {
    final q = object(jsonDecode(json));
    if (q['op'] == 'events') return (_events = StreamController<String>()).stream;
    return Stream.fromFuture(_answer(q).then(jsonEncode));
  }

  Future<Map<String, Object?>> _answer(Map<String, Object?> q) async {
    switch (q['op']) {
      case 'init':
        return {'ok': null};
      case 'probe':
        final url = str(q['url']);
        probed.add(url);
        final page = pages[url];
        return page == null ? {'error': 'no way there'} : {'ok': page};
      case 'variants':
        return {'ok': streams[q['url']] ?? const []};
      case 'js':
        return {'ok': 'done ${q['script']}'};
      case 'stem':
        return {'ok': _stem(str(q['name']))};
      case 'private':
        File(str(q['path'])).writeAsStringSync(str(q['text']));
        return {'ok': null};
      case 'pause' || 'cancel':
        final id = str(q['id']);
        (q['op'] == 'cancel' ? forgotten : stopped).add(id);
        if (_running.remove(id) != null) {
          _say(id, q['op'] == 'cancel' ? 'cancelled' : 'paused');
        }
        return {'ok': null};
      case 'start':
        final spec = object(q['spec']);
        started.add(spec);
        _running[str(spec['id'])] = spec;
        if (_running.length > most) most = _running.length;
        scheduleMicrotask(() => _go(spec));
        return {'ok': null};
    }
    return {'error': 'unknown'};
  }

  /// Near enough to `names.rs`, which has its own tests.
  static String _stem(String name) {
    final s = name.replaceAll(RegExp(r'[/\\:]'), '-');
    return s.runes.length <= 60 ? s : String.fromCharCodes(s.runes.take(60));
  }

  void _say(String id, String state, [Map<String, Object?> more = const {}]) =>
      _events!.add(jsonEncode({'id': id, 'state': state, 'done': 0, 'total': 0, ...more}));

  void step(String id, int done, int total) => _say(id, 'running', {'done': done, 'total': total});

  Future<void> _go(Map<String, Object?> spec) async {
    final id = str(spec['id']);
    final url = str(object((spec['parts']! as List).first)['url']);
    final wrong = trouble[url];
    await Future<void>.delayed(const Duration(milliseconds: 2));
    if (!_running.containsKey(id)) return;
    if (wrong != null && wrong.isNotEmpty) {
      _running.remove(id);
      return _say(id, 'failed', {'error_kind': wrong.removeAt(0), 'error': 'GET $url'});
    }
    if (held.contains(url)) return step(id, 50, 100);
    _finish(spec);
  }

  void release() {
    held.clear();
    for (final s in _running.values.toList()) {
      _finish(s);
    }
  }

  void _finish(Map<String, Object?> spec) {
    final id = str(spec['id']);
    final parts = [for (final x in spec['parts']! as List) object(x)];
    final url = str(parts.first['url']);
    _running.remove(id);
    final picture = RegExp(r'\.(jpg|webp|image|png)').hasMatch(url);
    final dir = str(spec['dir']);
    final stem = _stem(str(spec['stem']));
    Directory(dir).createSync(recursive: true);
    final f = File(p.join(dir, '$stem.${spec['ext']}'))
      ..writeAsBytesSync(bytes[url] ?? (picture ? jpeg : utf8.encode('film')));
    String? sound;
    if (apart && parts.length > 1) {
      sound = p.join(dir, '$stem (sound).${parts[1]['ext']}');
      File(sound).writeAsStringSync('sound');
    }
    _say(id, 'done', {'path': f.path, 'sound': sound});
  }
}

/// Speaks for `python/src/main.py`, over a real socket.
class FakePython {
  /// Address to answer, `{'error': …}` for a failure, or a recorded one with `answer` or `error` in it.
  final answers = <String, Map<String, Object?>>{};
  final asked = <Map<String, Object?>>[];
  var settings = const <String, String>{};
  var info = <String, Object?>{'ytdlp': '2026.12.12', 'ffmpeg': false, 'js': true, 'newer': false};

  /// Answers for the other questions, or an error code as a `String`.
  final other = <String, Object? Function(Map<String, Object?> q)>{};
  bool dead = false;
  ServerSocket? _server;
  Socket? _app;
  int starts = 0;
  final scripts = <Map<String, Object?>>[];

  Future<void> launch(Map<String, String> with_) async {
    starts++;
    settings = with_;
    if (dead) return;
    if (with_['YFME_YTDLP'] != null) {
      info = {...info, 'ytdlp': p.basename(with_['YFME_YTDLP']!), 'newer': true};
    }
    final s = _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((c) {
      _app = c;
      var hello = false;
      c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
        final q = object(jsonDecode(l));
        if (!hello) {
          if (q['op'] != 'hello' || q['token'] != with_['YFME_TOKEN']) return c.destroy();
          hello = true;
          return say({'re': q['id'], 'ok': true, 'result': info});
        }
        if (q.containsKey('re')) return scripts.add(q);
        asked.add(q);
        _answer(q);
      }, onError: (Object _) {});
      c.done.ignore();
    });
    File(with_['YFME_PORT_FILE']!).writeAsStringSync('${s.port}');
  }

  void say(Map<String, Object?> m) => _app?.write('${jsonEncode(m)}\n');

  void _answer(Map<String, Object?> q) {
    final how = other[q['op']];
    if (how != null) {
      final r = how(q);
      return r is String
          ? say({
              're': q['id'],
              'ok': false,
              'error': {'code': r},
            })
          : say({'re': q['id'], 'ok': true, 'result': r});
    }
    if (q['op'] != 'probe') return say({'re': q['id'], 'ok': true, 'result': true});
    final a =
        answers[q['url']] ??
        {
          'error': {'code': 'unsupported'},
        };
    final e = a['error'];
    if (e == null) return say({'re': q['id'], 'ok': true, 'result': a['answer'] ?? a});
    say({
      're': q['id'],
      'ok': false,
      'error': {'known': a.containsKey('info'), ...object(e)},
    });
  }

  void dropLine() => _app?.destroy();

  int get probes => asked.where((q) => q['op'] == 'probe').length;

  Future<void> stop() async {
    _app?.destroy();
    await _server?.close();
  }
}

Map<String, Object?> page(
  String url, {
  int status = 200,
  String kind = 'page',
  String title = '',
  String picture = '',
  bool video = false,
  List<Map<String, Object?>> media = const [],
  String mime = 'text/html',
  int? size,
  String name = '',
  String site = '',
}) => {
  'final_url': url,
  'kind': kind,
  'status': status,
  'title': title,
  'thumbnail': picture,
  'video_page': video,
  'media': media,
  'mime': mime,
  'size': size,
  'file_name': name,
  'site_name': site,
};

/// A whole saver on top of the fakes.
class Bench {
  Bench({FakeCore? core, Directory? dir}) : core = core ?? FakeCore(), folder = dir ?? folderFor();
  final FakeCore core;
  final Directory folder;
  final engine = FakeEngine();
  final python = FakePython();
  final web = <String, List<int>>{};
  DateTime? at;
  Saver? _saver;
  Saver get saver => _saver!;
  String get dir => p.join(folder.path, 'saver');

  Saver make({
    Future<Inside> Function(String)? inside,
    Duration pace = Duration.zero,
    List<Duration> waits = const [Duration(hours: 1)],
    Duration rest = const Duration(milliseconds: 1),
  }) {
    Directory(dir).createSync(recursive: true);
    DateTime now() => at ?? DateTime.now();
    final e = SaverEngine(dir: dir, call: engine.call);
    final x = Extractor(
      dir: p.join(dir, 'python'),
      js: e.js,
      launch: python.launch,
      patience: const Duration(milliseconds: 500),
    );
    final s = _saver = Saver(
      core: core,
      dir: dir,
      engine: e,
      extractor: x,
      signIns: SignIns(folder: folder.path, writePrivate: e.private, now: now),
      updates: SaverUpdates(
        dir: dir,
        extractor: x,
        now: now,
        get: (from, most) async => web['$from'] ?? (throw const SocketException('offline')),
      ),
      inside: inside,
      now: now,
      pace: pace,
      waits: waits,
      rest: rest,
    );
    addTearDown(() async {
      await s.dispose();
      await python.stop();
    });
    return s;
  }

  /// A link with a recorded answer, and its page.
  void link(String url, String recordedAs, {Map<String, Object?>? at}) {
    python.answers[url] = recorded(recordedAs);
    engine.pages[url] = at ?? page(url, title: 'the page');
  }
}
