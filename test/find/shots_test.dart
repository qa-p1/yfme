import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/find/library.dart';
import 'package:yfme/find/search.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';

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
      const Padding(padding: EdgeInsets.only(left: 246), child: LibraryPage()),
      core: FakeCore.full(on: 'pc'),
      size: const Size(1280, 820),
      before: () async {
        await t.enterText(find.byType(TextField), 'someone lifting weights');
        await settle(t);
      },
    );
  });
}
