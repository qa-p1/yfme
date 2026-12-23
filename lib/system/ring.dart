import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'notify.dart';

/// Lets the system ask once, with the first reminder, when it is clear what for. Remember says so when the answer was no.
/// [explain] says in one sentence why, and gives whether the person goes on.
Future<void> askToRing(WidgetRef ref, {required Future<bool> Function() explain}) async {
  final notify = ref.read(notifyProvider);
  if (notify == null) return;
  final core = ref.read(coreProvider);
  try {
    if (await notify.bell.right() == BellRight.none &&
        !core.now.on('bell_asked') &&
        ref.context.mounted) {
      final go = await explain();
      await core.run(const Setting('bell_asked', true));
      if (go) await notify.bell.right(ask: true);
    }
  } on Object catch (e) {
    Log.error('remind: asking for notifications', e);
  }
  if (!ref.context.mounted) return;
  ref.invalidate(bellRightProvider);
  notify.again();
}
