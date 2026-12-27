import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';

const _gb = 1024 * 1024 * 1024;

/// What a device keeps by itself, in words: the bold line and the one below.
(String, String) keepText(Keep k) => switch (k.mode) {
  KeepMode.small => (
    'Anything up to ${sizeText(k.upTo)} is copied here.',
    k.upTo > 50 * 1024 * 1024
        ? 'Bigger things open when you tap them. It leaves 5 GB of the disk free.'
        : 'Bigger things show in the chat and open when you tap them.',
  ),
  KeepMode.recent => (
    'The last 30 days, plus what you pin.',
    'Older things show and open when you tap them.',
  ),
  KeepMode.all => (
    'A full copy, like the Home device.',
    k.auto
        ? 'Everything opens at once, also offline. Big files stop coming by themselves when less than 5 GB are free.'
        : 'Everything opens at once, also offline.',
  ),
};

/// How much space a device may use, and for another device also what it keeps.
Future<void> showSpace(BuildContext context, String device) =>
    showYfSheet<void>(context, builder: (_) => SpaceSheet(device: device));

class SpaceSheet extends ConsumerWidget {
  const SpaceSheet({super.key, required this.device});
  final String device;

  static const _limits = [5, 10, 20, 50, 100, 250, 500, 1024, 2048];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final d = ref.now((s) => s.device(device));
    final mine = ref.now((s) => s.me.id == device);
    if (d == null) return const SizedBox.shrink();
    final k = d.keep;
    void keep(Keep k) => ref.run(SetKeep(d.id, k));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          mine ? 'Space yfme may use here' : 'Space on ${d.name}',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Text(
          'When it is full, new files stay on your other devices and open when you tap them. Nothing is '
          'removed.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfChips<int>(
          inCard: true,
          choices: [
            const YfChoice(0, 'No limit'),
            for (final g in {..._limits, if (k.limit > 0) k.limit ~/ _gb}.toList()..sort())
              if (g > 0) YfChoice(g * _gb, sizeText(g * _gb)),
          ],
          value: k.limit,
          onChanged: (v) => keep(k.copyWith(limit: v)),
        ),
        if (!mine) ...[
          const YfSection('Keep on it'),
          YfSegmented(
            values: KeepMode.values,
            labels: const ['By size', 'Recent', 'All'],
            value: k.mode,
            onChanged: (m) => keep(k.copyWith(mode: m)),
          ),
          Text(
            keepText(k).$1.replaceAll('copied here', 'copied there'),
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
        ],
      ],
    );
  }
}
