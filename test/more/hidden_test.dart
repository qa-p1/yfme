import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/hidden.dart';
import 'package:yfme/more/settings_sheets.dart';
import 'package:yfme/system/phone_extras.dart';
import 'package:yfme/system/unlock.dart';

import '../support/fake_lock.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/told.dart';

class SecurePhone extends PhoneChannel {
  SecurePhone() : super(can: false);
  final secured = <bool>[];
  @override
  Future<void> secure({required bool on}) async => secured.add(on);
}

void main() {
  late ToldCore core;
  late FakeLock lock;
  late SecurePhone phone;
  setUp(() {
    core = ToldCore();
    core.become((s) => s.copyWith(settings: {...s.settings, 'lock': true}));
    lock = FakeLock(kept: '0f' * 32)..right = false;
    phone = SecurePhone();
  });

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = true,
  }) => pumpScreen(
    t,
    behind(const HiddenPage()),
    core: core,
    size: size,
    dark: dark,
    text: text,
    overrides: [
      systemLockProvider.overrideWithValue(lock),
      phoneExtrasProvider.overrideWithValue(phone),
    ],
  );

  testWidgets('looks as pictured, locked and open', (t) async {
    final o = [
      systemLockProvider.overrideWithValue(lock),
      phoneExtrasProvider.overrideWithValue(phone),
    ];
    await shoot(t, 'Hidden', behind(const HiddenPage()), core: core, light: false, overrides: o);
    await shoot(
      t,
      'Hidden-open',
      behind(const HiddenPage()),
      core: core,
      light: false,
      overrides: o,
      before: () async {
        lock.right = true;
        await t.tap(find.bySemanticsLabel('Touch to open').first);
        await settle(t);
      },
    );
  });

  testWidgets('fits small screens and large letters', (t) async {
    await squeeze(t, ({required size, required text, required dark}) async {
      await open(t, size: size, text: text, dark: dark);
    });
    lock.right = true;
    await squeeze(t, ({required size, required text, required dark}) async {
      await t.pumpWidget(const SizedBox());
      await open(t, size: size, text: text, dark: dark);
      expect(iconButton('Lock'), findsOneWidget);
    });
  });

  testWidgets('shows nothing before it is opened, and locks when it is left', (t) async {
    await open(t);
    expect(lock.did, hasLength(1), reason: 'the system asks by itself, once');
    final names = [
      for (final t in core.story.things.values)
        if (t.yes('hidden')) t.name,
    ];
    expect(names, isNotEmpty);
    for (final n in names) {
      expect(find.text(n), findsNothing);
    }
    checkButtons(t);
    lock.right = true;
    await t.tap(find.bySemanticsLabel('Touch to open').first);
    await settle(t);
    expect(core.last<Unlock>().key, '0f' * 32);
    for (final n in names) {
      expect(find.text(n), findsOneWidget);
    }
    expect(phone.secured, [true], reason: 'not among the open apps either');
    checkButtons(t);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    lock.right = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(core.now.lock.open, isFalse);
    expect(find.text(names.first), findsNothing);
    expect(phone.secured, [true, false]);

    lock.right = true;
    await t.tap(find.bySemanticsLabel('Touch to open').first);
    await settle(t);
    expect(core.now.lock.open, isTrue);
    await t.tap(find.bySemanticsLabel('Back').first);
    await settle(t);
    expect(core.now.lock.open, isFalse);
  });

  testWidgets('the PIN opens it, and a finger is enough from then on', (t) async {
    lock.kept = null;
    await open(t);
    expect(find.text('Use my PIN'), findsNothing, reason: 'the PIN is the only way yet');
    await t.enterText(find.byType(TextField), '1111');
    await t.tap(find.text('Unlock'));
    await settle(t);
    expect(find.text('That PIN is wrong.'), findsOneWidget);
    await t.enterText(find.byType(TextField), '2580');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(find.text('Hidden'), findsOneWidget);
    expect(core.now.lock.open, isTrue);
    expect(lock.kept, '0f' * 32);
  });

  testWidgets('after five wrong ones it counts down', (t) async {
    await open(t);
    await t.tap(find.text('Use my PIN'));
    await settle(t);
    for (var i = 0; i < 5; i++) {
      await t.enterText(find.byType(TextField), '111$i');
      await t.tap(find.text('Unlock'));
      await t.pump();
      await t.pump();
      await t.pump();
    }
    expect(find.textContaining('Again in 30 seconds'), findsOneWidget);
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
    await t.pump(const Duration(seconds: 12));
    expect(find.textContaining('Again in 18 seconds'), findsOneWidget);
    await t.pump(const Duration(seconds: 19));
    expect(find.textContaining('Again in'), findsNothing);
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNotNull);
  });

  testWidgets('its switches, showing again and removing', (t) async {
    lock.right = true;
    await open(t);
    await t.scrollUntilVisible(find.text('Change my PIN'), 200);
    await t.tap(find.text('Lock all of yfme too'));
    await settle(t);
    expect(core.now.on('lock'), isFalse);
    await t.tap(find.text('Blur it in the app switcher'));
    await settle(t);
    expect(core.now.on('blur'), isFalse);
    await t.tap(find.text('Change my PIN'));
    await settle(t);
    expect(find.byType(PinSheet), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await settle(t);

    final hidden = [
      for (final x in core.story.things.values)
        if (x.yes('hidden')) x,
    ];
    await t.tap(
      find.byWidgetPredicate((w) => w is YfIconButton && w.label.contains(hidden[0].name)),
    );
    await settle(t);
    await t.tap(find.text('Show it in the chat again'));
    await settle(t);
    expect(core.last<Show>().ids, [hidden[0].id]);
    await t.tap(
      find.byWidgetPredicate((w) => w is YfIconButton && w.label.contains(hidden[1].name)),
    );
    await settle(t);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(core.last<Remove>().ids, [hidden[1].id]);
    await t.tap(find.text(hidden[2].name));
    await settle(t);
    expect(find.text('/thing/${hidden[2].id}'), findsOneWidget);
  });

  testWidgets('without a PIN it asks for one first', (t) async {
    core.become((s) => s.copyWith(lock: const LockState()));
    core.story.pin = null;
    await open(t);
    expect(lock.kept, isNull, reason: 'a key from an app that was there before opens nothing');
    await t.tap(find.text('Choose a PIN'));
    await settle(t);
    for (final label in ['Go on', 'Use this PIN']) {
      await t.enterText(find.byType(TextField), '1234');
      await t.tap(find.text(label));
      await settle(t);
    }
    expect(core.now.lock.pin, isTrue);
    expect(lock.kept, isNotNull);
  });
}
