import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/app/pictures.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/ui/keyboard_away.dart';
import 'package:yfme/ui/pictures.dart';

const _kit = 'packages/yf_kit/fonts';
bool _loaded = false;

/// The kit's own fonts, so that text has its real width.
Future<void> loadFonts() async {
  if (_loaded) return;
  _loaded = true;
  const files = {
    'packages/yf_kit/Bricolage': 'BricolageGrotesque',
    'packages/yf_kit/PhosphorRegular': 'Phosphor-Regular',
    'packages/yf_kit/PhosphorBold': 'Phosphor-Bold',
    'packages/yf_kit/PhosphorFill': 'Phosphor-Fill',
  };
  for (final e in files.entries) {
    final bytes = File('$_kit/${e.value}.ttf').readAsBytesSync();
    final loader = FontLoader(e.key)..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
  // Code is written in the system's own fixed-width face. Any will do for a picture.
  final mono = File('/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
  if (mono.existsSync()) {
    final bytes = ByteData.sublistView(mono.readAsBytesSync());
    await (FontLoader('monospace')..addFont(Future.value(bytes))).load();
  }
}

/// Shows one screen on a core, the story if none is given, and lets it read what it needs.
///
/// [overrides] put stand-ins in place of what only a system can do.
///
/// A [FakeCore] is made `still`, so commands work at once and no timer is left. Buttons that open another page need a
/// route: pushing one shows its address as text, for `expect(find.text('/thing/pasta'), findsOneWidget)`.
Future<void> pumpScreen(
  WidgetTester t,
  Widget screen, {
  CoreApi? core,
  Size size = const Size(390, 844),
  bool dark = false,
  double text = 1,
  List<Override> overrides = const [],
}) async {
  await t.runAsync(loadFonts);
  final used = core ?? FakeCore.full();
  if (used is FakeCore) used.still();
  addTearDown(Clock.reset);
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final brand = YfBrand.yfme;
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => screen)],
    errorBuilder: (_, state) => Scaffold(body: Text('${state.uri}')),
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    // A new key, so that nothing of a screen before is kept.
    ProviderScope(
      key: UniqueKey(),
      overrides: [coreProvider.overrideWithValue(used), ...overrides],
      retry: (_, _) => null,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: yfTheme(dark ? brand.dark : brand.light),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: KeyboardAway(
            child: Pictures(source: CorePictures(used), child: child!),
          ),
        ),
      ),
    ),
  );
  await settle(t);
}

/// Lets answers arrive and a page slide in: one second. Not `pumpAndSettle`, which waits for ever for the tide.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
