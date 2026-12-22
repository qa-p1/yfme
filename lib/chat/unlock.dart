import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/try_pin.dart';
import '../ui/pin_sheet.dart';

/// Hiding seals a thing with a key that is there only while yfme is unlocked. Asks for the PIN when it is not. True when
/// things can be hidden now.
Future<bool> askUnlock(BuildContext context, WidgetRef ref) async {
  final core = ref.read(coreProvider);
  if (core.now.lock.open) return true;
  return await showYfSheet<bool>(
        context,
        builder: (_) => PinSheet(title: 'Unlock to hide things', open: (pin) => tryPin(core, pin)),
      ) ??
      false;
}
