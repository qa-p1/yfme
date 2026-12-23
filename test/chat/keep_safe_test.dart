import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';
import '../support/told.dart';

const _one = 'All of this is on one device only.';

void main() {
  Future<FakeCore> alone(
    WidgetTester t, {
    int since = 0,
    Map<String, Object?> set = const {},
  }) async {
    final core = FakeCore.empty()..still();
    await core.drop(const Drop(text: 'The first thing'));
    if (since > 0) {
      await core.run(
        Setting('alone_since', Story.now.subtract(Duration(days: since)).millisecondsSinceEpoch),
      );
    }
    for (final e in set.entries) {
      await core.run(Setting(e.key, e.value));
    }
    Clock.start(Story.now);
    await pumpScreen(t, const ChatPage(), core: core);
    await settle(t);
    return core;
  }

  testWidgets('the first look only notes since when there is one copy', (t) async {
    final core = await alone(t);
    expect(find.textContaining(_one), findsNothing);
    expect(moment(core.now.settings['alone_since']).difference(Story.now).inMinutes, 0);
  });

  testWidgets('six days are not a week', (t) async {
    await alone(t, since: 6);
    expect(find.textContaining(_one), findsNothing);
  });

  testWidgets('after a week it says so, and goes to the backup', (t) async {
    final core = await alone(t, since: 8);
    expect(find.textContaining(_one), findsOneWidget);
    await t.tap(find.text('Back up'));
    await settle(t);
    expect(find.text('/backup'), findsOneWidget);
    expect(core.now.settings['alone_told'], true);
  });

  testWidgets('once: closed, it does not come again', (t) async {
    final core = await alone(t, since: 8);
    await t.tap(find.bySemanticsLabel('I know'));
    await settle(t);
    expect(find.textContaining(_one), findsNothing);
    await pumpScreen(t, const ChatPage(), core: core);
    await settle(t);
    expect(find.textContaining(_one), findsNothing);
  });

  testWidgets('with a backup there are two copies', (t) async {
    await alone(t, since: 30, set: {'backup_seen': Story.now.millisecondsSinceEpoch});
    expect(find.textContaining(_one), findsNothing);
  });

  testWidgets('a second device ends it, and it begins anew when that is gone', (t) async {
    final core = FakeCore.full()..still();
    await core.run(const Setting('alone_since', 1));
    await pumpScreen(t, const ChatPage(), core: core);
    await settle(t);
    expect(find.textContaining(_one), findsNothing);
    expect(core.now.settings['alone_since'], isNull);
  });

  testWidgets('a backup that is older than two weeks is said, once for each', (t) async {
    final old = Story.now.subtract(const Duration(days: 15)).millisecondsSinceEpoch;
    final core = _Backed(at: old)..still();
    await core.run(Setting('backup_seen', old));
    await pumpScreen(t, const ChatPage(), core: core);
    await settle(t);
    expect(find.text('The last backup is from 15 days ago.'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('I know'));
    await settle(t);
    expect(find.text('The last backup is from 15 days ago.'), findsNothing);
    expect(core.now.settings['backup_told'], old);
  });

  testWidgets('a device whose backups go nowhere leaves that to the one that makes them', (
    t,
  ) async {
    final old = Story.now.subtract(const Duration(days: 15)).millisecondsSinceEpoch;
    final core = _Backed(at: old, folder: null)..still();
    await core.run(Setting('backup_seen', old));
    await pumpScreen(t, const ChatPage(), core: core);
    await settle(t);
    expect(find.textContaining('The last backup'), findsNothing);
  });
}

class _Backed extends FakeCore {
  _Backed({required this.at, this.folder = '/disk'}) : super.of(Story.full());
  final int at;
  final String? folder;

  @override
  Future<Map<String, Object?>> ask(Ask a) async =>
      a.name == 'backup' ? {'folder': folder, 'at': at} : await super.ask(a);
}
