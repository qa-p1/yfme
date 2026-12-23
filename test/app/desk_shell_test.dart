import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/picker.dart';
import 'package:yfme/system/screenshot.dart';
import 'package:yfme/system/windows.dart';
import 'package:yfme/ui/kind.dart';

import '../support/fake_desk.dart';
import '../support/fake_window.dart';
import '../support/pump.dart';
import '../support/told.dart';

class Counted extends ToldCore {
  Counted({super.on = 'pc', super.empty});
  final got = <Drop>[];
  @override
  Future<String> drop(Drop d) {
    got.add(d);
    return super.drop(d);
  }
}

void main() {
  late Counted core;
  late FakeDesk desk;
  late FakeTray tray;
  late FakeShots shots;
  setUp(() {
    core = Counted();
    desk = FakeDesk();
    tray = FakeTray();
    shots = FakeShots();
  });

  Future<void> open(WidgetTester t) async {
    await t.runAsync(loadFonts);
    core.still();
    t.view
      ..physicalSize = const Size(1280, 820)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(Clock.reset);
    await t.pumpWidget(
      Yfme(
        key: UniqueKey(),
        core: core,
        overrides: [
          deskWindowsProvider.overrideWithValue(desk),
          trayProvider.overrideWithValue(tray),
          screenshotsProvider.overrideWithValue(shots),
        ],
      ),
    );
    await settle(t);
  }

  Future<void> says(WidgetTester t, CoreEvent e) async {
    core.raise(e);
    await settle(t);
  }

  testWidgets('the small windows are made after the start, and the shortcut shows and hides them', (
    t,
  ) async {
    await open(t);
    expect(desk.prepared, isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(desk.prepared, [Small.picker, Small.popup]);
    await says(t, const OpenWindow('picker'));
    await says(t, const OpenWindow('picker'));
    await says(t, const OpenWindow('popup'));
    expect(desk.did, ['show picker', 'hide picker', 'show popup']);
    await says(t, const OpenWindow('chat'));
    expect(desk.did.last, 'main');
  });

  testWidgets('without small windows the page is in the own one', (t) async {
    desk.can = false;
    await open(t);
    await says(t, const OpenWindow('picker'));
    expect(desk.did.last, 'main');
    expect(find.byType(PickerPage), findsOneWidget);
  });

  testWidgets('before there is a chat every shortcut opens yfme', (t) async {
    core = Counted(empty: true);
    await open(t);
    expect(core.now.setUp, isFalse);
    await says(t, const OpenWindow('picker'));
    await says(t, const OpenWindow('shot'));
    expect(desk.did, ['main']);
  });

  testWidgets('the cross keeps yfme in the tray, with a hint the first time', (t) async {
    await open(t);
    desk.close.add(null);
    await settle(t);
    expect(find.text('yfme goes on without its window'), findsOneWidget);
    expect(find.textContaining('beside the clock'), findsOneWidget);
    desk.close.add(null);
    await settle(t);
    expect(find.text('yfme goes on without its window'), findsOneWidget);
    await t.tap(find.text('Close the window'));
    await settle(t);
    expect(core.last<Setting>().toJson(), const Setting('tray_hint', false).toJson());
    expect(desk.did.last, 'hide main');
    desk.did.clear();
    desk.close.add(null);
    await settle(t);
    expect(desk.did, ['hide main']);
    expect(find.text('yfme goes on without its window'), findsNothing);
  });

  testWidgets('quitting says when something still moves, and tells the core', (t) async {
    await open(t);
    expect(core.now.moving, isTrue);
    tray.press('Quit yfme');
    await settle(t);
    expect(find.textContaining('on '), findsWidgets);
    await t.tap(find.text('Keep yfme running'));
    await settle(t);
    expect(core.told.whereType<Quit>(), isEmpty);
    tray.press('Quit yfme');
    await settle(t);
    await t.tap(find.text('Quit anyway'));
    await settle(t);
    expect(core.told.whereType<Quit>(), hasLength(1));
    expect(desk.did.last, 'end');
    expect(tray.menu, isEmpty);
  });

  testWidgets('the menu of the tray', (t) async {
    await open(t);
    tray.tap!();
    expect(desk.did.last, 'main');
    tray.press('Open yfme');
    expect(desk.did.last, 'main');
    tray.press('Open the chat');
    await settle(t);
    expect(desk.did.last, 'show popup');
    tray.press('Paste anything');
    await settle(t);
    expect(desk.did.last, 'show picker');
    tray.press('Screenshot to yfme');
    await settle(t);
    expect(desk.did.last, 'show shot /tmp/shot.png');
    desk.asks.add('/search');
    await settle(t);
    expect(desk.did.last, 'main');
  });

  testWidgets('a screenshot: chosen already, left, not possible', (t) async {
    shots.next = const Shot('/tmp/Screenshot 1.png', cut: true);
    await open(t);
    await says(t, const OpenWindow('shot'));
    expect(core.got.single.files.single.path, '/tmp/Screenshot 1.png');
    expect(core.got.single.files.single.take, isTrue);
    shots.next = null;
    await says(t, const OpenWindow('shot'));
    expect(core.got, hasLength(1));
    shots.next = const AppFailure('not_supported');
    await says(t, const OpenWindow('shot'));
    expect(find.textContaining('lets no app take its picture'), findsOneWidget);
    expect(desk.did.last, 'main');
  });

  testWidgets('a small window shows only its page, and leaves the rest to the own one', (t) async {
    await t.runAsync(loadFonts);
    core.still();
    addTearDown(Clock.reset);
    final small = FakeWindow();
    await t.pumpWidget(
      Yfme(
        core: core,
        first: Small.picker.address,
        overrides: [smallWindowProvider.overrideWithValue(small)],
      ),
    );
    await settle(t);
    expect(find.byType(PickerPage), findsOneWidget);
    core
      ..raise(const RingRequest('x'))
      ..raise(const OpenThing('pasta'));
    await settle(t);
    expect(find.byType(PickerPage), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(small.did, ['hide']);
  });

  testWidgets('a computer that is made the Home device says that it has a screen, once', (t) async {
    await open(t);
    expect(core.told.whereType<Wants>(), isEmpty);
    await core.run(MakeHome(core.now.me.id));
    await settle(t);
    await settle(t);
    expect(core.told.whereType<Wants>().single.toJson(), containsPair('what', 'screen'));
    expect(core.now.me.hasScreen, isTrue);
  });
}
