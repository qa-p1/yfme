/// Talks to the embedded extractor (yt-dlp in embedded Python) over a local
/// socket, and answers its requests to run JavaScript in the Rust engine.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:serious_python/serious_python.dart';

import '../src/rust/api/engine.dart' as rust;

class ExtractorError implements Exception {
  ExtractorError(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'ExtractorError($code): $message';
}

class Extractor {
  Extractor._();
  static final instance = Extractor._();

  Socket? _socket;
  final _pending = <String, Completer<Object?>>{};
  final _listeners = <String, void Function(Map<String, Object?>)>{};
  int _next = 0;
  Future<void>? _starting;
  String _token = '';
  late String _portFile;
  bool hasFfmpeg = false;
  bool available = false;
  Map<String, Object?> info = const {};

  /// Start the Python service in the background. Safe to call more than once.
  Future<void> start(String dataDir) => _starting ??= _start(dataDir);

  Future<void> _start(String dataDir) async {
    final rnd = Random.secure();
    _token = List.generate(24, (_) => rnd.nextInt(16).toRadixString(16)).join();
    final dir = Directory(p.join(dataDir, 'extractor'))
      ..createSync(recursive: true);
    _portFile = p.join(dir.path, 'port');
    final pf = File(_portFile);
    if (pf.existsSync()) pf.deleteSync();
    await SeriousPython.run(
      appFileName: 'main.py',
      environmentVariables: {
        'YFDM_PORT_FILE': _portFile,
        'YFDM_TOKEN': _token,
        'YFDM_DATA_DIR': dir.path,
        'PYTHONIOENCODING': 'utf-8',
        'PYTHONUNBUFFERED': '1',
      },
    );
  }

  Future<void> _connect() async {
    if (_socket != null) return;
    if (_starting == null) {
      throw ExtractorError('offline', 'Extractor not started');
    }
    await _starting;
    final deadline = DateTime.now().add(const Duration(seconds: 40));
    int? port;
    while (DateTime.now().isBefore(deadline)) {
      final f = File(_portFile);
      if (f.existsSync()) {
        port = int.tryParse(f.readAsStringSync().trim());
        if (port != null) break;
      }
      await Future.delayed(const Duration(milliseconds: 150));
    }
    if (port == null) {
      throw ExtractorError('offline', 'Extractor did not start');
    }
    final s = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 5),
    );
    _socket = s;
    s
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _onLine,
          onDone: _onClosed,
          onError: (_) => _onClosed(),
          cancelOnError: true,
        );
    final hello = await _send({
      'op': 'hello',
      'token': _token,
    }, timeout: const Duration(seconds: 10));
    if (hello is Map) {
      info = hello.cast<String, Object?>();
      hasFfmpeg = info['ffmpeg'] == true;
    }
    available = true;
  }

  void _onClosed() {
    _socket = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(
          ExtractorError('offline', 'Extractor connection closed'),
        );
      }
    }
    _pending.clear();
  }

  void _onLine(String line) {
    final Map<String, Object?> msg;
    try {
      msg = (jsonDecode(line) as Map).cast<String, Object?>();
    } catch (_) {
      return;
    }
    final re = msg['re'] as String?;
    if (re != null && msg.containsKey('event')) {
      _listeners[re]?.call(msg);
      return;
    }
    if (re != null) {
      final c = _pending.remove(re);
      if (c == null || c.isCompleted) return;
      if (msg['ok'] == true) {
        c.complete(msg['result']);
      } else {
        final e = (msg['error'] as Map?) ?? {};
        c.completeError(
          ExtractorError('${e['code'] ?? 'failed'}', '${e['message'] ?? ''}'),
        );
      }
      return;
    }
    if (msg['op'] == 'js') {
      _runJs(msg['id'] as String, msg['script'] as String);
    }
  }

  Future<void> _runJs(String id, String script) async {
    try {
      final out = await rust.jsEval(script: script);
      _write({'re': id, 'ok': true, 'result': out});
    } catch (e) {
      _write({
        're': id,
        'ok': false,
        'error': {'message': '$e'},
      });
    }
  }

  void _write(Map<String, Object?> m) {
    _socket?.add(utf8.encode('${jsonEncode(m)}\n'));
  }

  Future<Object?> _send(
    Map<String, Object?> m, {
    Duration timeout = const Duration(seconds: 60),
    void Function(Map<String, Object?>)? onEvent,
  }) {
    final id = 'd${_next++}';
    final c = Completer<Object?>();
    _pending[id] = c;
    if (onEvent != null) _listeners[id] = onEvent;
    _write({...m, 'id': id});
    return c.future
        .timeout(
          timeout,
          onTimeout: () {
            _pending.remove(id);
            throw ExtractorError('timeout', 'The site took too long to answer');
          },
        )
        .whenComplete(() => _listeners.remove(id));
  }

  /// Sign-in sources used for every request (see SignIns).
  String? cookieFile;
  String? browser;

  Future<Map<String, Object?>> probe(String url) async {
    await _connect();
    final r = await _send({
      'op': 'probe',
      'url': url,
      'cookies': cookieFile,
      'browser': browser,
    }, timeout: const Duration(seconds: 90));
    return (r as Map).cast<String, Object?>();
  }

  /// Download through the extractor itself (formats the engine can't fetch, or conversions).
  Future<String> download({
    required String jobId,
    required String url,
    required String format,
    required String dir,
    required String stem,
    String? audioFormat,
    required void Function(int done, int total, double speed) onProgress,
  }) async {
    await _connect();
    final r = await _send(
      {
        'op': 'download',
        'url': url,
        'cookies': cookieFile,
        'browser': browser,
        'format': format,
        'dir': dir,
        'stem': stem,
        'audio_format': audioFormat,
        'job': jobId,
      },
      timeout: const Duration(hours: 6),
      onEvent: (e) => onProgress(
        (e['done'] as num?)?.toInt() ?? 0,
        (e['total'] as num?)?.toInt() ?? 0,
        (e['speed'] as num?)?.toDouble() ?? 0,
      ),
    );
    return '${(r as Map)['path']}';
  }

  Future<void> cancelDownload(String jobId) async {
    if (_socket == null) return;
    await _send({
      'op': 'cancel',
      'target': jobId,
    }, timeout: const Duration(seconds: 5)).catchError((_) => null);
  }
}
