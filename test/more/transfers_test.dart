import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/storage.dart';
import 'package:yfme/more/transfers.dart';
import 'package:yfme/more/twice.dart';
import 'package:yfme/ui/amounts.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/told.dart';

void main() {
  late ToldCore core;
  setUp(() => core = ToldCore());

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Transfer of(String id) => core.now.transfers.firstWhere((t) => t.id == id);

  group('Moving now', () {
    testWidgets('pictures', (t) async {
      await shoot(
        t,
        'Transfers',
        behind(const TransfersPage()),
        core: core,
        size: const Size(390, 977),
      );
    });

    testWidgets('small and large', (t) async {
      await squeeze(
        t,
        ({required size, required text, required dark}) =>
            pumpScreen(t, const TransfersPage(), core: core, size: size, text: text, dark: dark),
      );
      checkButtons(t);
    });

    testWidgets('all of them pause and go on', (t) async {
      await pumpScreen(t, const TransfersPage(), core: core);
      expect(find.text('112 MB/s'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Pause all'));
      await settle(t);
      expect(core.now.paused, isTrue);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('48 GB to Desk PC, paused at 62%'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Go on with all'));
      await settle(t);
      expect(core.now.paused, isFalse);
    });

    testWidgets('one pauses and goes on', (t) async {
      await pumpScreen(t, const TransfersPage(), core: core);
      await t.tap(find.bySemanticsLabel('Pause').first);
      await settle(t);
      expect(of('holiday').state, TransferState.paused);
      await t.tap(find.bySemanticsLabel('Go on'));
      await settle(t);
      expect(of('holiday').state, TransferState.moving);
    });

    testWidgets('what waits can go now, what failed has its button', (t) async {
      await pumpScreen(t, const TransfersPage(), core: core);
      await tapText(t, 'Now');
      expect(core.last<SendAnyway>().id, 'photos36');
      await tapText(t, 'Sign in');
      expect(find.text('/sites'), findsOneWidget);
    });

    testWidgets('each reason and its way out', (t) async {
      void why(TransferState state, String? why) => core.become(
        (s) => s.copyWith(
          transfers: [
            for (final t in s.transfers)
              if (t.id == 'holiday') t.copyWith(state: state, why: why),
          ],
        ),
      );
      await pumpScreen(t, const TransfersPage(), core: core);
      for (final (state, code, text, button) in const [
        (TransferState.waiting, 'battery', 'Waiting for the charger', 'Now'),
        (TransferState.waiting, 'relay', 'Waiting for a direct way', 'Send it anyway'),
        (TransferState.waiting, 'asleep', 'Waiting for Desk PC to wake', null),
        (TransferState.failed, 'disk_full', 'The disk is full', 'Free space'),
        (TransferState.failed, 'changed', 'moved or changed', 'Try again'),
        (TransferState.failed, 'something new', 'did not work', 'Try again'),
      ]) {
        why(state, code);
        await settle(t);
        expect(find.textContaining(text), findsOneWidget, reason: code);
        if (button != null) expect(find.text(button), findsOneWidget, reason: code);
      }
      await tapText(t, 'Try again');
      expect(core.last<RetryMove>().id, 'holiday');
    });

    testWidgets('quiet when nothing moves', (t) async {
      core.become((s) => s.copyWith(transfers: []));
      await pumpScreen(t, const TransfersPage(), core: core);
      expect(find.text('All quiet'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause all'), findsNothing);
      expect(find.text('Done today'), findsNothing);
    });

    testWidgets('the two switches, and a tap opens the thing', (t) async {
      await pumpScreen(t, const TransfersPage(), core: core);
      await tapText(t, 'Big things on Wi-Fi only');
      expect(core.now.on('big_on_wifi'), isFalse);
      await tapText(t, 'Pause when battery is low');
      expect(core.now.on('pause_low_battery'), isFalse);
      await tapText(t, 'Rent contract.pdf');
      expect(find.text('/thing/contract'), findsOneWidget);
    });
  });

  group('Space', () {
    testWidgets('pictures', (t) async {
      await shoot(
        t,
        'Storage',
        behind(const StoragePage()),
        core: core,
        size: const Size(390, 917),
      );
    });

    testWidgets('small and large', (t) async {
      await squeeze(
        t,
        ({required size, required text, required dark}) =>
            pumpScreen(t, const StoragePage(), core: core, size: size, text: text, dark: dark),
      );
      checkButtons(t);
    });

    testWidgets('the numbers add up', (t) async {
      await pumpScreen(t, const StoragePage(), core: core);
      double n(String s) => double.parse(s.split(' ').first);
      final parts = ['9.1 GB', '4.8 GB', '2.9 GB', '0.4 GB'];
      for (final x in parts) {
        expect(find.text(x), findsOneWidget);
      }
      expect(parts.fold(0.0, (a, b) => a + n(b)), closeTo(17.2, 1e-9));
    });

    test('rounded parts add up to the rounded whole', () {
      const gb = 1024 * 1024 * 1024;
      for (final list in [
        [gb ~/ 3, gb ~/ 3, gb ~/ 3],
        [1.04 * gb, 1.04 * gb, 1.04 * gb, 1.04 * gb],
        [101 * gb, 50.4 * gb, 50.4 * gb, 0],
        [0, 0],
        [900, 80],
      ]) {
        final parts = [for (final x in list) x.toInt()];
        final all = parts.fold(0, (a, b) => a + b);
        final said = partsText(parts).fold(0.0, (a, s) => a + double.parse(s.split(' ').first));
        expect(said, closeTo(double.parse(sizeText(all).split(' ').first), 1e-9), reason: '$list');
      }
    });

    testWidgets('small, recent or all, and how small', (t) async {
      await pumpScreen(t, const StoragePage(), core: core);
      expect(find.text('Anything up to 5 GB is copied here.'), findsOneWidget);
      await t.drag(find.byType(Slider), const Offset(160, 0));
      await settle(t);
      expect(core.now.me.keep.upTo, greaterThan(5 * 1024 * 1024 * 1024));
      await tapText(t, 'Recent');
      expect(core.now.me.keep.mode, KeepMode.recent);
      await tapText(t, 'All');
      expect(find.text('Needs 2.1 TB, so it won’t fit on this phone.'), findsOneWidget);
    });

    testWidgets('a limit', (t) async {
      await pumpScreen(t, const StoragePage(), core: core);
      await tapText(t, 'Space it may use');
      await tapText(t, '20 GB');
      expect(core.now.me.keep.limit, 20 * 1024 * 1024 * 1024);
      expect(find.text('Up to 20 GB'), findsOneWidget);
    });

    testWidgets('freeing says how much went, and says why nothing did', (t) async {
      await pumpScreen(t, const StoragePage(), core: core);
      await tapText(t, 'Free up');
      expect(find.text('6.2 GB freed'), findsOneWidget);
      expect(find.text('Nothing to free'), findsOneWidget);

      core = ToldCore()..fails = const AppFailure('no_copy');
      await pumpScreen(t, const StoragePage(), core: core);
      await tapText(t, 'Free up');
      expect(find.textContaining('No connected device has all of it'), findsOneWidget);
    });

    testWidgets('what is there twice becomes one', (t) async {
      await pumpScreen(t, const StoragePage(), core: core);
      expect(find.text('320 MB'), findsOneWidget);
      await tapText(t, '14 things saved twice');
      expect(find.text('Saved twice'), findsOneWidget);
      await tapText(t, 'Keep one of each');
      expect(core.last<Remove>().ids, hasLength(14));
      expect(find.textContaining('saved twice'), findsNothing);
    });

    test('nothing goes that has a file of its own, or a note', () {
      Thing thing(String id, List<String> roots, [Map<String, Object?> more = const {}]) => Thing(
        id: id,
        kind: 'photo',
        at: DateTime(2026),
        f: {
          'files': [
            for (final r in roots) {'role': 'main', 'root': r, 'name': '$r.jpg', 'size': 5},
          ],
          ...more,
        },
      );
      List<String> gone(List<Thing> g) => [for (final t in later(g)) t.id];
      expect(
        gone([
          thing('a', ['x']),
          thing('b', ['x']),
        ]),
        ['b'],
      );
      expect(
        gone([
          thing('a', ['x']),
          thing('b', ['x', 'y']),
        ]),
        isEmpty,
      );
      expect(
        gone([
          thing('a', ['x']),
          thing('b', ['x'], {'pinned': 1}),
        ]),
        ['a'],
      );
      expect(
        gone([
          thing('a', ['x'], {'note': 'one'}),
          thing('b', ['x'], {'note': 'two'}),
        ]),
        isEmpty,
      );
    });

    testWidgets('a count that fails says so and tries again', (t) async {
      final broken = _Broken();
      await pumpScreen(t, const StoragePage(), core: broken);
      expect(find.text('It could not be counted'), findsOneWidget);
      broken.good = true;
      await tapText(t, 'Try again');
      expect(find.text('17.2 GB'), findsOneWidget);
      expect(find.byType(YfEmpty), findsNothing);
    });
  });
}

class _Broken extends ToldCore {
  bool good = false;
  @override
  Future<Map<String, Object?>> ask(Ask a) async =>
      good || a.name != 'storage' ? super.ask(a) : throw const AppFailure('unknown');
}
