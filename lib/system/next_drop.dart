import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// What was chosen on Drop for the thing that is dropped next, by whatever way: which device, hidden, gone after a day.
@immutable
class NextDrop {
  const NextDrop({this.to, this.hide = false, this.day = false, this.lockAgain = false});

  /// Null is all devices.
  final String? to;
  final bool hide;
  final bool day;

  /// yfme was unlocked only for this.
  final bool lockAgain;

  bool get isPlain => to == null && !hide && !day;

  Drop on(Drop d) => isPlain
      ? d
      : d.copyWith(
          to: to ?? d.to,
          hidden: hide || d.hidden,
          until: day ? const Duration(days: 1) : d.until,
        );

  @override
  bool operator ==(Object other) =>
      other is NextDrop &&
      other.to == to &&
      other.hide == hide &&
      other.day == day &&
      other.lockAgain == lockAgain;
  @override
  int get hashCode => Object.hash(to, hide, day, lockAgain);
}

final nextDropProvider = NotifierProvider<NextDrops, NextDrop>(NextDrops.new);

class NextDrops extends Notifier<NextDrop> {
  @override
  NextDrop build() => const NextDrop();

  void to(String? device) =>
      state = NextDrop(to: device, hide: state.hide, day: state.day, lockAgain: state.lockAgain);

  void hide(bool on, {bool lockAgain = false}) =>
      state = NextDrop(to: state.to, hide: on, day: state.day, lockAgain: lockAgain);

  void day(bool on) =>
      state = NextDrop(to: state.to, hide: state.hide, day: on, lockAgain: state.lockAgain);

  /// Back to how things are dropped by themselves.
  void clear() {
    if (state.lockAgain) ref.read(coreProvider).run(const LockNow()).ignore();
    state = const NextDrop();
  }
}

extension DropsNext on WidgetRef {
  /// Drops a new thing the way that was chosen for it. Gives its id, or null after it said what went wrong.
  Future<String?> dropNext(Drop d) async {
    final next = read(nextDropProvider);
    // Without the key it could not be sealed, and would stand open in the chat.
    if (next.hide && !read(coreProvider).now.lock.open) {
      showFailure(context, const AppFailure('locked'));
      return null;
    }
    final id = await drop(next.on(d));
    if (id != null && !next.isPlain) read(nextDropProvider.notifier).clear();
    return id;
  }
}
