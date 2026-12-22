import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/days.dart';
import 'package:yfme/find/tiles.dart';

import '../support/checks.dart';
import '../support/pump.dart';

void main() {
  late FakeCore core;
  setUp(() => core = FakeCore.full()..still());

  Future<void> show(WidgetTester t, {DateTime? day, Size size = const Size(390, 1500)}) =>
      pumpScreen(
        t,
        DaysPage(day: day),
        core: core,
        size: size,
      );
  Finder day(String label) => find.bySemanticsLabel(RegExp('^$label, '));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  final saturday = DateTime(2026, 3, 14);

  testWidgets('March 2026 as in the picture', (t) async {
    await show(t, day: saturday);
    expect(find.text('March'), findsOneWidget);
    expect(find.text('Saturday 14 March'), findsOneWidget);
    expect(find.text('9 things'), findsOneWidget);
    expect(find.byType(PictureTile), findsNWidgets(3));
    // The 1st is a Sunday, the last of a week that starts on Monday.
    expect(t.getCenter(day('Sunday 1 March')).dx, greaterThan(300));
    expect(t.getCenter(day('Monday 2 March')).dx, lessThan(90));
    expect(day('Saturday 14 March'), findsOneWidget);
    await tap(t, find.text('9 things'));
    expect(find.byType(PictureTile), findsNWidgets(9));
  });

  testWidgets('a week can start on Sunday', (t) async {
    await core.run(const Setting('week_start', 'sunday'));
    await show(t, day: saturday);
    expect(t.getCenter(day('Sunday 1 March')).dx, lessThan(90));
    expect(weekStartsOnSunday(null, 'US'), isTrue);
    expect(weekStartsOnSunday(null, 'IN'), isTrue);
    expect(weekStartsOnSunday(null, 'DE'), isFalse);
    expect(weekStartsOnSunday('monday', 'US'), isFalse);
    expect(weekStartsOnSunday(null, null), isFalse);
  });

  testWidgets('another day and another month', (t) async {
    await show(t, day: saturday);
    await tap(t, day('Thursday 26 March'));
    expect(find.text('8 things'), findsOneWidget);
    await tap(t, day('Sunday 1 March'));
    expect(find.text('Nothing on this day.'), findsOneWidget);
    await tap(t, button('Month before'));
    expect(find.text('February'), findsOneWidget);
    // The day stays picked until another one is.
    expect(find.text('Sunday 1 March'), findsOneWidget);
    await tap(t, button('Next month'));
    await tap(t, button('Next month'));
    expect(find.text('April'), findsOneWidget);
    await tap(t, find.text('April'));
    await tap(t, button('Year before'));
    await tap(t, button('Year before'));
    await tap(t, find.text('April').last);
    expect(find.text('April 2024'), findsOneWidget);
    await tap(t, day('Tuesday 2 April 2024'));
    expect(find.text('Tuesday 2 April 2024'), findsOneWidget);
    expect(find.byType(PictureTile), findsNWidgets(3));
  });

  testWidgets('one old thing: opened, or let go and brought back', (t) async {
    await show(t, day: saturday);
    expect(find.text('2 years ago'), findsOneWidget);
    await tap(t, find.text('Open'));
    expect(find.text('/thing/shoes'), findsOneWidget);
    await show(t, day: saturday);
    await tap(t, find.text('Let it go'));
    expect((await core.thing('shoes'))!.yes('removed'), isTrue);
    await tap(t, find.text('Bring back'));
    expect((await core.thing('shoes'))!.yes('removed'), isFalse);
  });

  testWidgets('an empty chat has a calendar too', (t) async {
    core = FakeCore.empty();
    await show(t);
    expect(find.text('Nothing on this day.'), findsOneWidget);
    expect(find.text('On this day'), findsNothing);
    expect(find.byIcon(Ph.trash), findsNothing);
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(t, () => DaysPage(day: saturday));
    await everywhere(t, DaysPage.new, core: FakeCore.empty);
    await everywhere(
      t,
      () => DaysPage(day: saturday),
      core: () => FakeCore.full(on: 'pc'),
      sizes: const [Size(860, 700), Size(1920, 1080)],
    );
  });
}
