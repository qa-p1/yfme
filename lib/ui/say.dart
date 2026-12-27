import '../core/models.dart';

// How yfme writes numbers, sizes, lengths, times and days. The same words on every page.

/// `2.1 MB`, `48 GB`, `84 KB`.
String sayBytes(int bytes) {
  const units = ['bytes', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var (v, i) = (bytes.toDouble(), 0);
  while (v >= 999.5 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final short = i > 0 && v < 9.95 ? v.toStringAsFixed(1).replaceFirst('.0', '') : '${v.round()}';
  return '$short ${units[i]}';
}

/// `0:42`, `6:40`, `1:02:03`.
String sayLength(int ms) {
  final s = ms < 0 ? 0 : (ms / 1000).round();
  final (h, m, r) = (s ~/ 3600, s ~/ 60 % 60, _two(s % 60));
  return h > 0 ? '$h:${_two(m)}:$r' : '$m:$r';
}

/// `62%`. Never 100% before all of it is there.
String sayPart(double part) => '${part >= 1 ? 100 : (part * 100).round().clamp(0, 99)}%';

/// `4,218`.
String sayNumber(int n) =>
    '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m.group(1)},');

/// `1 photo`, `2,907 photos`.
String sayCount(int n, String one, [String? many]) =>
    '${sayNumber(n)} ${n == 1 ? one : many ?? '${one}s'}';

/// `9:12`, `18:02`.
String sayTime(DateTime t) => '${t.hour}:${_two(t.minute)}';

/// `12 March`, and the year when it is another one than now.
String sayDate(DateTime t, {bool? year}) =>
    '${t.day} ${monthNames[t.month - 1]}${year ?? t.year != Clock.now().year ? ' ${t.year}' : ''}';

/// The day above a part of the chat: `Today`, `Yesterday`, `Tuesday, 31 March`, `2 April 2024`.
String sayDay(DateTime t) => switch (daysAgo(t)) {
  0 => 'Today',
  1 => 'Yesterday',
  _ => t.year == Clock.now().year ? '${dayNames[t.weekday - 1]}, ${sayDate(t)}' : sayDate(t),
};

/// A day that was, inside a line: `today`, `yesterday`, `Monday`, `2 March`.
String sayAgo(DateTime t) => switch (daysAgo(t)) {
  0 => 'today',
  1 => 'yesterday',
  > 1 && < 7 => dayNames[t.weekday - 1],
  _ => sayDate(t),
};

/// A moment that comes: `Today, 18:00`, `Friday, 9:30`, `12 February 2028, 9:00`.
String sayWhen(DateTime t) => switch (-daysAgo(t)) {
  0 => 'Today, ${sayTime(t)}',
  > 0 && < 7 => '${dayNames[t.weekday - 1]}, ${sayTime(t)}',
  _ => '${sayDate(t)}, ${sayTime(t)}',
};

/// How long something takes: `under a minute`, `31 minutes`, `2 hours`, `3 days`.
String sayLeft(Duration d) => switch (d.inSeconds) {
  < 60 => 'under a minute',
  < 5400 => sayCount((d.inSeconds / 60).round(), 'minute'),
  < 129600 => sayCount((d.inMinutes / 60).round(), 'hour'),
  _ => sayCount((d.inHours / 24).round(), 'day'),
};

/// Whole days from [t] to today. Below 0 for a day that comes.
int daysAgo(DateTime t) {
  final now = Clock.now();
  // In UTC every day is 24 hours long, also when the clocks change.
  return DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
}

const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _two(int n) => '$n'.padLeft(2, '0');

/// How a phone's own backup, or the last one on a disk, stands, from what the core says about them.
String sayBackup(Map<String, Object?>? backup, Steps? running) {
  if (running != null) return 'Backing up, ${sayPart(running.part)}';
  String saved(Object? ms, Object? folder) {
    final ago = sayAgo(momentOr(ms)!);
    return '${ago[0].toUpperCase()}${ago.substring(1)}, to “${sayFolder(str(folder))}”';
  }

  final copy = object(backup?['copy']);
  if (yes(copy['on'])) {
    if (copy['problem'] != null) return 'It does not go on. Tap to see why';
    return copy['at'] == null ? 'Your chat is being saved' : saved(copy['at'], copy['folder']);
  }
  return backup?['at'] == null ? 'None yet' : saved(backup?['at'], backup?['folder']);
}

/// `Blue disk` for `/media/Blue disk`.
String sayFolder(String path) =>
    path.split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).lastOrNull ?? path;
