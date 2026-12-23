import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/router.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';
import '../support/shots.dart';

/// Every page as the app shows it, in the sizes that break pages: `build/shots/at/<how>/<page>.png`.
void main() {
  setUpAll(loadFonts);
  tearDown(Clock.reset);

  // Pages of a thing differ by its kind, and some pages by their tab.
  const more = [
    '/thing/tinyhouse',
    '/thing/voice',
    '/thing/cabinnote',
    '/thing/studio',
    '/thing/headphones',
    '/thing/shopping',
    '/library?tab=photos',
    '/library?tab=files',
    '/library?tab=links',
    '/library?tab=voice',
    '/search?q=tomato',
    '/search?q=zzzz',
    '/pair?tab=show',
    '/pair?tab=type',
    '/backup?tab=in',
    '/backup?tab=out',
    '/backup?tab=restore',
    '/days?day=2026-03-14',
    '/collections/receipts',
    '/edit/headphones',
  ];

  for (final (how, size, text, on) in const [
    ('320', Size(320, 1100), 1.0, 'phone'),
    ('large', Size(390, 1500), 1.6, 'phone'),
    ('1024', Size(1024, 768), 1.0, 'pc'),
    ('1024-large', Size(1024, 900), 1.6, 'pc'),
    ('1920', Size(1920, 1080), 1.0, 'pc'),
  ]) {
    for (final night in [false, if (how == 'large' || how == '1024') true]) {
      testWidgets('every page, $how${night ? ', dark' : ''}', (t) async {
        final core = FakeCore.full(on: on)..still();
        await core.run(Setting('look', night ? 'dark' : 'light'));
        await core.run(Setting('text_size', text));
        t.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: Yfme(key: UniqueKey(), core: core),
          ),
        );
        await settle(t);
        final router = GoRouter.of(t.element(find.byType(Scaffold).first));
        final wrong = <String>[];
        for (final route in [...allRoutes.where((r) => r != '/welcome'), ...more]) {
          final at = route
              .replaceFirst('/devices/:id', '/devices/pc')
              .replaceFirst('/collections/:id', '/collections/recipes')
              .replaceFirst(RegExp(':ids?'), 'pasta');
          router.go(at);
          await settle(t);
          for (Object? e; (e = t.takeException()) != null;) {
            wrong.add('$at: $e');
          }
          final name = at.substring(1).replaceAll(RegExp('[/?=&]'), '-');
          await save(t, key, 'at/$how${night ? '-dark' : ''}/$name');
        }
        expect(wrong, isEmpty);
      });
    }
  }
}
