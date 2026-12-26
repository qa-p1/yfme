// What the core reads out of words, as far as the story and its tests need it. The real rules are in
// `rust/core/src/{time,sums,facts,query}.rs`.
import '../models.dart';

const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
const months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

/// "dentist tomorrow at half nine". Null when no time is in it.
Map<String, Object?>? readWhen(String text, DateTime now) {
  var left = ' $text ';
  final took = <String>[];
  RegExpMatch? cut(String pattern) {
    final m = RegExp(r'(?<=\s)' + pattern + r'(?=[\s,.])', caseSensitive: false).firstMatch(left);
    if (m == null) return null;
    took.add(m.group(0)!.trim());
    left = left.replaceRange(m.start, m.end, '');
    return m;
  }

  final today = DateTime(now.year, now.month, now.day);
  DateTime plus(int days) => DateTime(today.year, today.month, today.day + days);
  final days = _weekdays.join('|');

  final span = cut(r'in (an?|half an|\d+|two|three) (minute|hour|day|week|month)s?');
  if (span != null) {
    final n = switch (span.group(1)!.toLowerCase()) {
      'a' || 'an' => 1,
      'half an' => 0,
      'two' => 2,
      'three' => 3,
      final d => int.parse(d),
    };
    final at = switch (span.group(2)!.toLowerCase()) {
      'minute' => now.add(Duration(minutes: n)),
      'hour' => now.add(n == 0 ? const Duration(minutes: 30) : Duration(hours: n)),
      'day' => plus(n).copyWith(hour: 9),
      'week' => plus(7 * n).copyWith(hour: 9),
      _ => DateTime(today.year, today.month + n, today.day, 9),
    };
    return _when(at, left, took, timed: at.hour != 9);
  }

  String? every;
  DateTime? day;
  int? hour;
  int? minute;
  final again = cut('every (day|weekday|week|month|year|$days)');
  if (again != null) {
    final what = again.group(1)!.toLowerCase();
    every = switch (what) {
      'weekday' => 'weekdays',
      'day' || 'week' || 'month' || 'year' => what,
      _ => 'week',
    };
    final d = _weekdays.indexOf(what);
    if (d >= 0) day = plus((d + 1 - today.weekday) % 7);
  }
  if (cut('tomorrow') != null) day = plus(1);
  if (cut('today') != null) day = today;
  if (cut('tonight') != null) (day, hour) = (today, 20);
  if (cut('next week') != null) day = plus(8 - today.weekday);
  final named = cut('(?:on )?(next |this )?($days)');
  if (named != null) {
    var ahead = (_weekdays.indexOf(named.group(2)!.toLowerCase()) + 1 - today.weekday) % 7;
    if (ahead == 0) ahead = 7;
    if ((named.group(1) ?? '').toLowerCase().startsWith('next') && ahead < 8 - today.weekday) {
      ahead += 7;
    }
    day = plus(ahead);
  }
  final date = cut(r'(?:on )?(\d{1,2}) (' + months.join('|') + r')(?: (\d{4}))?');
  if (date != null) {
    final (d, m) = (int.parse(date.group(1)!), months.indexOf(date.group(2)!.toLowerCase()) + 1);
    final year = int.tryParse(date.group(3) ?? '');
    day = DateTime(year ?? today.year, m, d);
    if (year == null && day.isBefore(today)) day = DateTime(today.year + 1, m, d);
    // The 29th of February is in the next year that has one.
    for (var y = day.year; year == null && m == 2 && d == 29 && day!.month == 3; y++) {
      day = DateTime(y, m, d);
    }
  }
  final clock = cut(r'at (half )?(\d{1,2}|' + _hours.join('|') + r')(?::(\d\d))?\s?(am|pm)?');
  if (clock != null) {
    final word = clock.group(2)!.toLowerCase();
    hour = int.tryParse(word) ?? _hours.indexOf(word) + 1;
    minute = clock.group(1) != null ? 30 : int.tryParse(clock.group(3) ?? '') ?? 0;
    final half = clock.group(4)?.toLowerCase();
    if (half == 'pm' && hour < 12) hour += 12;
    if (half == 'am' && hour == 12) hour = 0;
    if (half == null && hour < 7 && clock.group(3) == null) hour += 12;
  }
  if (day == null && hour == null && every == null) return null;
  var at = (day ?? today).copyWith(hour: hour ?? 9, minute: minute ?? 0);
  if (day == null && !at.isAfter(now)) at = plus(1).copyWith(hour: at.hour, minute: at.minute);
  while (every == 'weekdays' && at.weekday > 5) {
    at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
  }
  return _when(at, left, took, every: every, timed: hour != null);
}

