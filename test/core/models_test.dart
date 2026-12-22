import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';

import '../support/fixtures.dart';

void main() {
  void same<T extends Json>(
    String name,
    Map<String, Object?> json,
    T Function(Map<String, Object?>) read,
  ) => test('$name reads and writes the same', () {
    final x = read(json);
    expect(bare(x.toJson()), bare(json));
    expect(read(x.toJson()), x);
    expect(
      read({
        ...json,
        'from_the_future': {'a': 1},
      }),
      x,
    );
  });

  for (final e in fixtures('things').entries) {
    same('a ${e.key}', e.value, Thing.fromJson);
  }
  for (final e in fixtures('events').entries) {
    same('the event ${e.key}', e.value, CoreEvent.fromJson);
  }
  for (final e in fixtures('asks').entries) {
    same('the question ${e.key}', e.value, Ask.fromJson);
  }
  final other = fixtures('state');
  same('the state', other['state']!, CoreState.fromJson);
  same('a page', other['page']!, Page.fromJson);
  same('what was found', other['found']!, Found.fromJson);
  same('a drop', other['drop']!, Drop.fromJson);

  test('what a screen asks of a thing', () {
    final t = fixtures('things');
    final reel = Thing.fromJson(t['reel']!);
    expect((reel.name, reel.main!.ext, reel.size), ('One-pot tomato pasta', 'mp4', 18874368));
    expect((reel.collections.single, reel.tags.single, reel.pinned), ('recipes', 'dinner', true));
    expect(
      (reel.thumb()!.w, reel.link!.creator, reel.fact('ingredient')),
      (405, '@nonna.cooks', '400 g pasta'),
    );
    final folder = Thing.fromJson(t['folder']!);
    expect((folder.size, folder.isHere), (227633266688, false));
    expect(Thing.fromJson(t['file']!).saveCode, 'disk_full');
    expect(Thing.fromJson(t['code']!).name, 'git stash pop');
  });

  test('the state answers for its devices', () {
    final s = CoreState.fromJson(other['state']!);
    expect(
      (s.setUp, s.moving, s.nameOf('pc'), s.nameOf('phone')),
      (true, true, 'Desk PC', 'My phone'),
    );
    expect((s.device('pc')!.takes('rings'), s.device('pc')!.takes('clip')), (false, true));
    expect(s.transfers.last.why, 'asleep');
    expect(s.backup!.part, .3);
    expect(const CoreState().setUp, isFalse);
  });

  test('nonsense from a newer yfme never stops this one', () {
    final t = Thing.fromJson(const {
      'id': 7,
      'at': 'soon',
      'f': {
        'files': 'none',
        'facts': [3],
        'said': {},
        'remind': 'later',
      },
      'here': null,
    });
    expect((t.id, t.files.length, t.said.length, t.remind, t.name), ('', 0, 0, null, ''));
    final s = CoreState.fromJson(const {
      'me': {'kind': 'watch', 'way': 'moon'},
      'transfers': [
        {'state': 'dancing'},
      ],
    });
    expect(
      (s.me.kind, s.me.way, s.transfers.single.state),
      (DeviceKind.linux, LinkWay.none, TransferState.waiting),
    );
  });

  test('ticks have the names that the core gives them', () {
    final cases = jsonDecode(File('test/fixtures/ticks.json').readAsStringSync()) as List;
    expect(cases, isNotEmpty);
    for (final c in cases.map(object)) {
      expect([
        for (final (field, line) in tickLines(str(c['text']))) [field, line],
      ], c['lines']);
    }
  });
}
