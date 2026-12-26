import 'dart:math';

const _digits = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

/// A place between two others. Null is before all, or after all. [b] has to be after [a].
String between(String? a, String? b) {
  final out = StringBuffer();
  var (low, high) = (a ?? '', b);
  for (var i = 0; ; i++) {
    final x = i < low.length ? max(0, _digits.indexOf(low[i])) : 0;
    final y = high == null || i >= high.length ? _digits.length : _digits.indexOf(high[i]);
    if (y < 0 || y - x > 1) {
      out.write(_digits[(x + (y < 0 ? _digits.length : y)) ~/ 2]);
      return '$out';
    }
    out.write(_digits[x]);
    // Below the other one from here on, so nothing above limits it any more.
    if (x < y) high = null;
  }
}
