import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;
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

  /// Opens every page, writes its shot, and fails with all that broke.
  Future<void> walk(
    WidgetTester t,
    FakeCore core,
    Size size, {
    required String how,
    List<String> more = const [],
  }) async {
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
      await save(t, key, 'at/$how/$name');
    }
    expect(wrong, isEmpty);
  }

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

  // The first day, a core that cannot read, and one that has not answered yet.
  for (final (how, make) in [
    ('empty', () => FakeCore.empty()),
    ('fails', () => _Stuck(const AppFailure('unknown'))),
    ('waits', () => _Stuck(null)),
  ]) {
    for (final (on, size) in const [('phone', Size(390, 844)), ('pc', Size(1280, 820))]) {
      testWidgets('every page, $how, $on', (t) async {
        final core = make()..still();
        core.become(
          (s) => s.copyWith(
            settings: {...s.settings, 'set_up': true},
            me: s.me.copyWith(kind: on == 'pc' ? DeviceKind.windows : DeviceKind.android),
          ),
        );
        await walk(t, core, size, how: '$how-$on', more: const ['/library?tab=files']);
      });
    }
  }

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
        await walk(t, core, size, how: '$how${night ? '-dark' : ''}', more: more);
      });
    }
  }
}

/// The story, but no question is answered: each fails, or stays open.
class _Stuck extends FakeCore {
  _Stuck(this.problem) : super.of(Story.full(on: 'phone'));
  final AppFailure? problem;

  Future<T> _no<T>() => problem == null ? Completer<T>().future : Future.error(problem!);

  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) => _no();
  @override
  Future<Thing?> thing(String id) => _no();
  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) => _no();
  @override
  Future<Map<String, Object?>> ask(Ask a) => _no();
}
