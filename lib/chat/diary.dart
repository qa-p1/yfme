import 'dart:math';

import '../core/core_api.dart';
import '../core/order.dart';
import '../ui/say.dart';

/// Puts [words] at the end of the diary of today, with the time. It is one note a day, made with its first line. Each line is
/// a field of its own, so lines that two devices write at the same time both stay. Gives the note.
Future<String> addToDiary(CoreApi core, String words) async {
  final now = Clock.now();
  final note = await _of(core, now);
  if (note == null) return core.drop(newDiary(words));
  final last = [
    for (final e in note.f.entries)
      if (e.key.startsWith('p/')) str(object(e.value)['o']),
  ].fold<String?>(null, (a, b) => a == null || b.compareTo(a) > 0 ? b : a);
  await core.run(SetFields(note.id, _line(words, now, last)));
  return note.id;
}

/// The diary of today with its first line.
Drop newDiary(String words) {
  final now = Clock.now();
  return Drop(
    kind: 'note',
    title: 'Diary, ${sayDate(now, year: true)}',
    more: {'diary': _day(now), 'tag/diary': true, ..._line(words, now, null)},
  );
}

Map<String, Object?> _line(String words, DateTime now, String? after) => {
  'p/${_newId()}': {
    'o': between(after, null),
    't': 'p',
    's': '${sayTime(now)}  ${words.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ')}',
    'b': [
      [0, sayTime(now).length],
    ],
  },
};

String _day(DateTime t) =>
    '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';

/// The one of today, if it was begun.
Future<Thing?> _of(CoreApi core, DateTime now) async {
  final q = Query(kinds: const {'note'}, since: DateTime(now.year, now.month, now.day));
  String? before;
  do {
    final p = await core.things(q, before: before, limit: 200);
    for (final t in p.things) {
      if (t.text('diary') == _day(now)) return t;
    }
    before = p.before;
  } while (before != null);
  return null;
}

final _dice = Random.secure();
String _newId() =>
    [for (var i = 0; i < 10; i++) 'abcdefghjkmnpqrstuvwxyz23456789'[_dice.nextInt(31)]].join();
