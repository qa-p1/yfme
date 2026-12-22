import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/router.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/desk/frame.dart';
import 'package:yfme/find/library.dart';
import 'package:yfme/thing/file.dart';
import 'package:yfme/thing/link.dart';
import 'package:yfme/thing/reel.dart';
import 'package:yfme/thing/thing_page.dart';

import '../support/fixtures.dart';
import '../support/pump.dart';

void main() {
  setUpAll(loadFonts);
  tearDown(Clock.reset);

  Future<void> open(WidgetTester t, FakeCore core, {String? at, Size size = const Size(390, 844)}) {
    core.still();
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    return t.pumpWidget(Yfme(key: UniqueKey(), core: core, first: at)).then((_) => settle(t));
  }

  String path(WidgetTester t) =>
      GoRouter.of(t.element(find.byType(Scaffold).first)).state.uri.toString();

  testWidgets('an empty core opens the welcome, and nothing behind it', (t) async {
    await open(t, FakeCore.empty());
    expect(find.byType(WelcomePage), findsOneWidget);
    await open(t, FakeCore.empty(), at: '/library');
    expect(find.byType(WelcomePage), findsOneWidget);
  });

  testWidgets('one with things opens the chat', (t) async {
    await open(t, FakeCore.full());
    expect(find.byType(ChatPage), findsOneWidget);
    await open(t, FakeCore.full(), at: '/welcome');
    expect(find.byType(ChatPage), findsOneWidget);
  });

  testWidgets('the chat comes by itself when yfme is set up', (t) async {
    final core = FakeCore.empty();
    await open(t, core);
    await core.run(const Setting('set_up', true));
    await settle(t);
    expect(find.byType(ChatPage), findsOneWidget);
  });

  testWidgets('an unknown address leads to the chat', (t) async {
    await open(t, FakeCore.full(), at: '/nowhere/at/all');
    expect(find.byType(ChatPage), findsOneWidget);
  });

  for (final size in const [Size(320, 568), Size(390, 844), Size(1024, 768), Size(1280, 800)]) {
    testWidgets('every page builds on ${size.width.toInt()} by ${size.height.toInt()}', (t) async {
      final core = FakeCore.full(on: 'pc');
      await open(t, core, size: size);
      final router = GoRouter.of(t.element(find.byType(Scaffold).first));
      for (final route in allRoutes.where((r) => r != '/welcome')) {
        final at = route
            .replaceFirst('/devices/:id', '/devices/pc')
            .replaceFirst('/collections/:id', '/collections/recipes')
            .replaceFirst(RegExp(':ids?'), 'pasta');
        router.go(at);
        await settle(t);
        expect(t.takeException(), isNull, reason: at);
        expect(router.state.uri.path, at);
        expect(
          find.byType(DeskSidebar).evaluate().isNotEmpty,
          size.width >= YfSize.wide && isFramed(route),
          reason: at,
        );
      }
    });
  }

  testWidgets('a tablet has the chat with its own way in, and no sidebar', (t) async {
    await open(t, FakeCore.full(on: 'ipad'), size: const Size(1180, 820));
    expect(find.byType(DeskSidebar), findsNothing);
    GoRouter.of(t.element(find.byType(Scaffold).first)).go('/devices');
    await settle(t);
    expect(find.byType(DeskSidebar), findsNothing);
  });

  testWidgets('pages get what stands in the address', (t) async {
    await open(t, FakeCore.full(), at: '/thing/pasta?ms=6000');
    expect(t.widget<ReelPage>(find.byType(ReelPage)).ms, 6000);
    expect(Theme.of(t.element(find.byType(ReelPage))).brightness, Brightness.dark);
    await open(t, FakeCore.full(), at: '/thing/tinyhouse');
    expect(Theme.of(t.element(find.byType(LinkPage))).brightness, Brightness.light);
    await open(t, FakeCore.full(), at: '/library?tab=links');
    expect(t.widget<LibraryPage>(find.byType(LibraryPage)).tab, 'links');
    await open(t, FakeCore.full(), at: '/thing/nobody');
    expect(find.text('It is not there any more'), findsOneWidget);
  });

  test('every kind of thing has a page, and an unknown one shows as a file', () {
    final all = fixtures('things');
    expect(pageFor(Thing.fromJson(all['hologram']!)), isA<FilePage>());
    expect(pageFor(Thing.fromJson(all['folder']!)), isA<FilePage>());
    expect(pageFor(Thing.fromJson(all['link']!)), isA<LinkPage>());
  });

  group('the sidebar', () {
    const size = Size(1280, 800);

    testWidgets('has every part with its number, and the devices', (t) async {
      await open(t, FakeCore.full(on: 'pc'), size: size);
      for (final text in ['4,218', '312', '2,907', '841', '158', '5', '4 devices', 'My phone']) {
        final here = find.descendant(of: find.byType(DeskSidebar), matching: find.text(text));
        expect(here, findsOneWidget, reason: text);
      }
      // The name stands at the top and the settings at the bottom, without scrolling.
      expect(t.getTopLeft(find.text('Everything')).dy, lessThan(130));
      expect(t.getBottomLeft(find.text('Settings')).dy, closeTo(780, 20));
      final scroll = t.state<ScrollableState>(
        find.ancestor(of: find.text('Everything'), matching: find.byType(Scrollable)).first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      // Text without a Material above it gets a yellow line.
      for (final text in t.widgetList<RichText>(
        find.descendant(of: find.byType(YfWordmark), matching: find.byType(RichText)),
      )) {
        expect(text.text.style?.decoration, isNot(TextDecoration.underline));
      }
      expect(t.getSize(find.text('Reels and videos')).height, lessThan(24));
    });

    testWidgets('leads there and shows where one is', (t) async {
      await open(t, FakeCore.full(on: 'pc'), size: size);
      await t.tap(find.text('Links'));
      await settle(t);
      expect(path(t), '/library?tab=links');
      final item = t.widget<YfPress>(
        find.ancestor(of: find.text('Links'), matching: find.byType(YfPress)).first,
      );
      expect(item.selected, isTrue);
      await t.tap(find.text('4 devices'));
      await settle(t);
      expect(path(t), '/devices');
    });

    testWidgets('scrolls when the window is low or the text large', (t) async {
      final core = FakeCore.full(on: 'pc')..still();
      await core.run(const Setting('text_size', 1.6));
      await open(t, core, size: const Size(900, 500));
      expect(t.takeException(), isNull);
    });
  });
}
