import 'dart:async';
import 'dart:convert';

import '../core/json.dart';
import '../core/log.dart';
import '../src/rust/api.dart' as rust;
import 'models.dart';

/// Why the engine gave up: `expired`, `http`, `network`, `disk`, `file`, `protected`, `merge`, `stopped`, or
/// `failed` for an answer that is none.
class EngineFailure implements Exception {
  const EngineFailure(this.kind);
  final String kind;
  @override
  String toString() => 'EngineFailure($kind)';
}

/// What a first look at the page itself says.
class PageProbe {
  PageProbe(this.j);
  final Map<String, Object?> j;
  String get url => str(j['final_url']);

  /// `file`, `stream` or `page`.
  String get kind => str(j['kind']);
  int get status => whole(j['status']);
  String get mime => str(j['mime']);
  int? get size => wholeOr(j['size']);
  String get fileName => str(j['file_name']);
  String get title => str(j['title']);
  String get about => str(j['description']);
  String get site => str(j['site_name']);
  String get picture => str(j['thumbnail']);
  bool get videoPage => yes(j['video_page']);
  List<({String url, String kind})> get media =>
      listOf(j['media'], (x) => (url: str(object(x)['url']), kind: str(object(x)['kind'])));
}

typedef Fetched = ({String path, String? sound});

/// The Rust part that downloads and joins. One in a process.
class SaverEngine {
  /// [dir] keeps what is half done, so that it goes on after a restart.
  SaverEngine({required this.dir, Stream<String> Function(String json)? call})
    : _call = call ?? ((json) => rust.saverCall(json: json));
  final String dir;
  final Stream<String> Function(String json) _call;
  final _jobs = <String, ({Completer<Fetched> done, void Function(int, int)? onStep})>{};
  StreamSubscription<String>? _news;
  Future<void>? _started;

  Future<void> start() => _started ??= () async {
    await _ask({'op': 'init', 'dir': dir});
    _news = _call(jsonEncode({'op': 'events'})).listen(
      _heard,
      onError: (Object e) => _lost(e),
      onDone: () => _lost(const EngineFailure('failed')),
    );
  }();

  Future<Object?> _ask(Map<String, Object?> q) async {
    final String line;
    try {
      line = await _call(jsonEncode(q)).first;
    } on Object {
      throw const EngineFailure('failed');
    }
    final j = object(jsonDecode(line));
    if (!j.containsKey('error')) return j['ok'];
    // The text can hold the address, so only its kind goes on.
    throw EngineFailure(j['error'] == 'offline' ? 'network' : 'failed');
  }

  void _lost(Object e) {
    Log.error('saver: the engine is gone', e);
    for (final j in _jobs.values.toList()) {
      if (!j.done.isCompleted) j.done.completeError(const EngineFailure('failed'));
    }
  }

  void _heard(String line) {
    final j = object(jsonDecode(line));
    final job = _jobs[str(j['id'])];
    if (job == null || job.done.isCompleted) return;
    switch (j['state']) {
      case 'running' || 'merging':
        job.onStep?.call(whole(j['done']), whole(j['total']));
      case 'done':
        job.done.complete((path: str(j['path']), sound: j['sound'] as String?));
      case 'failed':
        job.done.completeError(EngineFailure(str(j['error_kind'])));
      case 'paused' || 'cancelled':
        job.done.completeError(const EngineFailure('stopped'));
    }
  }

  /// Downloads what [pick] says into [folder] and gives the file. The same [id] goes on where it stopped.
  Future<Fetched> fetch(
    String id,
    Pick pick, {
    required String folder,
    required String name,
    void Function(int done, int total)? onStep,
  }) async {
    await start();
    final done = Completer<Fetched>();
    // Whoever stops it may not wait for it.
    done.future.ignore();
    _jobs[id] = (done: done, onStep: onStep);
    try {
      await _ask({
        'op': 'start',
        'spec': {
          'id': id,
          'dir': folder,
          'stem': name,
          'ext': pick.ext,
          'mux': pick.join,
          'parts': [for (final x in pick.parts) x.toJson()],
        },
      });
      return await done.future;
    } finally {
      _jobs.remove(id);
    }
  }

  /// Stops a download. What is there stays for later, unless [forget].
  Future<void> stop(String id, {bool forget = false}) async {
    await start();
    await _ask({'op': forget ? 'cancel' : 'pause', 'id': id});
  }

  Future<PageProbe> probe(String url) async {
    await start();
    return PageProbe(object(await _ask({'op': 'probe', 'url': url})));
  }

  /// The qualities of a stream, best first.
  Future<List<Map<String, Object?>>> variants(String url) async {
    await start();
    return listOf(await _ask({'op': 'variants', 'url': url, 'headers': const []}), object);
  }

  Future<String> js(String script) async {
    await start();
    return str(await _ask({'op': 'js', 'script': script}));
  }

  /// A name every system takes, without its ending.
  Future<String> safeName(String name) async => str(await _ask({'op': 'stem', 'name': name}));

  /// Writes a file that only its owner can read.
  Future<void> private(String path, String text) =>
      _ask({'op': 'private', 'path': path, 'text': text});

  Future<void> dispose() async {
    await _news?.cancel();
    _news = null;
  }
}
