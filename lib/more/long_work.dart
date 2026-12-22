import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';

/// Something that takes minutes, and what came of it. It goes on when its page is left, and is there on coming back.
class LongWork {
  const LongWork({this.busy = false, this.part, this.result, this.problem, this.stopped = false});

  final bool busy;

  /// 0 to 1, or null while nobody knows.
  final double? part;
  final Map<String, Object?>? result;
  final AppFailure? problem;

  /// The person stopped it. What was done until then is in [result].
  final bool stopped;
}

/// `bringing`, `taking_out` and `restoring`, as the core names them in its events. The core does one at a time.
final longWorkProvider = NotifierProvider.family<LongWorks, LongWork, String>(LongWorks.new);

class LongWorks extends Notifier<LongWork> {
  LongWorks(this.what);
  final String what;

  @override
  LongWork build() {
    final events = ref.watch(coreProvider).events.listen((e) {
      if (e is LongStep && e.what == what && state.busy) {
        state = LongWork(busy: true, part: e.of == 0 ? null : e.part);
      }
    });
    ref.onDispose(() => events.cancel().ignore());
    return const LongWork();
  }

  bool _stopped = false;

  Future<void> start(Command c, {Future<void> Function()? after}) async {
    if (state.busy) return;
    _stopped = false;
    state = const LongWork(busy: true);
    try {
      final r = await ref.read(coreProvider).run(c);
      if (ref.mounted) state = LongWork(result: r, stopped: _stopped);
    } on Object catch (e) {
      final f = failureOf(e);
      if (ref.mounted) state = _stopped ? const LongWork(stopped: true) : LongWork(problem: f);
    } finally {
      await after?.call();
    }
  }

  Future<void> stop() async {
    _stopped = true;
    await ref.read(coreProvider).run(const StopLong());
  }

  /// The person has seen what came of it.
  void clear() => state.busy ? null : state = const LongWork();
}
