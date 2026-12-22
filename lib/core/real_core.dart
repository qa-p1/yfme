import 'dart:async';
import 'dart:convert';

import '../src/rust/api.dart' as rust;
import 'core_api.dart';
import 'log.dart';

/// The Rust core, over four functions that carry JSON. One core runs in a process; every window that starts one joins it.
class RealCore implements CoreApi {
  RealCore._();

  /// [config] is what the core needs to know about this device: `dir, key, name, kind, locale, zone, own_near`.
  static Future<RealCore> start(Map<String, Object?> config) async {
    final core = RealCore._();
    final ready = Completer<void>();
    core._lines = rust
        .start(config: jsonEncode(config))
        .listen(
          (line) => core._line(line, ready),
          onError: (Object e) {
            Log.error('core: the line broke', e);
            if (!ready.isCompleted) ready.completeError(const AppFailure('unknown'));
          },
        );
    await ready.future;
    return core;
  }

  late final StreamSubscription<String> _lines;
  final _states = StreamController<CoreState>.broadcast();
  final _changed = StreamController<Set<String>>.broadcast();
  final _events = StreamController<CoreEvent>.broadcast();
  CoreState _now = const CoreState();
  Uri _files = Uri();

  void _line(String line, Completer<void> ready) {
    final j = object(jsonDecode(line));
    switch (j['e']) {
      case 'started':
        _files = Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: whole(j['port']),
          pathSegments: [str(j['token'])],
        );
        _now = CoreState.fromJson(object(j['state']));
        _states.add(_now);
        if (!ready.isCompleted) ready.complete();
      case 'failed':
        if (!ready.isCompleted) {
          ready.completeError(AppFailure(str(j['code']), why: str(j['why'])));
        }
      case 'state':
        _now = CoreState.fromJson(object(j['state']));
        _states.add(_now);
      case 'changed':
        _changed.add(listOf(j['ids'], str).toSet());
      case 'lists':
        _changed.add(const {listsChanged});
      case 'event':
        _events.add(CoreEvent.fromJson(object(j['event'])));
      case 'gone':
        _states.add(_now = _now.copyWith(problem: 'gone'));
    }
  }

  Future<Object?> _call(Map<String, Object?> q) async {
    try {
      return jsonDecode(await rust.call(json: jsonEncode(q)));
    } on Object catch (e) {
      throw _failure(e);
    }
  }

  /// The bridge throws the text that Rust gave: `{"code":…,"why":…}`.
  static AppFailure _failure(Object e) {
    try {
      final j = object(jsonDecode(e is String ? e : '$e'));
      return AppFailure(str(j['code']), why: str(j['why']));
    } on Object {
      Log.error('core: an answer that is no answer', e);
      return const AppFailure('unknown');
    }
  }

  @override
  CoreState get now => _now;
  @override
  Stream<CoreState> get states => Stream.multi((c) {
    c.add(_now);
    final s = _states.stream.listen(c.add, onDone: c.close);
    c.onCancel = s.cancel;
  });
  @override
  Stream<Set<String>> get changed => _changed.stream;
  @override
  Stream<CoreEvent> get events => _events.stream;

  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) async => Page.fromJson(
    object(await _call({'q': 'things', 'query': q.toJson(), 'before': ?before, 'limit': limit})),
  );

  @override
  Future<Thing?> thing(String id) async {
    final v = await _call({'q': 'thing', 'id': id});
    return v is Map ? Thing.fromJson(object(v)) : null;
  }

  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) async =>
      Found.fromJson(
        object(await _call({'q': 'find', 'text': text, 'query': q.toJson(), 'limit': limit})),
      );

  @override
  Future<Map<String, Object?>> ask(Ask a) async => object(await _call({'q': 'ask', ...a.toJson()}));

  @override
  Uri file(String root, String name) =>
      _files.replace(pathSegments: [..._files.pathSegments, root, name]);

  @override
  Future<String> drop(Drop d) async => str(await _call({'q': 'drop', 'drop': d.toJson()}));

  @override
  Future<Map<String, Object?>> run(Command c) async {
    final v = await _call({'q': 'run', 'command': c.toJson()});
    return v is Map ? object(v) : {'value': ?v};
  }

  @override
  Future<void> dispose() async {
    await _lines.cancel();
    await _states.close();
    await _changed.close();
    await _events.close();
  }
}
