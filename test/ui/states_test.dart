import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/hold.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/thing/edit.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/ui/button_row.dart';
import 'package:yfme/ui/slider_row.dart';

import '../support/pump.dart';

/// Reads nothing until it is told that it may.
class _Broken extends FakeCore {
  _Broken() : super.of(Story.full(on: 'phone'));
  bool works = false;

  @override
  Future<Thing?> thing(String id) =>
      works ? super.thing(id) : Future.error(const AppFailure('unknown'));
}

void main() {
  final pages = <String, Widget Function(String)>{
    'a thing': (id) => ThingPage(thing: id),
    'what to do with it': (id) => HoldPage(things: [id]),
    'editing it': (id) => EditPage(thing: id),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('$name: gone leads to the Recycle bin', (t) async {
      await pumpScreen(t, page('nobody'));
      expect(find.text('It is not there any more'), findsOneWidget);
      await t.tap(find.text('Look in the bin'));
      await settle(t);
      expect(find.text('/history'), findsOneWidget);
    });

    testWidgets('$name: a failure is not called gone, and can be tried again', (t) async {
      final core = _Broken();
      await pumpScreen(t, page('dough'), core: core);
      expect(find.text('It could not be read'), findsOneWidget);
      expect(find.text('It is not there any more'), findsNothing);
      core.works = true;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.text('It could not be read'), findsNothing);
    });
  }

  Future<void> rows(WidgetTester t, double text) => pumpScreen(
    t,
    Scaffold(
      body: Column(
        children: [
          ButtonRow(
            icon: Ph.trash,
            title: 'Old shopping list',
            button: YfQuietButton(label: 'Bring back', expand: false, onTap: () {}),
          ),
          SliderRow(label: 'Text size', value: 50, onChanged: (_) {}),
        ],
      ),
    ),
    text: text,
  );

  testWidgets('with large letters a button and a slider go below their words', (t) async {
    double below(String a, Finder b) => t.getCenter(b).dy - t.getCenter(find.text(a)).dy;
    await rows(t, 1);
    expect(below('Old shopping list', find.text('Bring back')).abs(), lessThan(3));
    expect(below('Text size', find.byType(Slider)).abs(), lessThan(3));
    await rows(t, 1.6);
    expect(below('Old shopping list', find.text('Bring back')), greaterThan(30));
    expect(below('Text size', find.byType(Slider)), greaterThan(20));
    expect(t.takeException(), isNull);
  });
}
