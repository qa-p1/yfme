import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/app/boot.dart';
import 'package:yfme/core/core_api.dart';

void main() {
  tearDown(Clock.reset);

  test('the chat lies where each system keeps such things', () {
    expect(dataPath('linux', {'HOME': '/home/me'}), '/home/me/.local/share/yfme');
    expect(dataPath('linux', {'HOME': '/home/me', 'XDG_DATA_HOME': '/data'}), '/data/yfme');
    expect(dataPath('macos', {'HOME': '/Users/me'}), '/Users/me/Library/Application Support/yfme');
    expect(dataPath('windows', {'APPDATA': r'C:\Users\me\AppData'}), r'C:\Users\me\AppData\yfme');
    expect(dataPath('linux', {'YFME_DIR': '/else', 'HOME': '/home/me'}), '/else');
    expect(dataPath('linux', {}), '${Directory.systemTemp.path}/.local/share/yfme');
  });

  test('the language without what follows it', () {
    expect(localeOf('en_US.UTF-8'), 'en_US');
    expect(localeOf('de-AT'), 'de_AT');
    expect(localeOf('ca_ES@valencia'), 'ca_ES');
  });

  test('every change of the clocks is there, to the millisecond', () {
    // Middle Europe: an hour ahead in winter, two from the last Sunday of March to that of October, at one o'clock UTC.
    DateTime lastSunday(int year, int month) {
      final end = DateTime.utc(year, month + 1, 0, 1);
      return end.subtract(Duration(days: end.weekday % 7));
    }

    int offset(DateTime t) =>
        t.isBefore(lastSunday(t.year, 3)) || !t.isBefore(lastSunday(t.year, 10)) ? 60 : 120;
    final zone = zoneAround(DateTime.utc(2026, 4, 2), offset: offset);
    expect(zone.first, [0, 120]);
    expect(zone, hasLength(greaterThan(38)));
    expect(zone, contains(equals([DateTime.utc(2026, 3, 29, 1).millisecondsSinceEpoch, 120])));
    expect(zone, contains(equals([DateTime.utc(2026, 10, 25, 1).millisecondsSinceEpoch, 60])));
    expect(zoneAround(DateTime.utc(2026), offset: (_) => 330), [
      [0, 330],
    ]);
  });

  test('the story can be run instead of the core', () async {
    final phone = fakeCore('1');
    final pc = fakeCore('pc');
    final empty = fakeCore('empty');
    expect(phone.now.setUp, isTrue);
    expect(pc.now.me.name, 'Desk PC');
    expect(empty.now.setUp, isFalse);
    expect(Clock.now().difference(DateTime(2026, 4, 2, 10, 24)).inMinutes, 0);
    for (final c in [phone, pc, empty]) {
      await c.dispose();
    }
  });
}
