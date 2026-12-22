import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/lock.dart';
import 'package:yfme/app/ring_page.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/unlock.dart';

import '../support/fake_lock.dart';
import '../support/pump.dart';

void main() {
  setUpAll(loadFonts);
  tearDown(Clock.reset);
  late FakeCore core;
  late FakeLock lock;
  late DateTime now;

  Future<void> start(WidgetTester t, {bool on = true, String who = 'phone', String? first}) async {
    core = FakeCore.full(on: who)..still();
    core.become((s) => s.copyWith(settings: {...s.settings, 'lock': on, 'lock_after': 60}));
    lock = FakeLock(kept: '0f' * 32)..right = false;
    now = Clock.now();
    t.view
      ..physicalSize = who == 'pc' ? const Size(1180, 800) : const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      Yfme(core: core, first: first, overrides: [systemLockProvider.overrideWithValue(lock)]),
    );
    await settle(t);
  }

  void go(WidgetTester t, List<AppLifecycleState> to) =>
      to.forEach(t.binding.handleAppLifecycleStateChanged);
  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  testWidgets('lies over everything at the start until it is opened', (t) async {
    await start(t);
    expect(find.byType(LockPage), findsOneWidget);
    expect(find.byType(ChatPage), findsNothing, reason: 'it is there, but not to be seen');
    expect(find.byType(ChatPage, skipOffstage: false), findsOneWidget);
    expect(lock.did, ['Open yfme']);
    lock.right = true;
    await t.tap(find.bySemanticsLabel('Touch to open').first);
    await settle(t);
    expect(find.byType(ChatPage), findsOneWidget);
    expect(core.now.lock.open, isFalse, reason: 'what is hidden asks again');
  });

  testWidgets('the PIN opens it too', (t) async {
    await start(t);
    await t.tap(find.text('Use my PIN'));
    await settle(t);
    await t.enterText(
      find.descendant(of: find.byType(LockPage), matching: find.byType(TextField)),
      '2580',
    );
    await t.tap(find.text('Unlock'));
    await settle(t);
    expect(find.byType(LockPage), findsNothing);
  });

  testWidgets('comes back after the time from Settings, not before', (t) async {
    await start(t);
    lock.right = true;
    await t.tap(find.bySemanticsLabel('Touch to open').first);
    await settle(t);
    lock.right = false;
    go(t, away);
    Clock.stop(now = now.add(const Duration(seconds: 40)));
    go(t, back);
    await settle(t);
    expect(find.byType(LockPage), findsNothing);
    go(t, away);
    Clock.stop(now = now.add(const Duration(seconds: 61)));
    go(t, back);
    await settle(t);
    expect(find.byType(LockPage), findsOneWidget);
  });

  testWidgets('a computer locks after a rest, also with the window in front', (t) async {
    await start(t, who: 'pc');
    lock.right = true;
    await t.tap(find.bySemanticsLabel('Touch to open').first);
    await settle(t);
    lock.right = false;
    Clock.stop(now = now.add(const Duration(minutes: 4)));
    await t.pump(const Duration(seconds: 30));
    expect(find.byType(LockPage), findsNothing, reason: 'the shortest rest is five minutes');
    Clock.stop(now = now.add(const Duration(minutes: 2)));
    await t.pump(const Duration(seconds: 30));
    await settle(t);
    expect(find.byType(LockPage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sharing goes on while locked, and nothing else', (t) async {
    await start(t, first: '/share');
    expect(find.byType(LockPage), findsNothing);
  });

  testWidgets('a ring is seen while locked, and the lock is there after it', (t) async {
    await start(t);
    core.raise(const RingRequest('Desk PC'));
    await settle(t);
    expect(find.byType(RingPage), findsOneWidget);
    await t.tap(find.text('Here I am'));
    await settle(t);
    expect(find.byType(LockPage), findsOneWidget);
  });

  testWidgets('is not there when nobody asked for it', (t) async {
    await start(t, on: false);
    expect(find.byType(LockPage), findsNothing);
    await core.run(const Setting('lock', true));
    await settle(t);
    expect(find.byType(LockPage), findsNothing, reason: 'the person is in it already');
    final where = ProviderScope.containerOf(t.element(find.byType(ChatPage)));
    where.read(lockerProvider.notifier).cover();
    await settle(t);
    expect(find.byType(LockPage), findsOneWidget);
  });
}
