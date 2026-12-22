import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/unlock.dart';
import '../ui/pin_entry.dart';

/// Hiding seals a thing with a key that is there only while yfme is unlocked. Asks for a fingerprint, a face or the PIN
/// when it is not. True when things can be hidden now.
Future<bool> askUnlock(BuildContext context, WidgetRef ref) async {
  if (ref.read(coreProvider).now.lock.open) return true;
  if (await ref.read(lockerProvider.notifier).bySystem('Unlock to hide things')) return true;
  if (!context.mounted) return false;
  return await showYfSheet<bool>(context, builder: (_) => const _PinSheet()) ?? false;
}

class _PinSheet extends ConsumerWidget {
  const _PinSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Unlock to hide things', style: YfType.heading.copyWith(color: p.ink)),
        Text('Write your yfme PIN.', style: YfType.body.copyWith(color: p.inkSoft)),
        PinEntry(
          wait: ref.now((s) => s.lock.wait),
          onPin: (pin) async {
            final wrong = await ref.read(lockerProvider.notifier).byPin(pin);
            if (wrong == null && context.mounted) Navigator.of(context).pop(true);
            return wrong;
          },
        ),
      ],
    );
  }
}
