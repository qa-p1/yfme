import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/search.dart';
import 'package:yfme/ui/hit_row.dart';

import '../support/checks.dart';
import '../support/pump.dart';

/// A core that answers a search only when the test lets it.
class _Slow extends FakeCore {
  _Slow() : super.of(Story.full());
  final waits = <void Function()>[];

  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) async {
    var go = false;
    waits.add(() => go = true);
    while (!go) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return super.find(text, q: q, limit: limit);
  }
}

void main() {
  late FakeCore core;
  setUp(() => core = FakeCore.full());

  Future<void> show(WidgetTester t, {String? text}) => pumpScreen(
    t,
    SearchPage(text: text),
    core: core,
    size: const Size(390, 1100),
  );
  Future<void> write(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await settle(t);
  }

  String field(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).controller!.text;
  bool on(WidgetTester t, String chip) => t
      .widget<YfPress>(find.ancestor(of: find.text(chip), matching: find.byType(YfPress)).first)
      .selected!;

  testWidgets('each result says why it was found', (t) async {
    await show(t);
    expect(find.byType(HitRow), findsNothing);
    await write(t, 'tomato');
    expect(find.text('5 found in 0.04 seconds'), findsOneWidget);
    for (final why in [
      'Said at 0:06: “six hundred grams of tomato”',
      'In the photo: “Tomato 2.40”',
      'Tomatoes, basil, pasta',
      'In the page: “tomato plants need six hours of sun”',
      'Never says tomato, but it’s about it',
    ]) {
      expect(find.bySemanticsLabel(RegExp(RegExp.escape(why))), findsWidgets, reason: why);
    }
    expect(find.text('Means the same'), findsOneWidget);
  });

  testWidgets('"said at 0:06" opens there, and the search is remembered', (t) async {
    await show(t, text: 'tomato');
    await t.tap(find.text('One-pot tomato pasta, 15 minutes'));
    await settle(t);
    expect(find.text('/thing/pasta?ms=6000'), findsOneWidget);
    expect(listOf(core.now.settings['searches'], str).first, 'tomato');
  });

  testWidgets('results change while typing without flicker', (t) async {
    final slow = core = _Slow();
    await show(t);
    await t.enterText(find.byType(TextField), 'tomato');
    await t.pump();
    slow.waits.single();
    await settle(t);
    expect(find.byType(HitRow), findsNWidgets(5));
    await t.enterText(find.byType(TextField), 'tomato pla');
    await t.pump(const Duration(milliseconds: 10));
    // The answer before stays until the next one is there.
    expect(find.byType(HitRow), findsNWidgets(5));
    for (final w in slow.waits) {
      w();
    }
    await settle(t);
    // One says it, two are about it.
    expect(find.byType(HitRow), findsNWidgets(3));
  });

  testWidgets('a sentence becomes chips, which can be taken off', (t) async {
    await show(t);
    await write(t, 'pdf from Desk PC');
    expect(on(t, 'PDF'), isTrue);
    expect(on(t, 'From Desk PC'), isTrue);
    expect(find.text('Rent contract.pdf'), findsOneWidget);
    await t.tap(find.text('PDF'));
    await settle(t);
    // The words went with the chip, the other filter stays.
    expect(field(t), '');
    expect(find.text('PDF'), findsNothing);
    expect(on(t, 'From Desk PC'), isTrue);
    await t.tap(find.text('All'));
    await settle(t);
    expect(find.byType(HitRow), findsNothing);
  });

  testWidgets('the chips narrow what is found', (t) async {
    await show(t, text: 'tomato');
    await t.tap(find.text('Photos'));
    await settle(t);
    expect(find.text('Receipt, market'), findsOneWidget);
    expect(find.text('Shopping'), findsNothing);
    await t.tap(find.text('Photos'));
    await settle(t);
    expect(find.text('Shopping'), findsOneWidget);
    await t.ensureVisible(find.text('This month'));
    await t.tap(find.text('This month'));
    await settle(t);
    expect(find.text('Receipt, market'), findsNothing);
  });

  testWidgets('things I never opened', (t) async {
    await show(t);
    await t.tap(find.text('things I never opened'));
    await settle(t);
    expect(on(t, 'Never opened'), isTrue);
    expect(find.byType(HitRow), findsWidgets);
  });

  testWidgets('nothing found says so and offers to drop it', (t) async {
    await show(t);
    await write(t, 'xylophone lessons');
    expect(find.text('Nothing found'), findsOneWidget);
    await t.tap(find.text('Drop it in the chat'));
    await settle(t);
    expect((await core.things(const Query(), limit: 1)).things.single.words, 'xylophone lessons');
    expect(field(t), '');
  });

  testWidgets('clearing empties it, holding opens Hold', (t) async {
    await show(t, text: 'tomato');
    await t.longPress(find.text('Shopping'));
    await settle(t);
    expect(find.text('/hold/shopping'), findsOneWidget);
    await show(t, text: 'tomato');
    await t.tap(find.byIcon(Ph.x));
    await settle(t);
    expect(find.byType(HitRow), findsNothing);
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(t, () => const SearchPage(text: 'tomato'));
    await everywhere(t, SearchPage.new, core: FakeCore.empty);
  });
}
