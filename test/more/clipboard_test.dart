import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/more/clipboard.dart';
import 'package:yfme/more/copy_row.dart';
import 'package:yfme/more/extras.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/phone_extras.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

class FakePhone implements PhoneExtras {
  Map<Extra, ExtraState> now = const {
    Extra.bubble: ExtraState(on: true),
    Extra.tile: ExtraState(on: true),
    Extra.codes: ExtraState(),
    Extra.background: ExtraState(on: true),
    Extra.keyboard: ExtraState(),
  };

  /// What turning something on answers, when the person says no.
  Missing? refuses;
  final did = <String>[];
  final puts = <Map<String, Object?>>[];
  final talk = StreamController<PhoneSays>.broadcast(sync: true);

  @override
  bool get can => true;
  @override
  Future<Map<Extra, ExtraState>> state() async => now;
  @override
  Future<ExtraState> turn(Extra what, {required bool on}) async {
    did.add('turn ${what.name} $on');
    return ExtraState(on: on && refuses == null, missing: refuses);
  }

  @override
  Future<void> settings(String page) async => did.add('settings $page');
  @override
  Future<bool> put(Map<String, Object?> copy) async {
    puts.add(copy);
    return copy['picture'] != null || copy['files'] != null || copy['text'] != null;
  }

  @override
  Future<void> secure({required bool on}) async => did.add('secure $on');
  @override
  Stream<PhoneSays> get says => talk.stream;
}

