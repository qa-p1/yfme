import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';

import 'pump.dart';

/// Writes `build/shots/<name>-light.png` and `-dark.png` at double size. Compare one with its picture:
/// [before] does something on the page first, like a tap.
/// `python3 test/support/side_by_side.py Library`.
Future<void> shoot(
  WidgetTester t,
  String name,
  Widget screen, {
  CoreApi? core,
  Size size = const Size(390, 844),
  double text = 1,
  bool light = true,
  bool dark = true,
  List<Override> overrides = const [],
  Future<void> Function()? before,
}) async {
  for (final night in [if (light) false, if (dark) true]) {
    final shot = GlobalKey();
    await pumpScreen(
      t,
      RepaintBoundary(key: shot, child: screen),
      core: core,
      size: size,
      dark: night,
      text: text,
      overrides: overrides,
    );
    await before?.call();
    await save(t, shot, '$name-${night ? 'dark' : 'light'}');
  }
}

/// Writes what is inside [key] to `build/shots/<name>.png`.
Future<void> save(WidgetTester t, GlobalKey key, String name) async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await box.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('build/shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
