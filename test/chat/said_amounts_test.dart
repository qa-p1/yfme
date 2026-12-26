import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/chat/said_amounts.dart';

void main() {
  test('numbers in figures and in words', () {
    for (final (say, n) in [
      ('45', 45.0),
      ('1,5', 1.5),
      ('forty-five', 45.0),
      ('two hundred and ten', 210.0),
      ('hundred', 100.0),
      ('an', 1.0),
    ]) {
      expect(numberIn(say), n, reason: say);
    }
    expect(numberIn('lots'), isNull);
    expect(numberIn(''), isNull);
  });

  test('how long a timer runs, and what for', () {
    void reads(String text, int? seconds, [String what = '']) {
      final got = timerIn(text);
      expect((got?.time.inSeconds, got?.what ?? ''), (seconds, what), reason: text);
    }

    reads('10', 600);
    reads('10 pasta', 600, 'pasta');
    reads('for ten minutes', 600);
    reads('10 minutes for the pasta', 600, 'the pasta');
    reads('the tea, 4 min', 240, 'the tea');
    reads('1h 30m', 5400);
    reads('an hour and a half', 5400);
    reads('two hours and a half', 9000);
    reads('one hour and twenty minutes', 4800);
    reads('half an hour laundry', 1800, 'laundry');
    reads('a quarter of an hour', 900);
    reads('1.5 hours', 5400);
    reads('30 seconds', 30);
    reads('twenty-five minutes', 1500);
    reads('pasta', null);
    reads('', null);
    reads('0', null);
    reads('500 hours', null);
    reads('2026 in review', null);
  });

  test('money, and what it went on', () {
    void reads(String text, String? amount, [String sign = '', String what = '']) {
      final got = moneyIn(text);
      expect((got?.amount, got?.sign ?? '', got?.what ?? ''), (amount, sign, what), reason: text);
    }

    reads('12.50 lunch', '12.50', '', 'lunch');
    reads('lunch 12,5', '12.50', '', 'lunch');
    reads('£3 for coffee', '3.00', '£', 'coffee');
    reads('12.50€ on lunch', '12.50', '€', 'lunch');
    reads('twelve pounds fifty on lunch', '12.50', '£', 'lunch');
    reads('12 pounds on lunch', '12.00', '£', 'lunch');
    reads('five euros and twenty cents for bread', '5.20', '€', 'bread');
    reads('200 rupees on a cab', '200.00', '₹', 'a cab');
    reads('200 rupees two coffees', '200.00', '₹', 'two coffees');
    reads(r'$1,250.00 rent', '1250.00', r'$', 'rent');
    reads('1.250,00 € rent', '1250.00', '€', 'rent');
    reads('1,250 rent', '1250.00', '', 'rent');
    reads('lunch was £12.50.', '12.50', '£', 'lunch');
    reads('nothing', null);
    reads('0', null);
    reads('', null);
  });
}
