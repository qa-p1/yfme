import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../system/notify.dart';
import '../ui/button_row.dart';

/// Says so when reminders cannot ring here, or only roughly in time, with the button that changes it.
class BellCard extends ConsumerWidget {
  const BellCard({super.key});

  /// Whether there is something to say.
  static bool has(WidgetRef ref) =>
      (ref.watch(bellRightProvider).value ?? BellRight.exact) != BellRight.exact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final none = ref.watch(bellRightProvider).value == BellRight.none;
    return YfCard(
      child: ButtonRow(
        icon: none ? Ph.bellSlash : Ph.clock,
        title: none ? 'Reminders cannot ring here' : 'Reminders may ring some minutes late',
        detail: none
            ? 'This device does not let yfme show notifications'
            : 'Android waits to save power. With exact times they ring to the minute.',
        button: YfQuietButton(label: 'Allow', expand: false, onTap: () => _allow(context, ref)),
      ),
    );
  }

  Future<void> _allow(BuildContext context, WidgetRef ref) async {
    final notify = ref.read(notifyProvider);
    if (notify == null) return;
    final was = ref.read(bellRightProvider).value;
    try {
      // Who said no before is not asked again by the system, only in its settings.
      if (await notify.bell.right(ask: true) == was) await notify.bell.openSettings();
      await notify.plan();
    } on Object catch (e) {
      if (context.mounted) showFailure(context, e);
    }
    if (context.mounted) ref.invalidate(bellRightProvider);
  }
}