const _hours = [
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
];

Map<String, Object?> _when(
  DateTime at,
  String left,
  List<String> took, {
  String? every,
  bool timed = true,
}) => {
  'at': at.millisecondsSinceEpoch,
  'every': ?every,
  'text': left.replaceAll(RegExp(r'\s+'), ' ').trim(),
  'took': took.join(' '),
  'sure': true,
  'timed': timed,
};

const _signs = {'€': 'EUR', r'$': 'USD', '£': 'GBP', '₹': 'INR'};
const _units = {
  'mm': ('length', .001),
  'cm': ('length', .01),
  'm': ('length', 1.0),
  'km': ('length', 1000.0),
  'mi': ('length', 1609.344),
  'miles': ('length', 1609.344),
  'ft': ('length', .3048),
  'g': ('weight', 1.0),
  'kg': ('weight', 1000.0),
  'lb': ('weight', 453.59237),
  'oz': ('weight', 28.349523),
};

/// "18% of 129", "(3 + 4) * 2", "5 km in miles", "20 USD in EUR". Null when it is no sum.
Map<String, Object?>? readSum(String text, Map<String, Object?>? rates) {
  final t = text.trim();
  final change = RegExp(r'^([€$£₹]?)\s?([\d.,]+)\s*([A-Za-z]*)\s+(?:in|to)\s+([A-Za-z]+)$')
      .firstMatch(t);
  if (change != null) {
    final n = double.tryParse(change.group(2)!.replaceAll(',', '.'));
    final from = _signs[change.group(1)] ?? change.group(3)!;
    final to = change.group(4)!;
    if (n == null) return null;
    final (a, b) = (_units[from.toLowerCase()], _units[to.toLowerCase()]);
    if (a != null && b != null && a.$1 == b.$1) {
      return _answer(n * a.$2 / b.$2, to == 'miles' ? 'mi' : to);
    }
    final per = {'EUR': 1.0, ...object(rates?['per_euro'])};
    final (x, y) = (per[from.toUpperCase()], per[to.toUpperCase()]);
    if (x is! num || y is! num) return null;
    return {..._answer(n / x * y, to.toUpperCase()), 'date': rates?['date']};
  }
  if (!t.contains(RegExp(r'[-+*/×÷%]')) || !t.contains(RegExp(r'\d'))) return null;
  final s = t.replaceAll('×', '*').replaceAll('÷', '/').replaceAll(RegExp(r'%\s*of\s+'), '/100*');
  if (RegExp(r'[^\d.,+*/() \-]').hasMatch(s)) return null;
  final v = _Sum(s.replaceAll(' ', '').replaceAll(',', '.')).read();
  return v == null || !v.isFinite ? null : _answer(v, '');
}

Map<String, Object?> _answer(double v, String unit) {
  var s = v.toStringAsFixed(unit.length == 3 ? 2 : 4);
  if (unit.length != 3) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return {'text': unit.isEmpty ? s : '$s $unit', 'value': v, if (unit.isNotEmpty) 'unit': unit};
}

/// Brackets, then times and divided, then plus and minus.
class _Sum {
  _Sum(this.s);
  final String s;
  int i = 0;

  double? read() {
    try {
      final v = _plus();
      return i == s.length ? v : null;
    } on FormatException {
      return null;
    }
  }

  bool _is(String c) => i < s.length && s[i] == c && ++i > 0;

  double _plus() {
    var v = _times();
    while (true) {
      if (_is('+')) {
        v += _times();
      } else if (_is('-')) {
        v -= _times();
      } else {
        return v;
      }
    }
  }

  double _times() {
    var v = _one();
    while (true) {
      if (_is('*')) {
        v *= _one();
      } else if (_is('/')) {
        v /= _one();
      } else {
        return v;
      }
    }
  }

  double _one() {
    if (_is('-')) return -_one();
    if (_is('(')) {
      final v = _plus();
      if (!_is(')')) throw const FormatException();
      return v;
    }
    final from = i;
    while (i < s.length && '0123456789.'.contains(s[i])) {
      i++;
    }
    return double.parse(s.substring(from, i));
  }
}

