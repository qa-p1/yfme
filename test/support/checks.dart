import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'pump.dart';

/// What every screen must pass: 320 wide, large text, dark, and a name for everything that can be pressed.
Future<void> everywhere(
  WidgetTester t,
  Widget Function() screen, {
  CoreApi Function()? core,
  List<Override> overrides = const [],
  List<Size> sizes = const [Size(320, 640), Size(390, 844)],
}) async {
  final names = t.ensureSemantics();
  for (final size in sizes) {
    for (final text in [1.0, 1.6]) {
      await pumpScreen(
        t,
        screen(),
        core: (core ?? FakeCore.full)(),
        size: size,
        text: text,
        dark: text > 1,
        overrides: overrides,
      );
      expect(t.takeException(), isNull, reason: '$size at $text');
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }
  }
  names.dispose();
}
