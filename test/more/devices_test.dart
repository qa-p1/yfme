import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/clock_note.dart';
import 'package:yfme/more/device.dart';
import 'package:yfme/more/devices.dart';
import 'package:yfme/ui/device_card.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/told.dart';

void main() {
  late ToldCore core;
  setUp(() => core = ToldCore());
  const wide = Size(1280, 820);

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Finder row(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(YfSwitchRow));

  group('My devices', () {
    testWidgets('pictures', (t) async {
      await shoot(t, 'Devices', behind(const DevicesPage()), core: core);
      final pc = ToldCore(on: 'pc');
      t.view
        ..physicalSize = wide
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: Yfme(core: pc..still(), first: '/devices'),
        ),
      );
      await settle(t);
      await save(t, key, 'PCDevices-light');
    });

    test('which clock looks wrong', () {
      Device d(String id, int minutes, {LinkWay way = LinkWay.nearby}) =>
          Device(id: id, name: id.toUpperCase(), way: way, clock: minutes * 60000);
      expect(sayClocks([d('a', 4), d('b', -5)]), isNull);
      expect(sayClocks([d('a', 700, way: LinkWay.none)]), isNull, reason: 'nobody asked it now');
      expect(
        sayClocks([d('a', 12)]),
        'The clock of A is 12 minutes ahead of this one. Look which of them is right.',
      );
      expect(
        sayClocks([d('a', -180), d('b', 0)]),
        'The clock of A looks wrong. It is 3 hours behind.',
      );
      expect(sayClocks([d('a', -180), d('b', 0)], only: 'b'), isNull);
      expect(
        sayClocks([d('a', 1440 * 365), d('b', 1440 * 365 + 1)]),
        contains('this device looks wrong'),
      );
    });

    testWidgets('a clock that is wrong is said on both pages', (t) async {
      core.become(
        (s) => s.copyWith(
          devices: [for (final d in s.devices) d.id == 'pc' ? d.copyWith(clock: 20 * 60000) : d],
        ),
      );
      await pumpScreen(t, const DevicesPage(), core: core);
      expect(find.textContaining('looks wrong'), findsOneWidget);
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      expect(find.textContaining('20 minutes ahead'), findsOneWidget);
    });

    testWidgets('small and large', (t) async {
      await squeeze(
        t,
        ({required size, required text, required dark}) =>
            pumpScreen(t, const DevicesPage(), core: core, size: size, text: text, dark: dark),
      );
      checkButtons(t);
      for (final w in [860.0, 1920.0]) {
        await pumpScreen(t, const DevicesPage(), core: core, size: Size(w, 700), text: 1.6);
        expect(t.takeException(), isNull);
      }
      checkButtons(t);
    });

    testWidgets('a tap opens a device, the plus adds one', (t) async {
      await pumpScreen(t, const DevicesPage(), core: core);
      await tapText(t, 'Desk PC');
      expect(find.text('/devices/pc'), findsOneWidget);
      await pumpScreen(t, const DevicesPage(), core: core);
      await t.tap(find.bySemanticsLabel('Add a device'));
      await settle(t);
      expect(find.text('/pair'), findsOneWidget);
    });

    testWidgets('who is behind is named, and leads to what is moving', (t) async {
      core.become(
        (s) => s.copyWith(
          devices: [for (final d in s.devices) d.id == 'pc' ? d.copyWith(waiting: 3) : d],
        ),
      );
      await pumpScreen(t, const DevicesPage(), core: core);
      expect(find.text('Every device is up to date'), findsNothing);
      expect(find.text('3 things on the way'), findsOneWidget);
      await tapText(t, 'Desk PC still catching up');
      expect(find.text('/transfers'), findsOneWidget);
    });

    testWidgets('one device alone is asked to get another', (t) async {
      core = ToldCore(empty: true);
      await pumpScreen(t, const DevicesPage(), core: core);
      await tapText(t, 'Only this device so far');
      expect(find.text('/pair'), findsOneWidget);
    });

    testWidgets('away from home, with an own relay', (t) async {
      await pumpScreen(t, const DevicesPage(), core: core);
      await tapText(t, 'Away from home');
      await t.enterText(find.byType(TextField), 'relay');
      await tapText(t, 'Use this relay');
      expect(find.textContaining('looks like https://'), findsOneWidget);
      expect(core.now.settings['relay'], '');
      await t.enterText(find.byType(TextField), 'https://relay.example.org');
      await tapText(t, 'Use this relay');
      expect(core.now.settings['relay'], 'https://relay.example.org');
      await t.tap(row('Connect outside your own network'));
      await settle(t);
      expect(core.now.on('away'), isFalse);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Off. Devices meet on your own Wi-Fi only'), findsOneWidget);
    });

    testWidgets('a computer becomes a Home device', (t) async {
      core = ToldCore(on: 'pc');
      await pumpScreen(t, const DevicesPage(), core: core, size: wide);
      await t.tap(row('Make this computer one too'));
      await settle(t);
      expect(core.now.me.home, isTrue);
      expect(find.byType(HomePill), findsNWidgets(2));
    });
  });

  group('One device', () {
    testWidgets('pictures', (t) async {
      await shoot(
        t,
        'Device',
        behind(const DevicePage(device: 'pc')),
        core: core,
        size: const Size(390, 1018),
      );
    });

    testWidgets('small and large', (t) async {
      for (final id in ['pc', 'phone', 'ipad', 'nobody']) {
        await squeeze(
          t,
          ({required size, required text, required dark}) => pumpScreen(
            t,
            DevicePage(device: id),
            core: core,
            size: size,
            text: text,
            dark: dark,
          ),
        );
        checkButtons(t);
      }
    });

    testWidgets('each switch is kept', (t) async {
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      for (final (title, name) in const [
        ('Clipboard', 'clip'),
        ('Photos and reels', 'photos'),
        ('Files of any size', 'files'),
        ('Reminders', 'rings'),
      ]) {
        final was = core.now.device('pc')!.takes(name);
        await t.ensureVisible(row(title));
        await t.tap(row(title));
        await settle(t);
        expect(core.now.device('pc')!.takes(name), !was, reason: name);
      }
      await t.ensureVisible(row('Make this the Home device'));
      await t.tap(row('Make this the Home device'));
      await settle(t);
      expect(core.now.device('pc')!.home, isTrue);
    });

    testWidgets('something opens on it, and it rings', (t) async {
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      await tapText(t, 'Open on it');
      await tapText(t, 'One-pot tomato pasta, 15 minutes');
      expect(core.last<DoOn>().what, {'t': 'open', 'thing': 'pasta'});
      await tapText(t, 'Ring it');
      expect(core.last<DoOn>().what['t'], 'ring');
      expect(find.text('Desk PC rings now'), findsOneWidget);
    });

    testWidgets('what is opened there can be searched', (t) async {
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      await tapText(t, 'Open on it');
      await t.enterText(find.byType(TextField), 'dough');
      await settle(t);
      await tapText(t, 'Pizza dough');
      expect(core.last<DoOn>().what['thing'], 'dough');
    });

    testWidgets('one that sleeps says so', (t) async {
      await pumpScreen(t, const DevicePage(device: 'ipad'), core: core);
      await tapText(t, 'Ring it');
      expect(core.told, isEmpty);
      expect(find.textContaining('iPad is asleep'), findsOneWidget);
    });

    testWidgets('its name and its space', (t) async {
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      await tapText(t, 'Rename');
      await t.enterText(find.byType(TextField), '  ');
      await settle(t);
      expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
      await t.enterText(find.byType(TextField), 'Office PC');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      expect(core.now.device('pc')!.name, 'Office PC');

      await tapText(t, 'Space it may use');
      await tapText(t, '100 GB');
      expect(core.now.device('pc')!.keep.limit, 100 * 1024 * 1024 * 1024);
      await tapText(t, 'All');
      expect(core.now.device('pc')!.keep.mode, KeepMode.all);
    });

    testWidgets('this one opens Space, and cannot be removed here', (t) async {
      await pumpScreen(t, const DevicePage(device: 'phone'), core: core);
      expect(find.textContaining('Lost it?'), findsNothing);
      await tapText(t, 'Space it may use');
      expect(find.text('/storage'), findsOneWidget);
    });

    testWidgets('removing asks once and names it', (t) async {
      await pumpScreen(t, const DevicePage(device: 'pc'), core: core);
      await tapText(t, 'Lost it? Remove Desk PC');
      expect(find.text('Remove Desk PC?'), findsOneWidget);
      await tapText(t, 'Keep it');
      expect(core.now.device('pc'), isNotNull);
      await tapText(t, 'Lost it? Remove Desk PC');
      await tapText(t, 'Remove Desk PC');
      expect(core.told.whereType<RemoveDevice>().single.id, 'pc');
      expect(core.now.device('pc'), isNull);
      expect(find.text('/devices'), findsOneWidget);
    });
  });
}
