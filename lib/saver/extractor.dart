import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:serious_python/serious_python.dart';

import '../core/json.dart';
import '../core/log.dart';

/// Why yt-dlp gave nothing: `login`, `geo`, `unavailable`, `protected`, `unsupported`, `network`, `failed`,
/// `offline` when it does not run, `timeout`, `cancelled`, or what `unpack` and `use` say.
class ExtractorFailure implements Exception {
  const ExtractorFailure(this.code, {this.known = false});
  final String code;

  /// yt-dlp has code for this very site.
  final bool known;
  @override
  String toString() => 'ExtractorFailure($code)';
}

/// Starts the Python part with these settings.
typedef LaunchPython = Future<void> Function(Map<String, String> settings);

/// Talks to yt-dlp, which runs in embedded Python, over a socket that only this app knows the word for.
class Extractor {
  Extractor({
    required this.dir,
    required this._js,
    LaunchPython? launch,
    this.ffmpeg,
    this.patience = const Duration(seconds: 40),
  }) : _launch = launch ?? _python;

  /// Its own folder: the port, and yt-dlp's cache.
  final String dir;

  /// Where ffmpeg is, when there is one beside the app.
  final String? ffmpeg;

  /// How long Python may take to start.
  final Duration patience;
  final Future<String> Function(String script) _js;
  final LaunchPython _launch;

  final _waiting = <String, ({Completer<Object?> done, void Function(Map<String, Object?>)? on})>{};
  Socket? _socket;
  Future<void>? _started;
  Future<void>? _connecting;
  String _word = '';
  int _next = 0;

  /// What it said about itself: `ytdlp`, `ffmpeg`, `js`, `newer`.
  Map<String, Object?> info = const {};
  String get version => str(info['ytdlp']);

  static Future<void> _python(Map<String, String> settings) async {
    final app = await SeriousPython.prepareApp();
    final packed = File(p.join(app, 'main.pyc'));
    final main = packed.existsSync() ? packed.path : p.join(app, 'main.py');
    // Not `run`: that would change the folder the whole app is in.
    final problem = await SeriousPython.runProgram(main, environmentVariables: settings);
    if (problem != null) throw const ExtractorFailure('offline');
  }

  String get _portFile => p.join(dir, 'port');

  /// Starts it once. [newer] is a folder with a newer yt-dlp than the one in the app. It is ready when [info] is.
  Future<void> start({String? newer}) {
    _started ??= () async {
      final r = Random.secure();
      _word = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
      await Directory(dir).create(recursive: true);
      final f = File(_portFile);
      if (f.existsSync()) f.deleteSync();
      await _launch({
        'YFME_PORT_FILE': _portFile,
        'YFME_TOKEN': _word,
        'YFME_DATA_DIR': dir,
        'YFME_YTDLP': ?newer,
        'YFME_FFMPEG': ?ffmpeg,
        'PYTHONIOENCODING': 'utf-8',
        'PYTHONUNBUFFERED': '1',
      });
    }();
    return _connect();
  }

  Future<void> _connect() {
    if (_socket != null) return Future.value();
    // One that failed does not stay: the next question tries again.
    return _connecting ??= _reach().whenComplete(() => _connecting = null);
  }

