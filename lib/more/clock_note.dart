import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';

/// Which clock looks wrong, in words, or null when all go the same. Five minutes are nothing to speak of.
///
/// [Device.clock] is how many milliseconds a device is ahead of this one. With two clocks nobody can say which is right;
/// with more, the one that is alone.
String? sayClocks(Iterable<Device> devices, {String? only}) {
  const most = 5 * 60 * 1000;
  final all = [...devices.where((d) => d.connected)];
  final off = [...all.where((d) => d.clock.abs() > most)];
  if (off.isEmpty) return null;
  final ahead = off.map((d) => d.clock).toList()..sort();
  if (off.length > 1 && off.length == all.length && ahead.last - ahead.first <= most) {
    return 'The clock of this device looks wrong. The others agree with each other, and it is '
        '${_long(ahead.first)} ${ahead.first > 0 ? 'behind' : 'ahead'}.';
  }
  final d = off.where((d) => only == null || d.id == only).firstOrNull;
  if (d == null) return null;
  final how = '${_long(d.clock)} ${d.clock > 0 ? 'ahead' : 'behind'}';
  return off.length < all.length
      ? 'The clock of ${d.name} looks wrong. It is $how.'
      : 'The clock of ${d.name} is $how of this one. Look which of them is right.';
}

String _long(int ms) {
  final m = (ms.abs() / 60000).round();
  String many(int n, String what) => n == 1 ? '1 $what' : '$n ${what}s';
  if (m < 120) return many(m, 'minute');
  if (m < 48 * 60) return many((m / 60).round(), 'hour');
  return many((m / 1440).round(), 'day');
}

/// Shows it on Devices, and on the page of one device.
class ClockNote extends StatelessWidget {
  const ClockNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      color: p.warnSoft,
      child: Row(
        spacing: YfSpace.m,
        children: [
          Icon(Ph.clock, size: 20, color: p.warn),
          Expanded(
            child: Text(text, style: YfType.caption.copyWith(color: p.ink)),
          ),
        ],
      ),
    );
  }
}
