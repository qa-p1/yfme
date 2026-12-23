import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/router.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';

/// yfme on a computer without a mouse.
void main() {
  setUpAll(loadFonts);
  tearDown(Clock.reset);

  Future<GoRouter> open(WidgetTester t, String at) async {
    t.view
      ..physicalSize = const Size(1280, 820)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      Yfme(
        key: UniqueKey(),
        core: FakeCore.full(on: 'pc')..still(),
        first: at,
      ),
    );
    await settle(t);
    return GoRouter.of(t.element(find.byType(Scaffold).first));
  }

  Future<void> ctrl(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.control);
    await t.sendKeyEvent(k);
    await t.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(t);
  }

  testWidgets('Ctrl K searches from anywhere, and Escape comes back', (t) async {
    for (final at in ['/chat', '/rules', '/library?tab=photos', '/settings', '/thing/pasta']) {
      final router = await open(t, at);
      await ctrl(t, LogicalKeyboardKey.keyK);
      expect(router.state.uri.path, '/search', reason: at);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect('${router.state.uri}', at, reason: at);
    }
  });

  testWidgets('Escape closes the thing at the side, and then nothing more', (t) async {
    final router = await open(t, '/chat');
    await t.tap(find.text('One-pot tomato pasta, 15 minutes').first);
    await settle(t);
    expect(find.text('Continue on phone'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.text('Continue on phone'), findsNothing);
    expect(find.text('Nothing is open'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(router.state.uri.path, '/chat');
  });

  testWidgets('Escape closes a sheet and keeps the page', (t) async {
    final router = await open(t, '/settings');
    await t.tap(find.text('How videos are saved'));
    await settle(t);
    expect(find.text('Only the sound'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.text('Only the sound'), findsNothing);
    expect(router.state.uri.path, '/settings');
  });

  testWidgets('Tab reaches every button of every page', (t) async {
    final skipped = <String>[];
    final router = await open(t, '/chat');
    for (final route in allRoutes.where((r) => r != '/welcome' && r != '/shot')) {
      final at = route
          .replaceFirst('/devices/:id', '/devices/pc')
          .replaceFirst('/collections/:id', '/collections/recipes')
          .replaceFirst(RegExp(':ids?'), 'pasta');
      router.go(at);
      await settle(t);
      // What a mouse can press when the page opens. A list goes on below, so it is not asked again later.
      final open = <String>{};
      final reached = <String>{};
      // Backwards first: from the top of a page to the sidebar, however long the page is.
      for (final back in [true, false]) {
        router.go('/chat');
        await settle(t);
        router.go(at);
        await settle(t);
        final all = {for (final e in _presses()) e: _nameOf(e)};
        open.addAll(all.values);
        final way = <FocusNode>{};
        for (var i = 0; i < (back ? 20 : 120); i++) {
          if (back) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
          await t.sendKeyEvent(LogicalKeyboardKey.tab);
          if (back) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
          await t.pump();
          final now = FocusManager.instance.primaryFocus;
          if (now == null || !way.add(now)) break;
          for (final MapEntry(key: e, value: name) in all.entries) {
            if (e.mounted && _within(now.context!, e)) reached.add(name);
          }
        }
      }
      skipped.addAll([for (final name in open.difference(reached)) '$at: $name']);
    }
    expect(skipped.join('\n'), isEmpty);
  });
}

/// All that can be pressed and is on the screen.
Iterable<Element> _presses() => find.byType(YfPress).evaluate().where((e) {
  final box = e.renderObject! as RenderBox;
  final at = box.localToGlobal(box.size.center(Offset.zero));
  return const Rect.fromLTWH(0, 0, 1280, 820).contains(at) && (e.widget as YfPress).onTap != null;
});

/// With its place, because a page can have two of one name.
String _nameOf(Element e) {
  final at = (e.renderObject! as RenderBox).localToGlobal(Offset.zero);
  return '${(e.widget as YfPress).label ?? _words(e)} at ${at.dx.round()}, ${at.dy.round()}';
}

bool _within(BuildContext inner, Element outer) {
  if (inner == outer) return true;
  var found = false;
  inner.visitAncestorElements((e) {
    found = e == outer;
    return !found;
  });
  return found;
}

String _words(Element e) {
  final all = <String>[];
  void look(Element x) {
    if (x.widget case Text(:final data?)) all.add(data);
    x.visitChildren(look);
  }

  look(e);
  return all.join(' ');
}
