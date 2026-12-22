import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/fixtures.dart';

void main() {
  final all = fixtures('commands');

  test('there is a fixture for every command', () {
    final source = File('lib/core/commands.dart').readAsStringSync();
    final tags = RegExp(r"^    '([\w.]+)' => ", multiLine: true).allMatches(source);
    expect(all.keys.toSet(), {for (final m in tags) m.group(1)});
    expect(() => Command.fromJson(const {'t': 'dance'}), throwsFormatException);
  });

  for (final MapEntry(key: name, value: json) in all.entries) {
    test('$name reads and writes the same', () {
      final c = Command.fromJson(json);
      expect(bare(c.toJson()), bare(json));
      expect(Command.fromJson({...json, 'from_the_future': 1}), c);
    });
  }

  test('taking a field away says so: the core wants to see the null', () {
    expect(const SetField('a', 'title', null).toJson(), containsPair('value', null));
    expect(const Setting('relay', null).toJson(), containsPair('value', null));
  });

  test('the fake core takes every command, or says why not', () async {
    for (final MapEntry(key: name, value: json) in all.entries) {
      final core = FakeCore.full()..still();
      // The fixtures name other things than the story does.
      final j = {
        ...json,
        for (final k in ['thing', 'id'])
          if (json[k] is String && str(json[k]).length > 20)
            k: name.startsWith('move') ? 'holiday' : 'pasta',
        if (json['path'] is String && name == 'get') 'thing': 'studio',
        if (name == 'get') 'path': 'Final cut v7.mov',
        if (json['ids'] is List) 'ids': ['pasta', 'copy1'],
      };
      try {
        await core.run(Command.fromJson(j));
      } on AppFailure catch (e) {
        expect(
          {
            'hide',
            'show',
            'lock.pin',
            'lock.open',
            'take_out',
            'version.back',
            'print',
            'backup.restore',
          },
          contains(name),
          reason: '$name: ${e.code}',
        );
      }
      await core.dispose();
    }
  });
}