  Future<void> _reach() async {
    if (_started == null) throw const ExtractorFailure('offline');
    try {
      await _started;
      final port = await _port();
      final s = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 5),
      );
      _socket = s;
      unawaited(s.done.then<void>((_) {}, onError: (Object _) {}));
      s
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            _line,
            onDone: () => _closed(s),
            onError: (Object _) => _closed(s),
            cancelOnError: true,
          );
      info = object(await _send({'op': 'hello', 'token': _word}, patience));
      Log.info('saver: yt-dlp $version runs');
    } on ExtractorFailure {
      _drop();
      rethrow;
    } on Object catch (e) {
      Log.error('saver: Python did not start', e);
      _drop();
      throw const ExtractorFailure('offline');
    }
  }

  Future<int> _port() async {
    final end = Stopwatch()..start();
    while (end.elapsed < patience) {
      final f = File(_portFile);
      if (f.existsSync()) {
        final n = int.tryParse(f.readAsStringSync().trim());
        if (n != null) return n;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw const ExtractorFailure('offline');
  }

  void _drop() {
    _socket?.destroy();
    _socket = null;
  }

  void _closed(Socket s) {
    if (!identical(s, _socket)) return;
    _drop();
    for (final w in _waiting.values.toList()) {
      if (!w.done.isCompleted) w.done.completeError(const ExtractorFailure('offline'));
    }
    _waiting.clear();
  }

  void _line(String line) {
    final Map<String, Object?> m;
    try {
      m = object(jsonDecode(line));
    } on FormatException {
      return;
    }
    final re = m['re'];
    if (re is String) {
      if (m.containsKey('event')) {
        _waiting[re]?.on?.call(m);
        return;
      }
      final done = _waiting.remove(re)?.done;
      if (done == null || done.isCompleted) return;
      if (m['ok'] == true) {
        done.complete(m['result']);
      } else {
        final e = object(m['error']);
        // The message can hold links and names. It is not kept.
        done.completeError(ExtractorFailure(str(e['code']), known: yes(e['known'])));
      }
    } else if (m['op'] == 'js') {
      unawaited(_answerJs(str(m['id']), str(m['script'])));
    }
  }

  Future<void> _answerJs(String id, String script) async {
    try {
      _write({'re': id, 'ok': true, 'result': await _js(script)});
    } on Object catch (e) {
      Log.error('saver: a script failed', e);
      _write({
        're': id,
        'ok': false,
        'error': {'message': 'the script failed'},
      });
    }
  }

  void _write(Map<String, Object?> m) => _socket?.add(utf8.encode('${jsonEncode(m)}\n'));

  Future<Object?> _send(
    Map<String, Object?> m,
    Duration most, {
    void Function(Map<String, Object?>)? on,
  }) {
    final id = 'd${_next++}';
    final done = Completer<Object?>();
    _waiting[id] = (done: done, on: on);
    _write({...m, 'id': id});
    return done.future.timeout(
      most,
      onTimeout: () {
        _waiting.remove(id);
        throw const ExtractorFailure('timeout');
      },
    );
  }

  Future<Object?> _ask(
    Map<String, Object?> m, {
    Duration most = const Duration(seconds: 90),
    void Function(Map<String, Object?>)? on,
  }) async {
    await _connect();
    return _send(m, most, on: on);
  }

  /// What is behind a link. The answer is described at `answer` in `python/src/yfme_service.py`.
  Future<Map<String, Object?>> probe(String url, {String? cookies, String? browser}) async =>
      object(await _ask({'op': 'probe', 'url': url, 'cookies': cookies, 'browser': browser}));

  /// Lets yt-dlp fetch what the engine cannot.
  Future<String> download(
    String id, {
    required String url,
    required String format,
    required String folder,
    required String name,
    String? cookies,
    String? browser,
    void Function(int done, int total)? onStep,
  }) async {
    final r = await _ask(
      {
        'op': 'download',
        'job': id,
        'url': url,
        'format': format,
        'dir': folder,
        'stem': name,
        'cookies': cookies,
        'browser': browser,
      },
      most: const Duration(hours: 6),
      on: (e) => onStep?.call(whole(e['done']), whole(e['total'])),
    );
    return str(object(r)['path']);
  }

  Future<void> stop(String id) async {
    if (_socket == null) return;
    try {
      await _ask({'op': 'cancel', 'target': id}, most: const Duration(seconds: 5));
    } on ExtractorFailure {
      // It is gone, and the download with it.
    }
  }

  /// Checks wheels against their hashes and unpacks them. Throws `wrong_hash` or `damaged`.
  Future<void> unpack(List<({String path, String sha256})> wheels, String to) => _ask({
    'op': 'unpack',
    'wheels': [
      for (final w in wheels) {'path': w.path, 'sha256': w.sha256},
    ],
    'to': to,
  });

  /// Changes to the yt-dlp in [folder], or with null to the one in the app. Throws `does_not_start` or `busy`,
  /// and then the one before goes on.
  Future<void> use(String? folder) async {
    info = object(await _ask({'op': 'use', 'folder': folder}, most: const Duration(minutes: 3)));
  }

  /// Which of [sites] (id to `domains` and `proof`) this browser is signed in to.
  Future<Set<String>> signed(String browser, Map<String, Object?> sites) async =>
      listOf(await _ask({'op': 'signed', 'browser': browser, 'sites': sites}), str).toSet();

  Future<void> dispose() async {
    final s = _socket;
    if (s != null) _closed(s);
  }
}
