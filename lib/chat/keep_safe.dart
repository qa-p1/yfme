import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/say.dart';

/// What the chat says about the safety of what is in it. Each of them once.
enum _Safety { oneCopy, oldBackup }

/// With one device and no backup there is one copy. After a week yfme says so, once. The device that makes the backups says
/// it when the last one is older than two weeks, once for that backup.
class KeepSafe extends ConsumerStatefulWidget {
  const KeepSafe({super.key, required this.edge});
  final EdgeInsets edge;

  /// Kept on this device: since when it is alone, that it was said, and for which backup it was said.
  static const since = 'alone_since';
  static const told = 'alone_told';
  static const backupTold = 'backup_told';

  static const week = 7;
  static const twoWeeks = 14;

  @override
  ConsumerState<KeepSafe> createState() => _KeepSafeState();
}

class _KeepSafeState extends ConsumerState<KeepSafe> {
  /// Counts from the first thing on this device alone. What was brought in is older than that and says nothing.
  void _count(bool alone, DateTime? since) {
    if (alone == (since != null)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.run(Setting(KeepSafe.since, alone ? Clock.now().millisecondsSinceEpoch : null)).ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final (alone, since, told, backup, backupTold) = ref.now(
      (s) => (
        s.devices.isEmpty && s.counts.things > 0 && s.settings['backup_seen'] == null,
        momentOr(s.settings[KeepSafe.since]),
        s.on(KeepSafe.told),
        momentOr(s.settings['backup_seen']),
        momentOr(s.settings[KeepSafe.backupTold]),
      ),
    );
    _count(alone, since);
    final what = alone
        ? (!told && since != null && daysAgo(since) >= KeepSafe.week ? _Safety.oneCopy : null)
        // Only this device knows where its disk is, so it is asked, and only when there is something to say.
        : backup != null &&
              backup != backupTold &&
              daysAgo(backup) >= KeepSafe.twoWeeks &&
              str(ref.watch(askProvider(const Ask('backup'))).value?['folder']).isNotEmpty
        ? _Safety.oldBackup
        : null;
    if (what == null) return const SizedBox.shrink();
    void said() => ref.run(switch (what) {
      _Safety.oneCopy => const Setting(KeepSafe.told, true),
      _Safety.oldBackup => Setting(KeepSafe.backupTold, backup!.millisecondsSinceEpoch),
    }).ignore();
    final p = context.yf;
    return Padding(
      padding: widget.edge.copyWith(top: YfSpace.m),
      child: YfCard(
        padding: const EdgeInsets.fromLTRB(YfSpace.l, YfSpace.s, YfSpace.s, YfSpace.s),
        child: Row(
          spacing: YfSpace.s,
          children: [
            Icon(Ph.floppyDisk, size: 20, color: p.accentText),
            Expanded(
              child: Text(switch (what) {
                _Safety.oneCopy =>
                  'All of this is on one device only. A backup or a second device keeps it safe.',
                _Safety.oldBackup => 'The last backup is from ${daysAgo(backup!)} days ago.',
              }, style: YfType.caption.copyWith(color: p.ink)),
            ),
            YfQuietButton(
              label: 'Back up',
              expand: false,
              onTap: () {
                said();
                context.push('/backup').ignore();
              },
            ),
            // Else a screen reader takes it and the words beside it for one.
            Semantics(
              container: true,
              child: YfIconButton(icon: Ph.x, label: 'I know', onTap: said),
            ),
          ],
        ),
      ),
    );
  }
}
