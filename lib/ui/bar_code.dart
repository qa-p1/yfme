import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The bars of a code as the scanner at a till reads them: true is dark, each as wide as the others. Thirteen, twelve or eight
/// figures whose last one is right are the code of a packet (EAN); all else is Code 128. Null when bars cannot say it.
List<bool>? barsOf(String code) {
  final s = code.trim();
  if (RegExp(r'^\d{13}$').hasMatch(s) && _checks(s)) return _ean13(s);
  if (RegExp(r'^\d{12}$').hasMatch(s) && _checks(s)) return _ean13('0$s');
  if (RegExp(r'^\d{8}$').hasMatch(s) && _checks(s)) return _ean8(s);
  if (s.isEmpty || !RegExp(r'^[\x20-\x7e]+$').hasMatch(s)) return null;
  return _code128(s);
}

/// The last figure of these codes is made from the others.
bool _checks(String s) {
  var sum = 0;
  for (var i = 0; i < s.length; i++) {
    sum += (s.codeUnitAt(s.length - 1 - i) - 48) * (i.isOdd ? 3 : 1);
  }
  return sum % 10 == 0;
}

const _left = [
  '0001101', '0011001', '0010011', '0111101', '0100011', //
  '0110001', '0101111', '0111011', '0110111', '0001011',
];
const _pairs = [
  'LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', //
  'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL',
];

String _l(int d) => _left[d];
String _r(int d) => [for (final c in _left[d].split('')) c == '0' ? '1' : '0'].join();
String _g(int d) => _r(d).split('').reversed.join();
List<bool> _bits(String s) => [for (final c in s.codeUnits) c == 49];
int _at(String s, int i) => s.codeUnitAt(i) - 48;

List<bool> _ean13(String s) {
  final how = _pairs[_at(s, 0)];
  return _bits(
    [
      '101',
      for (var i = 0; i < 6; i++) how[i] == 'L' ? _l(_at(s, i + 1)) : _g(_at(s, i + 1)),
      '01010',
      for (var i = 7; i < 13; i++) _r(_at(s, i)),
      '101',
    ].join(),
  );
}

List<bool> _ean8(String s) => _bits(
  [
    '101',
    for (var i = 0; i < 4; i++) _l(_at(s, i)),
    '01010',
    for (var i = 4; i < 8; i++) _r(_at(s, i)),
    '101',
  ].join(),
);

/// How wide the bars and the gaps of each sign are, one after the other.
const _widths =
    '212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 221312 231212 112232 122132 '
    '122231 113222 123122 123221 223211 221132 221231 213212 223112 312131 311222 321122 321221 312212 '
    '322112 322211 212123 212321 232121 111323 131123 131321 112313 132113 132311 211313 231113 231311 '
    '112133 112331 132131 113123 113321 133121 313121 211331 231131 213113 213311 213131 311123 311321 '
    '331121 312113 312311 332111 314111 221411 431111 111224 111422 121124 121421 141122 141221 112214 '
    '112412 122114 122411 142112 142211 241211 221114 413111 241112 134111 111242 121142 121241 114212 '
    '124112 124211 411212 421112 421211 212141 214121 412121 111143 111341 131141 114113 114311 411113 '
    '411311 113141 114131 311141 411131 211412 211214 211232 2331112';

List<bool>? _code128(String s) {
  final (toC, toB, startB, startC, stop) = (99, 100, 104, 105, 106);
  int figures(int from) {
    var n = 0;
    while (from + n < s.length && s.codeUnitAt(from + n) >= 48 && s.codeUnitAt(from + n) <= 57) {
      n++;
    }
    return n;
  }

  // Four figures or more in a row take half the room, two in one sign.
  var pairs = figures(0) >= 4 || s.length == 2 && figures(0) == 2;
  final signs = [if (pairs) startC else startB];
  for (var i = 0; i < s.length;) {
    if (pairs) {
      if (figures(i) >= 2) {
        signs.add(int.parse(s.substring(i, i + 2)));
        i += 2;
      } else {
        pairs = false;
        signs.add(toB);
      }
    } else if (figures(i) >= 4 && figures(i).isEven) {
      pairs = true;
      signs.add(toC);
    } else {
      signs.add(s.codeUnitAt(i) - 32);
      i++;
    }
  }
  // More would be too fine for the screen of a phone.
  if (signs.length > 24) return null;
  var sum = signs.first;
  for (var i = 1; i < signs.length; i++) {
    sum += i * signs[i];
  }
  final all = _widths.split(' ');
  return [
    for (final sign in [...signs, sum % 103, stop])
      for (final (i, w) in all[sign].split('').indexed)
        for (var n = 0; n < int.parse(w); n++) i.isEven,
  ];
}

/// Bars another scanner can read, with what they say below. Always dark on white.
class BarCard extends StatelessWidget {
  const BarCard({super.key, required this.code, required this.bars, this.label = 'Bars to scan'});

  final String code;
  final List<bool> bars;
  final String label;

  @override
  Widget build(BuildContext context) {
    final light = YfBrand.yfme.light;
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.all(YfSpace.l),
        decoration: BoxDecoration(
          color: light.surface,
          borderRadius: BorderRadius.circular(YfRadii.picture),
        ),
        child: Column(
          spacing: YfSpace.m,
          children: [
            SizedBox(
              height: 130,
              width: double.infinity,
              child: CustomPaint(
                painter: _Bars(bars, light.ink, MediaQuery.devicePixelRatioOf(context)),
              ),
            ),
            SelectableText(
              code,
              textAlign: TextAlign.center,
              style: YfType.strong.copyWith(color: light.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bars extends CustomPainter {
  const _Bars(this.bars, this.ink, this.dots);
  final List<bool> bars;
  final Color ink;

  /// Points of the screen in one of ours.
  final double dots;

  /// The white that a scanner needs at both ends.
  static const _quiet = 10;

  @override
  void paint(Canvas canvas, Size size) {
    // Each as many whole points wide as the others, or a scanner reads another sign.
    final all = bars.length + 2 * _quiet;
    final whole = (size.width * dots / all).floor();
    final w = whole < 1 ? size.width / all : whole / dots;
    final start = whole < 1 ? 0.0 : ((size.width - all * w) / 2 * dots).floor() / dots;
    final paint = Paint()
      ..color = ink
      ..isAntiAlias = false;
    for (var i = 0; i < bars.length; i++) {
      if (!bars[i]) continue;
      final from = i;
      while (i + 1 < bars.length && bars[i + 1]) {
        i++;
      }
      canvas.drawRect(
        Rect.fromLTRB(start + (from + _quiet) * w, 0, start + (i + 1 + _quiet) * w, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.bars != bars || old.ink != ink || old.dots != dots;
}
