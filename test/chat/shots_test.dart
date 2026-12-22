import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/kinds.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/sound.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

/// Pictures to lay beside those of the prototype.
void main() {
  final stand = [
    soundProvider.overrideWithValue(FakeSound()),
    fileOpenerProvider.overrideWithValue(FakeOpener()),
  ];

  testWidgets('Main', (t) => shoot(t, 'Main', const WelcomePage(), core: FakeCore.empty()));
  testWidgets('First', (t) => shoot(t, 'First', const ChatPage(), core: FakeCore.empty()));
  testWidgets('Chat', (t) => shoot(t, 'Chat', const ChatPage(), overrides: stand));
  testWidgets('Kinds', (t) async {
    final core = FakeCore.full();
    final all = await core.things(
      Query(since: DateTime(2026, 4, 1, 12), until: DateTime(2026, 4, 2)),
    );
    await shoot(
      t,
      'Kinds',
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
          child: Column(
            spacing: 12,
            children: [
              const ChatHeader(),
              const SizedBox(height: 22, child: Text('Yesterday')),
              for (final x in all.things.reversed) ChatThing(x),
              const ChatBox(),
            ],
          ),
        ),
      ),
      size: const Size(390, 1960),
      overrides: stand,
    );
  });
  testWidgets('Tablet', (t) async {
    final core = FakeCore.full(on: 'pc');
    core.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.ipad)));
    await shoot(t, 'Tablet', const ChatPage(), core: core, size: const Size(1180, 820));
  });
  testWidgets('PCChat', (t) async {
    await shoot(
      t,
      'PCChat',
      // The frame's sidebar has its own shot.
      const Padding(padding: EdgeInsets.only(left: 246), child: ChatPage()),
      core: FakeCore.full(on: 'pc'),
      size: const Size(1280, 820),
      overrides: stand,
      before: () async {
        await t.tap(find.text('One-pot tomato pasta, 15 minutes').first);
        await settle(t);
      },
    );
  });
}
