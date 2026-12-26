import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/chat/hush.dart';

void main() {
  /// How many tenths of a second it takes until it is over. Null when it never is.
  int? over(List<double> levels) {
    final h = Hush();
    for (final (n, x) in levels.indexed) {
      if (h.add(x) == Hushed.over) return n + 1;
    }
    return null;
  }

  List<double> of(double x, int n) => List.filled(n, x);
  final random = Random(3);

  /// Somebody speaks: syllables, and the short gaps between them.
  List<double> talk(int n, double room, {double voice = .8}) => [
    for (var i = 0; i < n; i++) i % 7 == 6 ? room : max(room, voice - random.nextDouble() * .2),
  ];

  test('it is over a moment after the last word, in any room', () {
    for (final room in [.04, .15, .3, .45]) {
      final end = over([...of(room, 12), ...talk(25, room), ...of(room, 40)]);
      expect(end, isNotNull, reason: '$room');
      expect(end, inInclusiveRange(12 + 25 + 13, 12 + 25 + 16), reason: '$room');
    }
  });

  test('a pause to think is not the end', () {
    expect(
      over([...of(.1, 5), ...talk(12, .1), ...of(.1, 10), ...talk(12, .1), ...of(.1, 20)]),
      greaterThan(5 + 12 + 10 + 12),
    );
  });

  test('somebody who speaks at once is heard', () {
    expect(over([...talk(8, .2), ...of(.2, 20)]), inInclusiveRange(20, 24));
  });

  test('silence, a fan and a door are no voice', () {
    for (final x in [.04, .3, .4]) {
      expect(over(of(x, 100)), isNull, reason: '$x');
    }
    expect(over([...of(.1, 10), .9, ...of(.1, 50)]), isNull);
  });

  test('a loud room is learned', () {
    // It counts as a voice first, and then as the room.
    expect(over(of(.7, 100)), lessThan(60));
  });

  test('it counts since the last voice', () {
    final h = Hush();
    for (final x in [.1, .8, .8, .1, .1]) {
      h.add(x);
    }
    expect((h.heard, h.voice, h.quiet, h.now), (5, 3, 2, Hushed.speaking));
  });
}
