import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/binding.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';

void main() {
  setUpAll(loadFonts);
  tearDown(() {
    Clock.reset();
    YfBinding.haptics = true;
  });

  testWidgets('look, text size and haptics work the moment they change', (t) async {
    final core = FakeCore.full()..still();
    await t.pumpWidget(Yfme(core: core));
    await settle(t);
    BuildContext page() => t.element(find.byType(ChatPage));
    expect(Theme.of(page()).brightness, Brightness.light);
    expect(MediaQuery.textScalerOf(page()).scale(10), 10);

    await core.run(const Setting('look', 'dark'));
    await core.run(const Setting('text_size', 1.3));
    await core.run(const Setting('haptics', false));
    await settle(t);
    expect(Theme.of(page()).brightness, Brightness.dark);
    expect(MediaQuery.textScalerOf(page()).scale(10), closeTo(13, .001));
    expect(YfBinding.haptics, isFalse);

    await core.run(const Setting('look', 'light'));
    await core.run(const Setting('haptics', true));
    await settle(t);
    expect(Theme.of(page()).brightness, Brightness.light);
    expect(YfBinding.haptics, isTrue);
  });

  testWidgets('the size of the system counts too', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final core = FakeCore.full()..still();
    await core.run(const Setting('text_size', 1.2));
    await t.pumpWidget(Yfme(core: core));
    await settle(t);
    expect(MediaQuery.textScalerOf(t.element(find.byType(ChatPage))).scale(10), closeTo(18, .001));
  });

  for (final (code, words) in [
    ('disk_full', 'The disk is full'),
    ('locked', 'yfme runs already, but does not answer'),
    ('damaged', 'Something in the chat’s folder is damaged'),
    ('no_permission', 'yfme may not open its folder'),
    ('unknown', 'yfme could not start'),
  ]) {
    testWidgets('a start that fails with $code says so and can be tried again', (t) async {
      t.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var (tries, quits) = (0, 0);
      await t.pumpWidget(
        Start(
          boot: () async => ++tries < 2 ? throw AppFailure(code) : FakeCore.full()
            ..still(),
          showRunning: () async => false,
          quit: () async => quits++,
        ),
      );
      await settle(t);
      expect(find.text(words), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.byType(ChatPage), findsOneWidget);
      expect((tries, quits), (2, 0));
    });
  }

  testWidgets('a second start shows the first one and goes', (t) async {
    var (asked, quits) = (0, 0);
    await t.pumpWidget(
      Start(
        boot: () async => throw const AppFailure('locked'),
        showRunning: () async => ++asked > 0,
        quit: () async => quits++,
      ),
    );
    await settle(t);
    expect((asked, quits), (1, 1));
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a device that was removed begins anew', (t) async {
    final cores = [FakeCore.full()..still(), FakeCore.empty()..still()];
    var n = 0;
    await t.pumpWidget(Start(boot: () async => cores[n++]));
    await settle(t);
    expect(find.byType(ChatPage), findsOneWidget);
    cores.first.become((s) => s.copyWith(problem: 'gone'));
    await settle(t);
    expect(n, 2);
    expect(find.byType(WelcomePage), findsOneWidget);
  });

  test('ticks stop while haptics are off, and nothing else does', () async {
    final inner = _Ear();
    var on = true;
    final quiet = QuietMessenger(inner, () => on);
    const codec = JSONMethodCodec();
    final name = SystemChannels.platform.name;
    ByteData call(String m) => codec.encodeMethodCall(MethodCall(m));
    await quiet.send(name, call('HapticFeedback.vibrate'));
    expect(inner.heard, 1);
    on = false;
    await quiet.send(name, call('HapticFeedback.vibrate'));
    expect(inner.heard, 1);
    await quiet.send(name, call('SystemSound.play'));
    await quiet.send('other', ByteData(3));
    expect(inner.heard, 3);
  });
}

class _Ear implements BinaryMessenger {
  int heard = 0;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    heard++;
    return null;
  }

  @override
  void noSuchMethod(Invocation i) {}
}
