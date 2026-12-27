/// Numbers, times and money as people say and write them. Speech gives figures for some and words for others.
library;

const _small = {
  'zero': 0,
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7, //
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50, 'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90,
};

final _words = '(?:${_small.keys.join('|')}|hundred|thousand)';
final _number = '(\\d+(?:[.,]\\d+)?|$_words(?:(?:[ -]| and )$_words)*)';

/// `45`, `1,5`, `forty-five`, `two hundred and ten`. Null when it is no number.
double? numberIn(String said) {
  final s = said.trim().toLowerCase();
  if (RegExp(r'^\d').hasMatch(s)) return double.tryParse(s.replaceFirst(',', '.'));
  var (all, any) = (0, false);
  for (final w in s.split(RegExp(r'[\s-]+'))) {
    if (w == 'and') continue;
    if (w == 'hundred') {
      all = (all == 0 ? 1 : all) * 100;
    } else if (w == 'thousand') {
      all = (all == 0 ? 1 : all) * 1000;
    } else {
      final n = _small[w];
      if (n == null) return null;
      all += n;
    }
    any = true;
  }
  return any ? all.toDouble() : null;
}

final _run = RegExp('\\b$_words(?:(?:[ -]| and )$_words)*\\b', caseSensitive: false);

/// `twelve times seven` as `12 times 7`.
String figures(String said) => said.replaceAllMapped(
  _run,
  (m) => const {'a', 'an'}.contains(m[0]!.toLowerCase()) ? m[0]! : '${numberIn(m[0]!)!.round()}',
);

const _ones = 'one|two|three|four|five|six|seven|eight|nine';
final _clock = RegExp(
  '\\b($_ones|ten|eleven|twelve)[ -](?:(?:oh|o)[ -]($_ones)|(ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|'
  'seventeen|eighteen|nineteen)|(twenty|thirty|forty|fifty)(?:[ -]($_ones))?)\\b',
  caseSensitive: false,
);
final _timeBefore = RegExp(
  r'\b(?:at|for|by|from|until|till|around|about|before|after|to) $',
  caseSensitive: false,
);
final _timeAfter = RegExp(
  r'^ ?(?:[ap]\.? ?m\b|in the (?:morning|afternoon|evening)|tonight|tomorrow|today|on|every|$|[,.])',
  caseSensitive: false,
);

/// `at six thirty` as `at 6:30`. A time stands behind a word like `at`, and nothing is counted behind it.
String clockIn(String said) => said.replaceAllMapped(_clock, (m) {
  if (!_timeBefore.hasMatch(said.substring(0, m.start)) ||
      !_timeAfter.hasMatch(said.substring(m.end))) {
    return m[0]!;
  }
  int n(int i) => m[i] == null ? 0 : numberIn(m[i]!)!.round();
  return '${n(1)}:${'${n(2) + n(3) + n(4) + n(5)}'.padLeft(2, '0')}';
});

/// `twelve fifty` as `12.50` and `forty` as `40`, for money that is said without its name. Null when it is no number.
String? priceIn(String said) {
  if (_clock.firstMatch(said) case final m? when m.start == 0 && m.end == said.length) {
    return clockIn('at $said').substring(3).replaceFirst(':', '.');
  }
  final pair = RegExp(
    '^($_words(?:[ -]$_words)?)[ -]((?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[ -](?:$_ones))?)\$',
    caseSensitive: false,
  ).firstMatch(said);
  if (pair != null) {
    final (a, b) = (numberIn(pair[1]!), numberIn(pair[2]!));
    if (a != null && b != null && a < 100) return '${a.round()}.${b.round()}';
  }
  final n = numberIn(said);
  return n == null || n <= 0 ? null : '${n == n.roundToDouble() ? n.round() : n}';
}

const _units = {
  's': 1, 'sec': 1, 'secs': 1, 'second': 1, 'seconds': 1, //
  'm': 60, 'min': 60, 'mins': 60, 'minute': 60, 'minutes': 60,
  'h': 3600, 'hr': 3600, 'hrs': 3600, 'hour': 3600, 'hours': 3600,
};

final _span = RegExp(
  '\\b$_number[ -]?(${(_units.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})\\b'
  '( and a half)?',
  caseSensitive: false,
);
final _halfHour = RegExp(r'\bhalf an hour\b', caseSensitive: false);
final _quarter = RegExp(r'\b(?:a )?quarter of an hour\b', caseSensitive: false);
final _alone = RegExp(r'^\d{1,3}(?=\s|$)');

