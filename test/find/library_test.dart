import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/library.dart';
import 'package:yfme/find/tiles.dart';

import '../support/checks.dart';
import '../support/pump.dart';

void main() {
  late FakeCore core;
  setUp(() => core = FakeCore.full());

  Future<void> show(WidgetTester t, {String? tab, Size size = const Size(390, 1000)}) => pumpScreen(
    t,
    LibraryPage(tab: tab),
    core: core,
    size: size,
  );
  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.pump();
    await t.tap(find.text(text));
    await settle(t);
  }

  testWidgets('five shelves, each with its number', (t) async {
    await show(t);
    expect(find.text('312 reels and videos'), findsOneWidget);
    expect(find.text('0:42'), findsOneWidget);
    await tap(t, 'Photos');
    expect(find.text('2,907 photos'), findsOneWidget);
    await tap(t, 'Files');
    expect(find.text('841 files, 1.9 TB'), findsOneWidget);
    expect(find.text('2.1 MB, on 4 devices'), findsOneWidget);
    expect(find.text('640 MB, on Desk PC'), findsOneWidget);
    await tap(t, 'Links');
    expect(find.text('158 pages, readable offline'), findsOneWidget);
    await tap(t, 'Voice');
    expect(find.text('64 voice notes, all with words'), findsOneWidget);
    expect(find.text('0:38, yesterday'), findsOneWidget);
    expect(find.text('6:40, 2 March'), findsOneWidget);
  });

  testWidgets('a tap opens, holding opens Hold, the glass searches', (t) async {
    await show(t);
    await t.tap(find.byType(PictureTile).first);
    await settle(t);
    expect(find.text('/thing/pasta'), findsOneWidget);
    await show(t);
    await t.longPress(find.byType(PictureTile).first);
    await settle(t);
    expect(find.text('/hold/pasta'), findsOneWidget);
    await show(t, tab: 'files');
    await t.tap(find.text('Budget.xlsx'));
    await settle(t);
    expect(find.text('/thing/budget'), findsOneWidget);
    await show(t);
    await t.tap(find.byIcon(Ph.magnifyingGlass));
    await settle(t);
    expect(find.text('/search'), findsOneWidget);
  });

  testWidgets('it is sorted by size and by name', (t) async {
    await show(t, tab: 'files');
    Future<void> sort(String by) async {
      await t.tap(find.bySemanticsLabel(RegExp('^Sort, now')));
      await settle(t);
      await t.tap(find.text(by));
      await settle(t);
    }

    Thing first() => t.widgetList<ThingRow>(find.byType(ThingRow)).first.t;
    await sort('Large first');
    expect(first().id, 'studio');
    await sort('By name');
    final names = [
      for (final r in t.widgetList<ThingRow>(find.byType(ThingRow))) r.t.name.toLowerCase(),
    ];
    expect(names, [...names]..sort());
  });

  testWidgets('scrolling reads on, and only what is seen is built', (t) async {
    await show(t, tab: 'photos');
    expect(find.byType(PictureTile).evaluate().length, lessThan(60));
    await t.fling(find.byType(CustomScrollView), const Offset(0, -9000), 9000);
    await settle(t);
    await t.fling(find.byType(CustomScrollView), const Offset(0, -9000), 9000);
    await settle(t);
    expect(
      t.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
      greaterThan(3000),
    );
    expect(find.byType(PictureTile).evaluate().length, lessThan(80));
  });

  testWidgets('it opens on the first shelf with something on it', (t) async {
    core = FakeCore.empty()..still();
    await core.drop(const Drop(files: [DropFile(path: '/tmp/a.pdf')]));
    await show(t);
    expect(find.text('No reels yet'), findsNothing);
    expect(find.text('a.pdf'), findsOneWidget);
  });

  testWidgets('an empty shelf says so', (t) async {
    core = FakeCore.empty();
    await show(t, tab: 'voice');
    expect(find.text('No voice yet'), findsOneWidget);
  });

  group('on a computer', () {
    const wide = Size(1100, 900);
    setUp(() => core = FakeCore.full(on: 'pc'));

    testWidgets('it finds by what is in the picture', (t) async {
      await show(t, size: wide);
      await t.enterText(find.byType(TextField), 'someone lifting weights');
      await settle(t);
      expect(find.text('Found by what’s in the picture'), findsOneWidget);
      expect(find.text('Might fit too'), findsOneWidget);
      expect(find.byType(PictureTile), findsNWidgets(5));
      await t.enterText(find.byType(TextField), 'xylophone');
      await settle(t);
      await t.tap(find.text('Search everything'));
      await settle(t);
      expect(find.text('/search?q=xylophone'), findsOneWidget);
    });

    testWidgets('the filters', (t) async {
      await show(t, size: wide);
      await t.tap(find.text('With words'));
      await settle(t);
      expect(find.byType(PictureTile), findsWidgets);
      await t.tap(find.text('Any time'));
      await t.pump();
      await t.tap(find.text('This month'));
      await settle(t);
      expect(find.byType(PictureTile), findsOneWidget);
    });

    testWidgets('fits from 860 to 1920', (t) async {
      for (final tab in ['reels', 'files', 'links']) {
        await everywhere(
          t,
          () => LibraryPage(tab: tab),
          core: () => FakeCore.full(on: 'pc'),
          sizes: const [Size(860, 700), Size(1920, 1080)],
        );
      }
    });
  });

  testWidgets('fits everywhere', (t) async {
    for (final tab in ['reels', 'photos', 'files', 'links', 'voice']) {
      await everywhere(t, () => LibraryPage(tab: tab));
    }
  });
}
