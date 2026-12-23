import 'dart:async';

import 'package:yfme/core/core_api.dart';

import 'fixtures.dart';

/// A core that answers what a real one answered once: the files in `test/fixtures/real`, written by
/// `rust/core/tests/answers.rs`. It does nothing when it is told to.
class SavedCore implements CoreApi {
  SavedCore({String state = 'state', this.empty = false}) : now = CoreState.fromJson(saved[state]!);

  static final saved = fixtures('real');
  static Thing thingOf(String name) => Thing.fromJson(object(saved['thing']![name]));

  /// Lists without anything in them, for pages that show something else then.
  final bool empty;

  @override
  final CoreState now;
  final asked = <String>{};

  /// Questions that nobody saved an answer to.
  final missing = <String>{};
  final told = <Command>[];

  @override
  Stream<CoreState> get states => Stream.multi((c) => c.add(now));
  @override
  Stream<Set<String>> get changed => const Stream.empty();
  @override
  Stream<CoreEvent> get events => const Stream.empty();

  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) async {
    if (empty) return const Page();
    final all = Page.fromJson(
      saved[q.hidden
          ? 'things_hidden'
          : q.removed
          ? 'things_removed'
          : 'things']!,
    );
    return Page(
      things: [
        for (final t in all.things)
          if ((q.kinds.isEmpty ? q.clips || t.kind != 'clip' : q.kinds.contains(t.kind)) &&
              (q.fact == null || t.fact(q.fact!) != null) &&
              (q.collection == null || t.collections.contains(q.collection)))
            t,
      ],
    );
  }

  @override
  Future<Thing?> thing(String id) async {
    final all = saved['thing']!;
    return all[id] == null ? null : Thing.fromJson(object(all[id]));
  }

  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) async =>
      Found.fromJson(saved['find']!);

  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    asked.add(a.name);
    final got = saved[a.name];
    if (got == null) {
      missing.add(a.name);
      throw const AppFailure('not_supported', why: 'question');
    }
    return got;
  }

  @override
  Uri file(String root, String name) => Uri(scheme: 'fake', pathSegments: [root, name]);
  @override
  Future<String> drop(Drop d) async => 'text';
  @override
  Future<Map<String, Object?>> run(Command c) async {
    told.add(c);
    return const {};
  }

  @override
  Future<void> dispose() async {}
}
