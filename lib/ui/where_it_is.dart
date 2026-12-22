import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'kind.dart';
import 'say.dart';

/// Every device, and how much of a thing it has. It takes the answer to `Ask('where', {'thing': id})`.
class WhereItIs extends StatelessWidget {
  const WhereItIs({
    super.key,
    required this.where,
    required this.devices,
    this.transfers = const [],
    this.onGet,
    this.onSend,
  });

  final Map<String, Object?> where;

  /// This device first, then the others.
  final List<Device> devices;

  /// What is on its way of this thing.
  final List<Transfer> transfers;

  /// Brings it to this device.
  final VoidCallback? onGet;

  /// Sends it to another one.
  final ValueChanged<Device>? onSend;

  @override
  Widget build(BuildContext context) {
    final rows = listOf(where['devices'], object);
    // The one it came from first, then who has the most of it.
    final sorted = rows.toList()
      ..sort((a, b) {
        final n = (yes(b['original']) ? 1 : 0) - (yes(a['original']) ? 1 : 0);
        return n != 0 ? n : real(b['part']).compareTo(real(a['part']));
      });
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.m),
      child: Column(
        spacing: YfSpace.s,
        children: [
          for (final r in sorted)
            if (devices.where((d) => d.id == r['device']).firstOrNull case final d?)
              _Device(
                device: d,
                row: r,
                me: d.id == devices.first.id,
                files: rows.any((x) => x['on'] != null),
                transfer: transfers
                    .where((t) => (t.to ?? devices.first.id) == d.id)
                    .where((t) => t.state != TransferState.done)
                    .firstOrNull,
                onGet: onGet,
                onSend: onSend,
              ),
        ],
      ),
    );
  }
}

class _Device extends StatelessWidget {
  const _Device({
    required this.device,
    required this.row,
    required this.me,
    required this.files,
    this.transfer,
    this.onGet,
    this.onSend,
  });

  final Device device;
  final Map<String, Object?> row;
  final bool me;
  final bool files;
  final Transfer? transfer;
  final VoidCallback? onGet;
  final ValueChanged<Device>? onSend;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final part = real(row['part']);
    final on = object(row['on']);
    final all = part >= 1;
    final t = transfer;
    final n = whole(on['files']);
    final text = switch (t?.state) {
      TransferState.moving when t!.left != null => 'Arriving, ${sayLeft(t.left!)} left',
      TransferState.moving => 'Arriving',
      TransferState.paused => 'Paused',
      TransferState.waiting => 'Waiting to arrive',
      _ when all => yes(row['original']) && files ? 'All of it, original' : 'All of it',
      _ when part > 0 => '${sayCount(n, 'file')}, ${sayBytes(whole(on['bytes']))}',
      _ => 'Only shows it',
    };
    final Widget end;
    if (all) {
      end = Icon(PhFill.checkCircle, size: 22, color: p.accent, semanticLabel: 'All of it');
    } else if (t != null || part > 0) {
      end = _Pill(t != null ? sayPart(part) : 'Part');
    } else if (me && onGet != null) {
      end = _button(context, 'Get', Ph.arrowDown, onGet!);
    } else if (!me && onSend != null) {
      end = _button(context, 'Send', Ph.paperPlaneTilt, () => onSend!(device));
    } else {
      end = const SizedBox.shrink();
    }
    return Material(
      color: p.raised,
      borderRadius: BorderRadius.circular(YfRadii.quiet),
      clipBehavior: Clip.antiAlias,
      child: YfTide(
        // A sliver shows that there is some of it.
        fraction: part == 0 ? 0 : part.clamp(.04, 1).toDouble(),
        active: t?.state == TransferState.moving,
        child: Padding(
          padding: const EdgeInsets.all(YfSpace.m),
          child: Row(
            spacing: YfSpace.m,
            children: [
              YfBadge(iconOfDevice(device.kind, home: device.home), color: p.surface),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(device.name, style: YfType.strong.copyWith(color: p.ink)),
                    Text(text, style: YfType.caption.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
              end,
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, String label, IconData icon, VoidCallback onTap) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.quiet,
      color: p.surface,
      label: me ? 'Get it here' : 'Send it to ${device.name}',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: YfSize.quiet),
          padding: const EdgeInsets.symmetric(horizontal: YfSpace.l, vertical: YfSpace.s),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: YfSpace.s,
            children: [
              Icon(icon, size: 18, color: p.ink),
              Text(label, style: YfType.strong.copyWith(color: p.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: YfSpace.xs),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(YfRadii.pill),
      ),
      child: Text(text, style: YfType.small.copyWith(color: p.accentText)),
    );
  }
}