void main() {
  late ToldCore core;
  late FakePhone phone;
  late FakePaste paste;
  late List<Override> overrides;
  setUp(() {
    core = ToldCore();
    overrides = [
      phoneExtrasProvider.overrideWithValue(phone = FakePhone()),
      pasteProvider.overrideWithValue(paste = FakePaste()),
    ];
  });

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await settle(t);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Finder button(String copy, String label) => find.descendant(
    of: find.ancestor(of: find.text(copy), matching: find.byType(CopyRow)),
    matching: find.bySemanticsLabel(label),
  );

  group('Clipboard', () {
    Future<void> open(WidgetTester t, {Size size = const Size(390, 1400)}) =>
        pumpScreen(t, const ClipboardPage(), core: core, overrides: overrides, size: size);

    testWidgets('pictures', (t) async {
      await shoot(
        t,
        'Clipboard',
        behind(const ClipboardPage()),
        core: core,
        overrides: overrides,
        size: const Size(390, 931),
      );
      await shoot(
        t,
        'PCClipboard',
        const ClipboardPage(),
        core: ToldCore(on: 'pc'),
        overrides: overrides,
        size: const Size(1040, 820),
        dark: false,
      );
    });

    testWidgets('everywhere', (t) async {
      await everywhere(t, () => const ClipboardPage(), overrides: overrides);
      await everywhere(
        t,
        () => const ClipboardPage(),
        core: FakeCore.empty,
        overrides: overrides,
        sizes: const [Size(320, 640), Size(1000, 700)],
      );
    });

    testWidgets('the filters', (t) async {
      await open(t);
      expect(find.byType(CopyRow), findsNWidgets(5));
      await tapText(t, 'Pictures');
      expect(find.byType(CopyRow), findsOneWidget);
      await tapText(t, 'Files');
      expect(find.text('Budget.xlsx and 2 more'), findsOneWidget);
      expect(find.byType(CopyRow), findsOneWidget);
      await tapText(t, 'Pinned');
      expect(find.text('DE12 3456 0000 1234'), findsOneWidget);
      expect(find.byType(CopyRow), findsOneWidget);
      await t.drag(find.text('Pinned'), const Offset(-300, 0));
      await settle(t);
      await tapText(t, 'Links');
      expect(find.text('walks.example/cabin'), findsOneWidget);
    });

    testWidgets('copying again: text, a picture, and what does not go', (t) async {
      await open(t);
      await t.tap(button('14 Mill Lane, Northbridge', 'Copy'));
      await settle(t);
      expect(paste.got, {'text': '14 Mill Lane, Northbridge'});
      expect(find.text('Copied'), findsOneWidget);
      await t.tap(button('Picture', 'Copy'));
      await settle(t);
      expect(phone.puts.single['picture'], isNotNull);
      await tapText(t, 'Meet at the bakery, 14 Mill Lane, at eight');
      expect(core.last<CopyThing>().id, 'copy1');
    });

    testWidgets('pin and unpin', (t) async {
      await open(t);
      await t.tap(button('walks.example/cabin', 'Pin'));
      await settle(t);
      expect(core.story.things['copy5']!.pinned, isTrue);
      await t.tap(button('walks.example/cabin', 'Unpin'));
      await settle(t);
      expect(core.story.things['copy5']!.pinned, isFalse);
    });

    testWidgets('searching', (t) async {
      await open(t);
      await t.tap(find.bySemanticsLabel('Search'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'mill');
      await settle(t);
      expect(find.byType(CopyRow), findsNWidgets(2));
      await t.enterText(find.byType(TextField), 'zebra');
      await settle(t);
      expect(find.text('Nothing like that'), findsOneWidget);
      await tapText(t, 'Search everything');
      expect(find.text('/search?q=zebra'), findsOneWidget);
      await open(t);
    });

    testWidgets('several in order, the way they were tapped', (t) async {
      await open(t);
      await tapText(t, 'Paste several in order');
      expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
      for (final name in [
        'walks.example/cabin',
        '14 Mill Lane, Northbridge',
        'DE12 3456 0000 1234',
      ]) {
        await tapText(t, name);
      }
      await tapText(t, '14 Mill Lane, Northbridge');
      await tapText(t, 'Paste these in order');
      expect(core.last<PasteInOrder>().ids, ['copy5', 'copy6']);
      expect(paste.got!['text'], contains('walks.example'));
      expect(find.text('2 to paste in order'), findsOneWidget);
      await tapText(t, 'Stop');
      expect(find.textContaining('to paste in order'), findsNothing);
    });

    testWidgets('one copy: its note, kept in the chat, removed', (t) async {
      await open(t);
      await tapText(t, '14 Mill Lane, Northbridge');
      await t.enterText(find.byType(TextField), 'the bakery');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      expect(core.story.things['copy2']!.note, 'the bakery');
      await tapText(t, 'Keep it in the chat');
      expect(core.story.things['copy2']!.kind, 'text');
      expect(core.story.things['copy2']!.f['until'], isNull);
      await tapText(t, 'walks.example/cabin');
      await tapText(t, 'Remove');
      expect(core.last<Remove>().ids, ['copy5']);
      expect(find.text('walks.example/cabin'), findsNothing);
    });

    testWidgets('what is never kept', (t) async {
      await open(t);
      await tapText(t, 'Skip passwords');
      expect(core.now.on('clip_skip_secrets'), isFalse);
      expect(find.text('3 apps'), findsOneWidget);
      await tapText(t, 'Ignore some apps');
      await t.tap(iconButton('Stop ignoring Bitwarden'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'My bank');
      await t.tap(iconButton('Add it'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'my BANK');
      await t.tap(iconButton('Add it'));
      await settle(t);
      expect(core.now.settings['clip_ignore'], ['KeePassXC', '1Password', 'My bank']);
    });

    testWidgets('it says when copies are not seen', (t) async {
      core = ToldCore(on: 'pc')..still();
      await core.run(const Setting('clip_watch', false));
      await open(t);
      await tapText(t, 'Copies made here are not kept');
      expect(core.now.on('clip_watch'), isTrue);
      core.become((s) => s.copyWith(clip: s.clip!.copyWith(problem: 'wayland')));
      await settle(t);
      expect(find.text('This desktop does not let yfme see copies'), findsOneWidget);
      expect(find.textContaining('Press Ctrl Shift V'), findsOneWidget);
    });
  });

  group('Phone extras', () {
    Future<void> open(WidgetTester t) =>
        pumpScreen(t, const ExtrasPage(), core: core, overrides: overrides);

    ToldCore iphone() =>
        ToldCore()..become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));

    testWidgets('pictures', (t) async {
      await shoot(t, 'Extras', behind(const ExtrasPage()), core: core, overrides: overrides);
      await shoot(
        t,
        'Extras-iphone',
        behind(const ExtrasPage()),
        core: iphone(),
        overrides: overrides,
      );
    });

    testWidgets('everywhere', (t) async {
      phone.now = {
        for (final e in Extra.values) e: const ExtraState(missing: Missing.notifications),
      };
      for (final make in [ToldCore.new, iphone, () => ToldCore(on: 'pc')]) {
        await everywhere(t, () => const ExtrasPage(), core: make, overrides: overrides);
      }
    });

    testWidgets('a phone shows only its own side', (t) async {
      await open(t);
      expect(find.byType(YfSegmented<bool>), findsNothing);
      expect(find.text('Floating bubble'), findsOneWidget);
      expect(find.text('Share sheet'), findsNothing);
      core = iphone();
      await open(t);
      expect(find.byType(YfSegmented<bool>), findsNothing);
      expect(find.text('Floating bubble'), findsNothing);
      expect(find.text('Share sheet'), findsOneWidget);
    });

    testWidgets('a computer shows both, to read', (t) async {
      core = ToldCore(on: 'pc');
      await open(t);
      expect(find.byType(YfSwitchRow), findsNothing);
      await tapText(t, 'iPhone');
      expect(find.text('Share sheet'), findsOneWidget);
      expect(phone.did, isEmpty);
    });

    testWidgets('each switch goes to the phone, and to the setting it has', (t) async {
      await open(t);
      await tapText(t, 'Floating bubble');
      expect(phone.did.last, 'turn bubble false');
      expect(core.now.on('bubble'), isFalse);
      await tapText(t, 'Quick tile');
      expect(phone.did.last, 'turn tile false');
      await tapText(t, 'One-time codes to my PC');
      expect(phone.did.last, 'turn codes true');
      expect(core.now.on('codes_to_pc'), isTrue);
      await tapText(t, 'Keep up in the background');
      expect(core.now.on('background'), isFalse);
      await tapText(t, 'Clipboard keyboard');
      expect(phone.did.last, 'settings keyboard');
    });

    testWidgets('a switch that cannot go on says what is missing', (t) async {
      for (final m in Missing.values) {
        phone
          ..now = const {}
          ..refuses = m;
        await open(t);
        await tapText(t, 'One-time codes to my PC');
        expect(find.text(m.text), findsOneWidget, reason: m.name);
        expect(core.now.on('codes_to_pc'), isFalse);
        if (m.fix != null) {
          await tapText(t, m.fix!);
          expect(phone.did.last, 'settings ${m.page}');
        }
      }
    });

    testWidgets('it looks again after the settings', (t) async {
      phone.now = const {};
      await open(t);
      YfSwitchRow row() => t.widget(
        find.ancestor(of: find.text('Floating bubble'), matching: find.byType(YfSwitchRow)),
      );
      expect(row().value, isFalse);
      phone.now = const {Extra.bubble: ExtraState(on: true)};
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await settle(t);
      expect(row().value, isTrue);
    });

    testWidgets('widgets say how', (t) async {
      core = iphone();
      await open(t);
      await tapText(t, 'Widgets');
      expect(find.textContaining('Add Widget'), findsOneWidget);
    });
  });

  group('The channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final asked = <MethodCall>[];
    setUp(asked.clear);
    tearDown(() => messenger.setMockMethodCallHandler(PhoneChannel.channel, null));

    test('asks and reads', () async {
      messenger.setMockMethodCallHandler(PhoneChannel.channel, (c) async {
        asked.add(c);
        return switch (c.method) {
          'state' => {
            'bubble': {'on': true, 'missing': null},
            'keyboard': {'on': true, 'missing': 'full_access'},
          },
          'turn' => {'on': false, 'missing': 'something new'},
          'put' => true,
          _ => null,
        };
      });
      final p = PhoneChannel(can: true);
      final s = await p.state();
      expect(s.keys, [Extra.bubble, Extra.keyboard]);
      expect(s[Extra.keyboard]!.missing, Missing.fullAccess);
      expect((await p.turn(Extra.codes, on: true)).missing, Missing.unknown);
      expect(asked.last.arguments, {'what': 'codes', 'on': true});
      expect(await p.put(const {'picture': '/a.png'}), isTrue);
      for (final m in Missing.values) {
        expect(Missing.of(m.code), m);
      }
    });

    test('without the other side nothing breaks, and a computer does not ask', () async {
      final p = PhoneChannel(can: true);
      expect(await p.state(), isEmpty);
      expect((await p.turn(Extra.tile, on: true)).on, isFalse);
      messenger.setMockMethodCallHandler(PhoneChannel.channel, (c) async {
        asked.add(c);
        return null;
      });
      expect(await PhoneChannel(can: false).put(const {'text': 'x'}), isFalse);
      expect(asked, isEmpty);
    });

    test('what the phone tells reaches the core', () async {
      final phone = FakePhone();
      final core = ToldCore()..still();
      final routes = <String>[];
      final rest = ['copy5', null];
      final sub = followPhone(phone, core, open: routes.add, next: () => rest.removeAt(0));
      Future<void> say(PhoneSays s) async {
        phone.talk.add(s);
        await pumpEventQueue();
      }

      await say(const PhoneCopied({'text': 'hello there'}));
      expect(core.now.clip!.text, 'hello there');
      await say(const PhoneCode('482913'));
      expect(core.now.clip!.text, 'hello there');
      await core.run(const Setting('codes_to_pc', true));
      await say(const PhoneCode('482913'));
      expect(core.now.clip!.text, '482913');
      await say(const PhoneCode('two words'));
      expect(core.now.clip!.text, '482913');
      await say(const PhonePasted());
      expect(phone.puts.single['text'], contains('walks.example'));
      await say(const PhonePasted());
      expect(phone.puts, hasLength(1));
      await say(const PhoneOpens('/drop'));
      await say(const PhoneOpens('https://example.org'));
      expect(routes, ['/drop']);
      await sub.cancel();
      Clock.reset();
    });

    test('several in order', () {
      final box = ProviderContainer();
      addTearDown(box.dispose);
      final order = box.read(pasteOrderProvider.notifier)..start(['a', 'b']);
      expect([order.next(), order.next(), order.next()], ['b', null, null]);
    });
  });
}
