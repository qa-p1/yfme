/// What sounds alike. Somebody who mumbles on a street is heard as "mind me to" for "remind me to": no word of it is right, but nearly
/// every sound is.
library;

const _written = [
  ('tion', 'Sn'), ('ture', 'Cr'), ('ough', 'o'), ('igh', 'i'), ('dge', 'j'), ('tch', 'C'), //
  ('sch', 'S'), ('sh', 'S'), ('ch', 'C'), ('ph', 'f'), ('th', 'T'), ('ck', 'k'), ('wh', 'w'),
  ('kn', 'n'), ('wr', 'r'), ('qu', 'kw'), ('gh', 'g'), ('ng', 'N'), ('x', 'ks'), ('q', 'k'),
];
const _vowels = 'aeiouy';

/// The sounds of some words, one letter for each. Where one word ends and the next begins is not heard, so it is not kept.
String soundsOf(String words) {
  final out = StringBuffer();
  for (final w in words.toLowerCase().split(RegExp(r'[^\p{L}\d]+', unicode: true))) {
    if (w.isEmpty) continue;
    var x = w;
    for (final (a, b) in _written) {
      x = x.replaceAll(a, b);
    }
    x = x
        .replaceAllMapped(RegExp('c([eiy])'), (m) => 's${m[1]}')
        .replaceAll('c', 'k')
        // An e at the end is only written.
        .replaceFirst(RegExp(r'(?<=[^aeiouy][^aeiouy]?)e(s?)$'), '')
        .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!)
        .replaceAllMapped(RegExp('[$_vowels]+'), (m) => m[0]![0]);
    out.write(x);
  }
  return out.toString();
}

/// Sounds that are mistaken for each other.
const _near = [
  'bpdtgk', 'dtT', 'fvTw', 'szSCj', 'mnN', 'lrw', 'kg', 'pb', //
];

double _swap(String a, String b) {
  if (a == b) return 0;
  final (v, w) = (_vowels.contains(a), _vowels.contains(b));
  if (v && w) return .35;
  if (v || w) return 1.2;
  return _near.any((n) => n.contains(a) && n.contains(b)) ? .55 : 1;
}

double _drop(String a) => _vowels.contains(a) || a == 'h' ? .5 : .8;

/// How far two rows of sounds are apart: 0 is the same, 1 is nothing alike.
double apart(String a, String b) {
  if (a.isEmpty || b.isEmpty) return a == b ? 0 : 1;
  var row = [0.0];
  for (var j = 0; j < b.length; j++) {
    row.add(row[j] + _drop(b[j]));
  }
  for (var i = 0; i < a.length; i++) {
    final next = [row[0] + _drop(a[i])];
    for (var j = 0; j < b.length; j++) {
      final way = [row[j] + _swap(a[i], b[j]), row[j + 1] + _drop(a[i]), next[j] + _drop(b[j])];
      next.add(way.reduce((x, y) => x < y ? x : y));
    }
    row = next;
  }
  return row.last / (a.length > b.length ? a.length : b.length);
}

/// One thing to say. `remind me to …` goes on with anything, `… to my shopping list` ends so, and the others are whole.
class Phrase {
  Phrase(String said)
    : begins = said.endsWith('…'),
      ends = said.startsWith('…'),
      words = said.replaceAll('…', '').trim(),
      sounds = soundsOf(said.replaceAll('…', ''));
  final String words;
  final String sounds;
  final bool begins;
  final bool ends;
}

/// Beyond this it was probably something else. A few sounds are alike sooner than many.
double _limit(int sounds) => sounds < 6
    ? .1
    : sounds < 9
    ? .16
    : .21;

/// Somebody tells something here, and wants nothing done.
final _told = RegExp(
  r"^(?:i|you|he|she|it|they|we|that|this|there|who|which) (?:can|cannot|can't|could|couldn't|will|would|should|shall|may|might|must|"
  r"do|don't|did|didn't|does|doesn't|is|isn't|are|aren't|was|wasn't|were|had|has|am)\b|^(?:take|make) notes\b",
  caseSensitive: false,
);

/// What was probably said, with the words of [phrases] in place of what only sounds like them, the likeliest first.
List<String> soundsLike(String said, List<Phrase> phrases) {
  final words = said.split(' ').where((w) => w.isNotEmpty).toList();
  final told = _told.hasMatch(said);
  final found = <(double, String)>[];
  for (final p in phrases) {
    final n = p.words.split(' ').length;
    final limit = _limit(p.sounds.length);
    void look(int from, int to) {
      final far = apart(soundsOf(words.sublist(from, to).join(' ')), p.sounds);
      if (far > limit) return;
      found.add((far, [...words.sublist(0, from), p.words, ...words.sublist(to)].join(' ')));
    }

    if (told && !p.ends) continue;
    if (!p.begins && !p.ends) {
      if ((words.length - n).abs() <= 2) look(0, words.length);
      continue;
    }
    for (var k = n - 1; k <= n + 1; k++) {
      if (k < 1 || k >= words.length) continue;
      p.begins ? look(0, k) : look(words.length - k, words.length);
    }
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, s) in found.take(6)) s];
}