/// How long a timer runs, and what for: `10 minutes pasta`, `an hour and a half`, `the tea, 4 min`. A number alone is
/// minutes. Null when no time is said.
({Duration time, String what})? timerIn(String text) {
  var rest = text
      .trim()
      .replaceAll(RegExp(r'\ba couple(?: of)?\b', caseSensitive: false), '2')
      .replaceAll(RegExp(r'\ba few\b', caseSensitive: false), '3');
  var seconds = 0.0;
  String cut(RegExpMatch m) => '${rest.substring(0, m.start)} ${rest.substring(m.end)}';
  for (final (say, s) in [(_halfHour, 1800), (_quarter, 900)]) {
    if (say.firstMatch(rest) case final m?) {
      seconds += s;
      rest = cut(m);
    }
  }
  for (RegExpMatch? m; (m = _span.firstMatch(rest)) != null;) {
    final n = numberIn(m![1]!);
    if (n == null) break;
    seconds += (n + (m[3] == null ? 0 : .5)) * _units[m[2]!.toLowerCase()]!;
    rest = cut(m);
  }
  if (seconds == 0) {
    final m = _alone.firstMatch(rest);
    if (m == null) return null;
    seconds = double.parse(m[0]!) * 60;
    rest = cut(m);
  }
  final time = Duration(seconds: seconds.round());
  if (time.inSeconds < 1 || time.inHours > 99) return null;
  return (time: time, what: _bare(rest));
}

const _signs = {
  '€': '€', 'euro': '€', 'euros': '€', 'eur': '€', //
  r'$': r'$', 'dollar': r'$', 'dollars': r'$', 'usd': r'$', 'bucks': r'$',
  '£': '£', 'pound': '£', 'pounds': '£', 'quid': '£', 'gbp': '£',
  '₹': '₹', 'rupee': '₹', 'rupees': '₹', 'rs': '₹', 'inr': '₹',
  '¥': '¥', 'yen': '¥', 'jpy': '¥',
};

final _named = '(?:${_signs.keys.where((k) => k.length > 1).join('|')})';
final _before = RegExp(r'([€$£₹¥])\s?(\d[\d.,]*)');
final _after = RegExp(
  '(?<![\\w.,])(\\d[\\d.,]*|$_words(?:(?:[ -]| and )$_words)*)\\s?'
  '([€\$£₹¥]|$_named\\b)(?:(?: and)? (\\d{1,2}|$_words(?:[ -]$_words)?)(?: cents| pence| paise)?\\b)?',
  caseSensitive: false,
);
final _bareAmount = RegExp(r'(?<![\w.,])\d[\d.,]*(?!\w)');

/// Money that was spent, and what on: `12.50 lunch`, `£3 for coffee`, `twelve pounds fifty on lunch`. [amount] has two digits
/// behind the point. Null when no amount is said.
({String amount, String sign, String what})? moneyIn(String text) {
  final t = text.trim();
  if (_before.firstMatch(t) case final m?) {
    return _money(t, m, m[2]!, m[1]!);
  }
  if (_after.firstMatch(t) case final m?) {
    final sign = _signs[m[2]!.toLowerCase()] ?? '';
    final (whole, part) = (numberIn(_plain(m[1]!) ?? m[1]!), m[3] == null ? 0 : numberIn(m[3]!));
    if (whole != null && part != null && whole > 0) {
      // "twelve pounds a day" is no twelve pounds one.
      final small = part >= 5 || m[0]!.contains(RegExp('cents|pence|paise', caseSensitive: false));
      final value = whole + (small ? part / 100 : 0);
      final end = m[3] == null || small ? m.end : m.end - m[0]!.length + m[0]!.lastIndexOf(m[3]!);
      return (
        amount: value.toStringAsFixed(2),
        sign: sign,
        what: _bare('${t.substring(0, m.start)} ${t.substring(end)}'),
      );
    }
  }
  if (_bareAmount.firstMatch(t) case final m?) return _money(t, m, m[0]!, '');
  return null;
}

({String amount, String sign, String what})? _money(
  String t,
  RegExpMatch m,
  String n,
  String sign,
) {
  final v = double.tryParse(_plain(n) ?? '');
  if (v == null || v <= 0) return null;
  return (
    amount: v.toStringAsFixed(2),
    sign: sign,
    what: _bare('${t.substring(0, m.start)} ${t.substring(m.end)}'),
  );
}

/// `1,250.00`, `1.250,00` and `12,5` as Dart reads them. The last mark with one or two figures behind it is the point.
String? _plain(String n) {
  final s = n.replaceFirst(RegExp(r'[.,]+$'), '');
  if (!RegExp(r'^\d').hasMatch(s)) return null;
  final cut = s.lastIndexOf(RegExp('[.,]'));
  if (cut < 0) return s;
  final whole = s.substring(0, cut).replaceAll(RegExp('[.,]'), '');
  final part = s.substring(cut + 1);
  return part.length > 2 ? '$whole$part' : '$whole.$part';
}

/// Without the small words that held it together with what was cut out.
String _bare(String s) {
  var x = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final start = RegExp(
    '^(?:and|on|for|in|at|to|of|called|named|,|;|:|-)(?: |\$)',
    caseSensitive: false,
  );
  final end = RegExp(
    '(?:^| )?(?:\\b(?:and|on|for|in|at|to|of|was|cost|is)|[,;:.-])\$',
    caseSensitive: false,
  );
  while (start.hasMatch(x)) {
    x = x.replaceFirst(start, '').trim();
  }
  while (x.isNotEmpty && end.hasMatch(x)) {
    x = x.replaceFirst(end, '').trim();
  }
  return x;
}