/// The small letters of a text without accents.
String plain(String s) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýß’';
  const to = "aaaaaaceeeeiiiinooooouuuuys'";
  final out = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    out.write(i < 0 ? c : to[i]);
  }
  return out.toString();
}

/// Every word of [text] with where it begins.
Iterable<(int, String)> wordsIn(String text) => RegExp(
  r'[\p{L}\p{N}]+',
  unicode: true,
).allMatches(plain(text)).map((m) => (m.start, m.group(0)!));

const _kinds = {
  'reel': {'reel'},
  'video': {'video', 'reel'},
  'photo': {'photo', 'scan'},
  'picture': {'photo', 'scan'},
  'screenshot': {'photo', 'scan'},
  'file': {'file', 'folder'},
  'folder': {'folder'},
  'link': {'link'},
  'page': {'link'},
  'article': {'link'},
  'note': {'note', 'text', 'list'},
  'list': {'list'},
};
const _exts = ['pdf', 'zip', 'docx', 'xlsx', 'mp3', 'mp4', 'mov', 'png', 'jpg', 'txt'];

/// Takes the filters out of a sentence, "pdf from last week". What is left are the words to look for.
(Query, String) understand(
  String text,
  Query q,
  DateTime now, {
  Map<String, String> devices = const {},
  Map<String, String> collections = const {},
}) {
  if (text.contains('"')) return (q, text.trim());
  var s = ' ${text.trim().toLowerCase()} ';
  bool cut(String what) {
    final had = s.contains(' $what ');
    if (had) s = s.replaceFirst(' $what ', ' ');
    return had;
  }

  var out = q;
  for (final p in ['things i never opened', 'i never opened', 'never opened', 'not opened']) {
    if (cut(p)) out = out.copyWith(opened: false);
  }
  if (cut('pinned')) out = out.copyWith(pinned: true);
  for (final MapEntry(key: id, value: name) in devices.entries) {
    final n = name.toLowerCase();
    if (cut('from my $n') || cut('from $n') || cut('on $n')) out = out.copyWith(from: id);
  }
  for (final MapEntry(key: id, value: name) in collections.entries) {
    final n = name.toLowerCase();
    if (cut('in my $n') || cut('in $n')) out = out.copyWith(collection: id);
  }
  DateTime day(int plus) => DateTime(now.year, now.month, now.day + plus);
  DateTime month(int plus) => DateTime(now.year, now.month + plus);
  final week = 1 - now.weekday;
  final ranges = {
    'today': (day(0), day(1)),
    'yesterday': (day(-1), day(0)),
    'this week': (day(week), day(week + 7)),
    'last week': (day(week - 7), day(week)),
    'this month': (month(0), month(1)),
    'last month': (month(-1), month(0)),
    'this year': (DateTime(now.year), DateTime(now.year + 1)),
    'last year': (DateTime(now.year - 1), DateTime(now.year)),
    for (final (i, name) in months.indexed)
      for (final p in ['in $name', 'from $name'])
        p: (
          DateTime(i + 1 > now.month ? now.year - 1 : now.year, i + 1),
          DateTime(i + 1 > now.month ? now.year - 1 : now.year, i + 2),
        ),
  };
  for (final MapEntry(key: name, value: (since, until)) in ranges.entries) {
    if (out.since == null && (cut('from $name') || cut(name))) {
      out = out.copyWith(since: since, until: until);
    }
  }
  final words = s.trim().split(RegExp(r'\s+'))..removeWhere((w) => w.isEmpty);
  const joins = ['about', 'of', 'with', 'from', 'in'];
  if (words.isNotEmpty &&
      out.kinds.isEmpty &&
      out.ext == null &&
      (words.length == 1 || out != q || joins.contains(words[1]))) {
    final w = words.first;
    final kinds = _kinds[w] ?? (w.endsWith('s') ? _kinds[w.substring(0, w.length - 1)] : null);
    final cutIt =
        _exts.contains(w) || kinds != null || const ['things', 'everything', 'stuff'].contains(w);
    if (_exts.contains(w)) {
      out = out.copyWith(ext: w);
    } else if (kinds != null) {
      out = out.copyWith(kinds: kinds);
    }
    if (cutIt) {
      words.removeAt(0);
      if (words.isNotEmpty && joins.contains(words.first)) words.removeAt(0);
    }
  }
  return (out, words.join(' '));
}
