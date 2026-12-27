// What a screen reads from the core, kept fresh, and what it tells the core.
//
//     final t = ref.watch(thingProvider(id)).value;
//     final list = ref.watch(pageProvider(const Query(kinds: {'photo'})));
//     final days = ref.watch(askProvider(const Ask('days'))).value;
//     ref.run(const Remove(['id']));      // a failure shows itself
import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import 'core_api.dart';

/// After a restore or an import the core names no things, it says that all changed.
const _all = 'all';

/// The state without waiting for it. Rebuilds only when what [pick] takes from it changes.
extension StateOf on WidgetRef {
  T now<T>(T Function(CoreState s) pick) {
    final core = watch(coreProvider);
    return watch(stateProvider.select((s) => pick(s.value ?? core.now)));
  }
}

/// Reads, and reads again when something changed that [concerns] it. A change during a read is read after it.
Stream<T> _live<T>(
  Ref ref,
  Future<T> Function(CoreApi) read,
  bool Function(Set<String>) concerns, {
  bool Function(CoreEvent)? also,
}) {
  final core = ref.watch(coreProvider);
  final out = StreamController<T>();
  var (busy, stale) = (false, true);
  Future<void> go() async {
    if (busy) return;
    busy = true;
    while (stale && !out.isClosed) {
      stale = false;
      try {
        final x = await read(core);
        if (!out.isClosed) out.add(x);
      } on Object catch (e) {
        if (!out.isClosed) out.addError(failureOf(e), StackTrace.empty);
      }
    }
    busy = false;
  }

  final sub = core.changed.listen((ids) {
    if (!concerns(ids)) return;
    stale = true;
    go().ignore();
  });
  final heard = also == null
      ? null
      : core.events.where(also).listen((_) {
          stale = true;
          go().ignore();
        });
  ref.onDispose(() {
    sub.cancel().ignore();
    heard?.cancel().ignore();
    out.close().ignore();
  });
  go().ignore();
  return out.stream;
}

/// One thing, whole. Null when it is gone, or was hidden and yfme is locked.
final thingProvider = StreamProvider.autoDispose.family<Thing?, String>(
  (ref, id) => _live(
    ref,
    (core) => core.thing(id).catchError((Object _) => null, test: _isLocked),
    (ids) => ids.contains(id) || ids.contains(_all) || ids.contains(listsChanged),
  ),
  retry: _never,
);

/// Questions whose answer hangs on nothing but their words.
const _fixed = {'when', 'sum', 'facts', 'code', 'warranty', 'compare', 'languages', 'check_words'};

/// An answer of the core, asked again after every change. The one before stays until the new one is there.
final askProvider = StreamProvider.autoDispose.family<Map<String, Object?>, Ask>((ref, ask) {
  final thing = ask.args['thing'];
  return _live(
    ref,
    (core) => core.ask(ask),
    (ids) =>
        !_fixed.contains(ask.name) &&
        (thing == null || ids.contains(thing) || ids.contains(_all) || ids.contains(listsChanged)),
    // The first sum with two currencies waits for the rates of the day.
    also: ask.name == 'sum' ? (e) => e is RatesCame : null,
  );
}, retry: _never);

typedef Search = ({String text, Query q});

/// What a search finds. Reads again when things change.
final findProvider = StreamProvider.autoDispose.family<Found, Search>(
  (ref, s) => _live(ref, (core) => core.find(s.text, q: s.q), (_) => true),
  retry: _never,
);

bool _isLocked(Object e) => failureOf(e).code == 'locked';

Duration? _never(int count, Object error) => null;

/// A list as far as it is read.
@immutable
class Paged {
  const Paged({
    this.things = const [],
    this.ready = false,
    this.loading = false,
    this.end = false,
    this.problem,
  });

  final List<Thing> things;

  /// False until the first page is here: show nothing yet, not "empty".
  final bool ready;

  /// More was asked for and is on its way.
  final bool loading;

