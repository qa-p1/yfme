import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/drop.dart';
import 'package:yfme/chat/hold.dart';
import 'package:yfme/chat/kinds.dart';
import 'package:yfme/chat/menu.dart';
import 'package:yfme/chat/picked.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/desk/frame.dart';
import 'package:yfme/system/camera_box.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/screen_recorder.dart';
import 'package:yfme/system/share_out.dart';
import 'package:yfme/system/sound.dart';
import 'package:yfme/system/unlock.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/ui/thing_pages.dart';

import '../support/checks.dart';
import '../support/fake_lock.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

/// Pictures to lay beside those of the prototype.
void main() {
  final stand = [
    soundProvider.overrideWithValue(FakeSound()),
    fileOpenerProvider.overrideWithValue(FakeOpener()),
    // The phone of the pictures knows its owner's finger.
    systemLockProvider.overrideWithValue(FakeLock(kept: 'key')),
    shareOutProvider.overrideWithValue(FakeShare()),
  ];

  testWidgets('Main', (t) => shoot(t, 'Main', const WelcomePage(), core: FakeCore.empty()));
  testWidgets('First', (t) => shoot(t, 'First', const ChatPage(), core: FakeCore.empty()));
  testWidgets('Chat', (t) => shoot(t, 'Chat', const ChatPage(), overrides: stand));
  testWidgets(
    'Drop',
    (t) => shoot(
      t,
      'Drop',
      const Pushed(DropPage()),
      size: const Size(390, 1060),
      overrides: [
        ...stand,
        screenRecorderProvider.overrideWithValue(FakeScreenRecorder()),
        cameraProvider.overrideWithValue(FakeCamera()),
      ],
    ),
  );
  testWidgets('Hold', (t) async {
    // Its plugins are not on the picture.
    final core = FakeCore.full()..story.plugins = [];
    await shoot(
      t,
      'Hold',
      const Pushed(HoldPage(things: ['pasta'])),
      core: core,
      size: const Size(390, 1000),
      overrides: stand,
    );
  });
  testWidgets(
    'Menu',
    (t) => shoot(t, 'Menu', const Pushed(MenuPage()), size: const Size(390, 940), overrides: stand),
  );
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
    await shoot(t, 'Tablet-empty', const ChatPage(), core: core, size: const Size(1180, 820));
    await shoot(
      t,
      'Tablet',
      ThingPages(
        page: (id) => ThingPage(thing: id),
        child: const ChatPage(),
      ),
      core: core,
      size: const Size(1180, 820),
      before: () async {
        final at = t.element(find.byType(ChatPage));
        ProviderScope.containerOf(at).read(besideProvider.notifier).open('cabinmap');
        await settle(t);
      },
    );
  });
  testWidgets('PCChat', (t) async {
    await shoot(
      t,
      'PCChat',
      DeskFrame(
        at: Uri(path: '/chat'),
        child: const ChatPage(),
      ),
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
