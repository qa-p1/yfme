import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/collection.dart';
import 'package:yfme/find/collections.dart';
import 'package:yfme/find/tiles.dart';
import 'package:yfme/system/map_tiles.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/ui/place_map.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakePaste paste;
  late FakeOpener opener;
  setUp(() {
    core = FakeCore.full()..still();
    paste = FakePaste();
    opener = FakeOpener();
  });
  final map = mapTilesProvider.overrideWithValue(FakeTiles.new);

  Future<void> show(WidgetTester t, Widget page, {Size size = const Size(390, 1200)}) => pumpScreen(
    t,
    page,
    core: core,
    size: size,
    overrides: [
      map,
      pasteProvider.overrideWithValue(paste),
      fileOpenerProvider.overrideWithValue(opener),
    ],
  );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<List<Map<String, Object?>>> all() async =>
      listOf((await core.ask(const Ask('collections')))['collections'], object);
  Future<Map<String, Object?>> one(String id) async =>
      (await all()).firstWhere((c) => c['id'] == id);

  group('Collections', () {
    testWidgets('those made and those that sort themselves', (t) async {
      await show(t, const CollectionsPage());
      for (final text in [
        'Recipes', '47 things', 'Work', '140 things', 'Sorts itself', '86, with totals', //
        '2 coming up', 'Removed after an hour', '19, on a map',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final (row, to) in [
        ('Cabin trip', '/collections/cabin'),
        ('Receipts', '/collections/receipts'),
        ('Tickets and bookings', '/remember'),
        ('Places', '/collections/places'),
      ]) {
        await show(t, const CollectionsPage());
        await tap(t, find.text(row));
        expect(find.text(to), findsOneWidget, reason: row);
      }
    });

    testWidgets('a new one needs a name, then opens', (t) async {
      await show(t, const CollectionsPage());
      await tap(t, button('New collection'));
      await tap(t, find.text('Make it'));
      expect(find.text('It needs a name'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Songs');
      await tap(t, find.bySemanticsLabel('pine'));
      await tap(t, find.bySemanticsLabel('music notes'));
      await tap(t, find.text('Make it'));
      final made = (await all()).last;
      expect((made['name'], made['color'], made['icon']), ('Songs', 'pine', 'musicNotes'));
      expect(find.text('/collections/${made['id']}'), findsOneWidget);
    });

    testWidgets('holding one changes it, orders them and removes it', (t) async {
      await show(t, const CollectionsPage());
      Future<void> menu(String line) async {
        await t.longPress(find.text('Recipes'));
        await settle(t);
        await tap(t, find.text(line));
      }

      await menu('Name, colour and icon');
      await t.enterText(find.byType(TextField), 'Food');
      await tap(t, find.text('Save'));
      expect((await one('recipes'))['name'], 'Food');
      expect((await one('recipes'))['auto'], isTrue);
      await core.run(const SaveCollection({'name': 'Recipes'}, id: 'recipes'));
      await settle(t);

      await menu('Change the order');
      final handle = find.byIcon(Ph.dotsSixVertical);
      final drag = await t.startGesture(t.getCenter(handle.first));
      await t.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 14; i++) {
        await drag.moveBy(const Offset(0, 10));
        await t.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await settle(t);
      await tap(t, find.text('Done'));
      final order = [for (final c in await all()) c['id']];
      expect(order.first, 'cabin');
      expect(order, containsAll(['recipes', 'work']));

      await menu('Remove it');
      expect(find.text('The 47 things in it stay in your chat.'), findsOneWidget);
      await tap(t, find.text('Remove it'));
      expect([for (final c in await all()) c['id']], isNot(contains('recipes')));
      expect((await core.thing('pasta')), isNotNull);
    });

    testWidgets('none yet', (t) async {
      core = FakeCore.empty();
      await show(t, const CollectionsPage());
      expect(find.text('No collections yet'), findsOneWidget);
    });

    testWidgets('fits everywhere', (t) async {
      await everywhere(t, CollectionsPage.new);
      await everywhere(t, CollectionsPage.new, core: FakeCore.empty);
      await everywhere(
        t,
        CollectionsPage.new,
        core: () => FakeCore.full(on: 'pc'),
        sizes: const [Size(860, 700), Size(1920, 1080)],
      );
    });
  });

  group('Collection', () {
    const page = CollectionPage(collection: 'recipes');
    const tall = Size(390, 6400);

    testWidgets('what is in it, and its filters', (t) async {
      await show(t, page);
      expect(find.text('47 things to cook'), findsOneWidget);
      expect(find.text('29 reels, 12 pages, 5 photos, 1 more'), findsOneWidget);
      await tap(t, find.text('Never opened'));
      for (final tile in t.widgetList<PictureTile>(find.byType(PictureTile))) {
        expect(tile.t.yes('opened'), isFalse);
      }
      await tap(t, find.text('Pinned'));
      final pinned = t.widgetList<PictureTile>(find.byType(PictureTile));
      expect(pinned.every((x) => x.t.pinned), isTrue);
      await tap(t, find.text('New first'));
      await tap(t, find.byType(PictureTile).first);
      expect(find.text('/thing/pasta'), findsOneWidget);
    });

    testWidgets('its two switches', (t) async {
      await show(t, page, size: tall);
      await tap(t, find.text('Put new recipes here'));
      expect((await one('recipes'))['auto'], isFalse);
      await tap(t, find.text('Keep all of it on this phone'));
      expect((await one('recipes'))['keep_here/${core.now.me.id}'], isTrue);
      await tap(t, find.text('Keep all of it on this phone'));
      expect((await one('recipes'))['keep_here/${core.now.me.id}'], isNull);
    });

    testWidgets('new things that suit it wait for a yes or a no', (t) async {
      await show(t, page, size: tall);
      expect(find.text('Do these belong here?'), findsNothing);
      await core.run(const SetField('wifi', 'fits', 'recipes'));
      await core.run(const SetField('contract', 'fits', 'recipes'));
      await settle(t);
      expect(find.text('Do these belong here?'), findsOneWidget);
      final (a, b) = (core.story.things['wifi']!.name, core.story.things['contract']!.name);
      await tap(t, find.bySemanticsLabel('Put $a in'));
      expect(core.story.things['wifi']!.collections, contains('recipes'));
      await tap(t, find.bySemanticsLabel('Leave $b out'));
      expect(core.story.things['contract']!.collections, isNot(contains('recipes')));
      expect(find.text('Do these belong here?'), findsNothing);
    });

    testWidgets('one that is empty, and one that is gone', (t) async {
      final id = str((await core.run(const SaveCollection({'name': 'Cabin 2'})))['value']);
      await show(t, CollectionPage(collection: id));
      expect(find.text('Nothing in it yet'), findsOneWidget);
      expect(find.text('Put new ones here'), findsOneWidget);
      await core.run(RemoveCollection(id));
      await settle(t);
      expect(find.text('This collection is gone'), findsOneWidget);
      await tap(t, find.text('All collections'));
      expect(find.text('/collections'), findsOneWidget);
    });

    testWidgets('removing it leaves the page', (t) async {
      await show(t, page);
      await tap(t, button('More'));
      await tap(t, find.text('Remove it'));
      await tap(t, find.text('Remove it'));
      expect(find.text('/collections'), findsOneWidget);
    });

    testWidgets('receipts say shop, day and total', (t) async {
      await show(t, const CollectionPage(collection: 'receipts'));
      expect(find.text('Green Market'), findsWidgets);
      expect(find.text('24 March'), findsWidgets);
      expect(find.text('6.70'), findsWidgets);
      await tap(t, find.text('Green Market').first);
      expect(find.text('/thing/market'), findsOneWidget);
    });

    testWidgets('a code is copied with one tap', (t) async {
      await show(t, const CollectionPage(collection: 'codes'));
      expect(find.text('None yet'), findsOneWidget);
      final id = await core.drop(const Drop(text: 'Your code is 481 920'));
      await core.run(
        SetField(id, 'facts', const [
          {'f': 'code', 'v': '481920'},
        ]),
      );
      await settle(t);
      await tap(t, find.text('481920'));
      expect(paste.got?['text'], '481920');
    });

    testWidgets('places stand on a map with its credit', (t) async {
      await show(t, const CollectionPage(collection: 'places'));
      final places = t.widget<PlaceMap>(find.byType(PlaceMap)).places;
      expect(places.length, 19);
      await tap(t, find.text('© OpenStreetMap'));
      expect(opener.did, ['link https://www.openstreetmap.org/copyright']);
      await tap(t, button('Closer'));
      await tap(t, button('Farther'));
      await tap(t, find.bySemanticsLabel('Parked here').first);
      expect(find.textContaining('/thing/'), findsOneWidget);
    });

    testWidgets('fits everywhere', (t) async {
      for (final id in ['recipes', 'receipts', 'tickets', 'codes', 'places', 'nothing']) {
        await everywhere(t, () => CollectionPage(collection: id), overrides: [map]);
      }
    });
  });
}
