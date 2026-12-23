import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/desk/frame.dart';
import 'package:yfme/find/collection.dart';
import 'package:yfme/find/collections.dart';
import 'package:yfme/find/days.dart';
import 'package:yfme/find/library.dart';
import 'package:yfme/find/search.dart';
import 'package:yfme/system/map_tiles.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

/// Pictures to lay beside those of the prototype.
void main() {
  testWidgets(
    'Search',
    (t) => shoot(t, 'Search', const Pushed(SearchPage(text: 'tomato')), size: const Size(390, 860)),
  );
  testWidgets('Library', (t) async {
    await shoot(t, 'Library', const Pushed(LibraryPage()), size: const Size(390, 962));
    for (final tab in ['photos', 'files', 'links', 'voice']) {
      await shoot(t, 'Library-$tab', Pushed(LibraryPage(tab: tab)), dark: false);
    }
  });
  testWidgets('PCLibrary', (t) async {
    await shoot(
      t,
      'PCLibrary',
      DeskFrame(
        at: Uri(path: '/library'),
        child: const LibraryPage(),
      ),
      core: FakeCore.full(on: 'pc'),
      size: const Size(1280, 820),
      before: () async {
        await t.enterText(find.byType(TextField), 'someone lifting weights');
        await settle(t);
      },
    );
  });
  testWidgets(
    'Collections',
    (t) => shoot(t, 'Collections', const Pushed(CollectionsPage()), size: const Size(390, 1046)),
  );
  testWidgets('Collection', (t) async {
    await shoot(
      t,
      'Collection',
      const Pushed(CollectionPage(collection: 'recipes')),
      size: const Size(390, 980),
    );
    for (final id in ['receipts', 'tickets', 'places']) {
      await shoot(
        t,
        'Collection-$id',
        Pushed(CollectionPage(collection: id)),
        dark: id == 'places',
        overrides: [mapTilesProvider.overrideWithValue(FakeTiles.new)],
      );
    }
  });
  testWidgets(
    'Days',
    (t) =>
        shoot(t, 'Days', Pushed(DaysPage(day: DateTime(2026, 3, 14))), size: const Size(390, 1069)),
  );
}
