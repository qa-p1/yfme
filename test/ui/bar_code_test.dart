import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/ui/bar_code.dart';

void main() {
  String bits(String code) => [for (final b in barsOf(code)!) b ? 1 : 0].join();

  // All of these were painted and read back with zbar.
  test('the codes of packets', () {
    expect(
      bits('4006381333931'),
      '10100011010100111010111101111010001001011001101010100001010000101000010111010010000101100110101',
    );
    expect(bits('96385074'), '1010001011010111101111010110111010101001110111001010001001011100101');
    // Twelve figures are thirteen that begin with a nought.
    expect(bits('036000291452'), bits('0036000291452'));
  });

  test('everything else is Code 128', () {
    // Start, one sign for each letter or two figures, the check and the end, with 11, 11, 11 and 13 parts.
    expect(barsOf('Hello World!'), hasLength(11 * 14 + 13));
    expect(barsOf('12345678901234'), hasLength(11 * 9 + 13));
    expect(barsOf('1234567'), hasLength(11 * 7 + 13), reason: 'the odd one stands alone');
    // The last figure is wrong, so it is no packet.
    expect(barsOf('4006381333932'), hasLength(11 * 10 + 13));
    expect(barsOf(' 12 '), barsOf('12'));
  });

  test('what bars cannot say', () {
    expect(barsOf(''), isNull);
    expect(barsOf('Müller'), isNull);
    expect(barsOf('a line that is far too long for bars'), isNull);
  });
}
