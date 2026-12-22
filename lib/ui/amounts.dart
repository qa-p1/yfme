import '../core/models.dart';
import 'say.dart';

// Sizes to one decimal and parts that add up, for the pages where a number is what it is about. The rest is in `say.dart`.

const _units = ['B', 'KB', 'MB', 'GB', 'TB'];

int _unitOf(int bytes) {
  var (n, u) = (bytes.toDouble(), 0);
  while (n >= 999.5 && u < 4) {
    n /= 1024;
    u++;
  }
  return u;
}

String _short(double v) {
  final s = v >= 99.95 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// `17.2 GB`, `48 GB`, `640 MB`. With [like] in the unit of that size, so that a list reads as one.
String sizeText(int bytes, {int? like}) {
  final u = _unitOf(like ?? bytes);
  final v = bytes / (1 << (10 * u));
  return u == 0 ? '$bytes B' : '${_short(v)} ${_units[u]}';
}

/// The parts of a whole in its unit, rounded so that what stands there adds up to what [sizeText] says of the whole.
List<String> partsText(List<int> parts) {
  final all = parts.fold(0, (n, x) => n + x);
  final u = _unitOf(all);
  if (u == 0) return [for (final x in parts) '$x B'];
  final per = 1 << (10 * u);
  final step = all / per >= 99.95 ? 1.0 : .1;
  final exact = [for (final x in parts) x / per / step];
  final down = [for (final x in exact) x.floor()];
  var left = (all / per / step).round() - down.fold(0, (n, x) => n + x);
  final order = [for (var i = 0; i < parts.length; i++) i]
    ..sort((a, b) => (exact[b] - down[b]).compareTo(exact[a] - down[a]));
  for (final i in order) {
    if (left-- <= 0) break;
    down[i]++;
  }
  return [for (final n in down) '${step == 1 ? n : (n / 10).toStringAsFixed(1)} ${_units[u]}'];
}

/// `iPad`, `iPad and Desk PC`, `iPad, Desk PC and Home server`
String listText(List<String> names) => names.length < 2
    ? names.join()
    : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// How long ago it was: `now`, `5 minutes ago`, `2 hours ago`, `yesterday`, `9 days ago`, `on 4 March`.
String agoText(DateTime at) {
  final now = Clock.now();
  final d = now.difference(at);
  if (d.inSeconds < 60) return 'now';
  if (d.inMinutes < 60) return d.inMinutes == 1 ? '1 minute ago' : '${d.inMinutes} minutes ago';
  if (d.inHours < 24 && at.day == now.day || d.inHours < 6) {
    return d.inHours == 1 ? '1 hour ago' : '${d.inHours} hours ago';
  }
  final days = daysAgo(at);
  if (days == 1) return 'yesterday';
  return days < 30 ? '$days days ago' : 'on ${sayDate(at)}';
}

String kindName(DeviceKind kind) => switch (kind) {
  DeviceKind.android => 'Android',
  DeviceKind.iphone => 'iPhone',
  DeviceKind.ipad => 'iPad',
  DeviceKind.windows => 'Windows',
  DeviceKind.macos => 'macOS',
  DeviceKind.linux => 'Linux',
};

/// What the device in the person's hand is called on its own screen: `phone`, `iPad`, `computer`.
String thisIs(Device me) => me.phone
    ? 'phone'
    : me.kind == DeviceKind.ipad
    ? 'iPad'
    : 'computer';
