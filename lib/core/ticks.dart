import 'dart:convert';

/// The lines of a list, each with the field that ticks it. The field is made from the words, so a tick stays when lines
/// move. `rust/core/src/remind.rs` does the same; `test/fixtures/ticks.json` holds the cases both follow.
List<(String field, String line)> tickLines(String text) {
  final seen = <int, int>{};
  return [
    for (final l in text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty))
      (_field(l, seen), l),
  ];
}

String _field(String line, Map<int, int> seen) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(line)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  final n = seen.update(h, (n) => n + 1, ifAbsent: () => 1);
  final name = 'tick/${h.toRadixString(16).padLeft(8, '0')}';
  return n == 1 ? name : '$name~$n';
}
