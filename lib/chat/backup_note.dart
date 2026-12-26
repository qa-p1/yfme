import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// What the core says about copies: that there is only one of everything, that the copy on the phone stopped, that a chat from
/// before is here, or that the last backup is old. It stays until the person took note of it.
class BackupNote extends ConsumerWidget {
  const BackupNote({super.key, required this.edge});
  final EdgeInsets edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.now((s) => s.settings['note']);
    final text = switch (note) {
      'one_copy' => 'Everything here is on this device only. Add a second device or make a backup, so that nothing can be lost.',
      'one_phone' => 'Your chat and its copy are both on this phone. Add a computer or make a backup, in case the phone gets lost.',
      'copy_stands' => 'The copy of your chat on this phone does not go on. Tap to see why.',
      'old_chat' => 'A chat of yours from before is on this phone. Tap to bring it back.',
      'old_backup' => 'Your last backup is more than two weeks old.',
      _ => null,
    };
    if (text == null) return const SizedBox.shrink();
    final p = context.yf;
    void seen() => ref.run(const Setting('note', null)).ignore();
    return Padding(
      padding: edge.copyWith(top: YfSpace.m),
      child: YfCard(
        color: p.accentSoft,
        padding: const EdgeInsets.only(left: YfSpace.l),
        onTap: () {
          seen();
          context.push(note == 'old_chat' ? '/backup?tab=restore' : '/backup').ignore();
        },
        child: Row(
          spacing: YfSpace.m,
          children: [
            Icon(Ph.hardDrive, size: 20, color: p.accentText),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: YfSpace.s),
                child: Text(text, style: YfType.caption.copyWith(color: p.ink)),
              ),
            ),
            YfIconButton(icon: Ph.x, label: 'Got it', onTap: seen),
          ],
        ),
      ),
    );
  }
}