  /// There is nothing further back.
  final bool end;
  final AppFailure? problem;

  bool get isEmpty => ready && things.isEmpty;
}

/// The things of a query, page by page. New ones come in at their place and nothing is read twice.
final pageProvider = NotifierProvider.autoDispose.family<PageOf, Paged, Query>(PageOf.new);

class PageOf extends Notifier<Paged> {
  PageOf(this.query);

  static const size = 60;

  /// The most the core gives at once.
  static const _most = 500;

  final Query query;
  late CoreApi _core;
  String? _before;
  bool _busy = false;
  bool _stale = false;
  bool _more = false;

  @override
  Paged build() {
    _core = ref.watch(coreProvider);
    final sub = _core.changed.listen((_) => again());
    ref.onDispose(() => sub.cancel().ignore());
    _stale = true;
    scheduleMicrotask(_go);
    return const Paged();
  }

  /// Reads the next page. Call it when the end of the list comes near; calling it often does no harm.
  Future<void> more() async {
    if (!state.ready || state.end || state.loading) return;
    _more = true;
    state = Paged(things: state.things, ready: true, loading: true);
    await _go();
  }

  /// Reads everything again that is on the screen, as after "Try again".
  Future<void> again() async {
    _stale = true;
    await _go();
  }

  Future<void> _go() async {
    if (_busy || !ref.mounted) return;
    _busy = true;
    try {
      while (_stale || _more) {
        if (_stale) {
          _stale = false;
          final (list, before) = await _read(max(state.things.length, size));
          if (!ref.mounted) return;
          _before = before;
          state = Paged(things: list, ready: true, end: before == null, loading: _more);
        } else {
          _more = false;
          final p = await _core.things(query, before: _before, limit: size);
          if (!ref.mounted) return;
          _before = p.before;
          final have = {for (final t in state.things) t.id};
          state = Paged(
            things: [
              ...state.things,
              for (final t in p.things)
                if (!have.contains(t.id)) t,
            ],
            ready: true,
            end: p.before == null,
          );
        }
      }
    } on Object catch (e) {
      _stale = _more = false;
      if (!ref.mounted) return;
      // Hidden things go from the screen the moment yfme locks.
      state = Paged(things: _isLocked(e) ? [] : state.things, ready: true, problem: failureOf(e));
    } finally {
      _busy = false;
    }
  }

  Future<(List<Thing>, String?)> _read(int count) async {
    final out = <Thing>[];
    String? before;
    do {
      final p = await _core.things(query, before: before, limit: min(_most, count - out.length));
      out.addAll(p.things);
      before = p.before;
    } while (before != null && out.length < count);
    return (out, before);
  }
}

/// Tells the core to do something. A failure shows itself as a toast with the button that helps, and gives null.
extension Acts on WidgetRef {
  Future<Map<String, Object?>?> run(Command c) => _act(context, read(coreProvider).run(c));

  /// Gives the new thing's id.
  Future<String?> drop(Drop d) => _act(context, read(coreProvider).drop(d));
}

Future<T?> _act<T extends Object>(BuildContext context, Future<T> work) async {
  try {
    return await work;
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
    return null;
  }
}

/// Lets an old thing go that was brought back. It waits in the Recycle bin like all others.
Future<void> letGoOld(BuildContext context, WidgetRef ref, Thing t) async {
  if (await ref.run(Remove([t.id])) == null || !context.mounted) return;
  showYfToast(
    context,
    'It is gone. History has it for 30 days.',
    action: 'Bring back',
    onAction: () => ref.run(BringBack([t.id])).ignore(),
  );
}

/// Says what went wrong and, where there is one, offers the way out.
void showFailure(BuildContext context, Object error) {
  final f = failureOf(error);
  final router = GoRouter.maybeOf(context);
  final route = f.fixRoute;
  showYfToast(
    context,
    f.text,
    action: router == null ? null : f.fix,
    onAction: route == null ? null : () => router?.push(route),
  );
}
