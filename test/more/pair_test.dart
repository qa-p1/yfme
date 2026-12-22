import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/pair.dart';
import 'package:yfme/system/scanner.dart';
import 'package:yfme/ui/digits_card.dart';
import 'package:yfme/ui/qr_card.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

class _Scanner implements CodeScanner {
  _Scanner({this.can = true});
  @override
  final bool can;
  late ValueChanged<String> code;
  late ValueChanged<ScanProblem> problem;
  int opened = 0;

  @override
  Widget view({
    required ValueChanged<String> onCode,
    required ValueChanged<ScanProblem> onProblem,
  }) {
    code = onCode;
    problem = onProblem;
    return const Center(
      child: SizedBox.square(
        dimension: 200,
        child: QrCard(data: 'https://qa-p1.github.io/yfme/#p=eyJ2IjoxLCJpZ'),
      ),
    );
  }

  @override
  Future<void> openSettings() async => opened++;
}

void main() {
  late _Scanner scanner;
  late ToldCore core;
  setUp(() {
    scanner = _Scanner();
    core = ToldCore();
  });

  Widget page({String? tab, bool can = true}) => ProviderScope(
    overrides: [
      scannerProvider.overrideWithValue(scanner = _Scanner(can: can)),
      coreProvider.overrideWithValue(core),
    ],
    child: behind(PairPage(tab: tab)),
  );
  const wide = Size(1280, 820);

  testWidgets('pictures', (t) async {
    await shoot(t, 'Pair', page(), core: core);
    await shoot(t, 'Pair-show', page(tab: 'show'), core: core, light: false);
    await shoot(t, 'Pair-type', page(tab: 'type'), core: core, light: false);
    core = ToldCore(on: 'pc', empty: true);
    await shoot(t, 'PCPair', page(), core: core, size: wide);
  });

  testWidgets('small and large', (t) async {
    for (final tab in ['scan', 'show', 'type']) {
      await squeeze(
        t,
        ({required size, required text, required dark}) => pumpScreen(
          t,
          page(tab: tab),
          core: core,
          size: size,
          text: text,
          dark: dark,
        ),
      );
      checkButtons(t);
    }
    for (final w in [860.0, 1920.0]) {
      await pumpScreen(t, page(), core: core, size: Size(w, 700), text: 1.6);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('a code that is read pairs, and a foreign one says so', (t) async {
    await pumpScreen(t, page(), core: core);
    scanner.code('https://example.org/');
    await settle(t);
    expect(find.text('That is not a yfme code.'), findsOneWidget);
    scanner.code('https://qa-p1.github.io/yfme/#p=abc');
    await settle(t);
    expect(core.last<Join>().link, contains('#p=abc'));
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('an old code that is read says so', (t) async {
    await pumpScreen(t, page(), core: core);
    core.fails = const AppFailure('old_code');
    scanner.code('https://qa-p1.github.io/yfme/#p=old');
    await settle(t);
    expect(find.textContaining('too old'), findsOneWidget);
  });

  testWidgets('without the camera the digits are typed', (t) async {
    await pumpScreen(t, page(), core: core);
    scanner.problem(ScanProblem.refused);
    await settle(t);
    expect(find.byType(DigitsCard), findsOneWidget);
    await t.tap(find.text('yfme may not use the camera'));
    expect(scanner.opened, 1);
  });

  testWidgets('digits go to the device that was picked; wrong ones say so, three times', (t) async {
    await pumpScreen(t, page(tab: 'type'), core: core);
    final box = find.byType(TextField);
    await t.enterText(box, '111111');
    await settle(t);
    expect(find.textContaining('Pick the device'), findsOneWidget);
    expect(core.told.whereType<JoinCode>(), isEmpty);

    await t.tap(find.text('Desk PC'));
    await settle(t);
    expect(find.text('Code from Desk PC'), findsOneWidget);
    for (var i = 1; i <= 3; i++) {
      await t.enterText(box, '11111$i');
      await settle(t);
      expect(find.textContaining(i < 3 ? 'That code is wrong' : 'three times'), findsOneWidget);
      expect(t.widget<TextField>(box).controller!.text, isEmpty);
    }
    await t.enterText(box, '730462');
    await settle(t);
    expect(core.last<JoinCode>().device, 'pc');
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('the code is there only while it is seen, and is made again when it is old', (
    t,
  ) async {
    await pumpScreen(t, page(), core: core);
    expect(core.now.offer, isNull);
    await t.tap(find.text('Show my code'));
    await settle(t);
    expect(t.widget<QrCard>(find.byType(QrCard)).data, core.now.offer!.link);
    expect(find.text('Or type 730 462 there'), findsOneWidget);
    await t.pump(const Duration(minutes: 5));
    await settle(t);
    expect(core.told.whereType<ShowOffer>(), hasLength(2));
    await t.tap(find.text('Type code'));
    await settle(t);
    expect(core.now.offer, isNull);
  });

  testWidgets('without a camera there is no Scan, and leaving takes the code back', (t) async {
    await pumpScreen(t, page(can: false), core: core);
    expect(find.text('Scan'), findsNothing);
    expect(core.now.offer, isNotNull);
    await t.tap(find.bySemanticsLabel('Back'));
    await settle(t);
    expect(core.told.last, const HideOffer());
  });

  testWidgets('nobody near says what to do', (t) async {
    core.become((s) => s.copyWith(nearby: []));
    await pumpScreen(t, page(tab: 'type'), core: core);
    expect(find.text('Looking on this Wi-Fi'), findsOneWidget);
    await t.enterText(find.byType(TextField), '730462');
    await settle(t);
    expect(find.textContaining('No device shows a code'), findsOneWidget);
  });

  testWidgets('a computer shows its code, and starts without a phone', (t) async {
    core = ToldCore(on: 'pc', empty: true);
    await pumpScreen(t, page(), core: core, size: wide);
    expect(find.text('Type 730 462 on the phone'), findsOneWidget);
    await t.tap(find.text('No other device yet?'));
    await settle(t);
    expect(core.now.setUp, isTrue);
    expect(find.text('/first'), findsOneWidget);
  });

  testWidgets('a computer types the code of another one', (t) async {
    core = ToldCore(on: 'pc');
    await pumpScreen(t, page(), core: core, size: wide);
    await t.tap(find.text('Does the other one show a code?'));
    await settle(t);
    await t.tap(find.text('Desk PC'));
    await settle(t);
    await t.enterText(find.byType(TextField), '000000');
    await settle(t);
    expect(find.textContaining('That code is wrong'), findsOneWidget);
    await t.enterText(find.byType(TextField), '730462');
    await settle(t);
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('Continue goes to the chat when there is one', (t) async {
    core = ToldCore(on: 'pc');
    await pumpScreen(t, page(), core: core, size: wide);
    await t.tap(find.text('Continue'));
    await settle(t);
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('two chats become one only when the person says so', (t) async {
    core = ToldCore(empty: true)..still();
    await core.drop(const Drop(text: 'mine'));
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Yfme(core: core, first: '/pair?tab=type'));
    await settle(t);
    await t.tap(find.text('Desk PC'));
    await settle(t);
    await t.enterText(find.byType(TextField), '730462');
    await settle(t);
    expect(find.text('Put both chats together?'), findsOneWidget);
    expect(core.now.devices, isEmpty);
    await t.tap(find.text('Put them together'));
    await settle(t);
    expect(core.last<AnswerJoin>().together, isTrue);
    expect(core.now.devices, isNotEmpty);
    expect(core.story.things.values.any((x) => x.words == 'mine'), isTrue);
    expect(find.byType(PairPage), findsNothing);
  });
}
