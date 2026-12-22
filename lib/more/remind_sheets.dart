import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/places.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../ui/when_text.dart';

/// How often it comes back.
class EverySheet extends StatelessWidget {
  const EverySheet({super.key, required this.value});
  final String? value;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Again', style: YfType.heading.copyWith(color: p.ink)),
        YfChips<String>(
          inCard: true,
          choices: [
            const YfChoice('', 'Never'),
            for (final e in repeats) YfChoice(e, everyText(e)),
          ],
          value: value ?? '',
          onChanged: (v) => Navigator.of(context).pop((every: v.isEmpty ? null : v)),
        ),
      ],
    );
  }
}

/// Which devices may ring at all.
class RingsSheet extends ConsumerWidget {
  const RingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final s = ref.now((s) => s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Rings on', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'The device you are using rings first. If nobody answers, the others ring a minute later. Done on '
          'one is done on all.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        for (final d in s.all)
          YfSwitchRow(
            icon: iconOfDevice(d.kind, home: d.home),
            title: d.id == s.me.id ? 'This ${thisIs(d)}' : d.name,
            value: d.takes('rings'),
            onChanged: (v) => ref.run(Wants(d.id, 'rings', v)),
          ),
      ],
    );
  }
}

/// Says what a reminder at a place cannot do yet, and where to allow it.
class PlaceRightSheet extends StatelessWidget {
  const PlaceRightSheet({super.key, required this.right, required this.open});
  final PlaceRight right;
  final Future<void> Function() open;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          right == PlaceRight.never
              ? 'This phone will not ring there'
              : 'It rings only while yfme is open',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Text(
          'To ring at a place, yfme has to know where this phone is, also while it is closed. Allow the '
          'position “always” in the settings. It stays on this phone.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfPrimaryButton(
          label: 'Open the settings',
          icon: Ph.gearSix,
          onTap: () {
            open().ignore();
            Navigator.of(context).pop();
          },
        ),
        YfQuietButton(label: 'Leave it like this', onTap: () => Navigator.of(context).pop()),
      ],
    );
  }
}
