import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'pump.dart';

/// A round button by its name. Two pages in one test hide each other from the finder for screen readers.
Finder button(String label) => find.byWidgetPredicate((w) => w is YfIconButton && w.label == label);

/// [page] on top of another one, so that it has its way back.
class Pushed extends StatelessWidget {
  const Pushed(this.page, {super.key});
  final Widget page;

  @override
  Widget build(BuildContext context) => Navigator(
    onGenerateInitialRoutes: (_, _) => [
      for (final w in [const Scaffold(body: Text('the page before')), page])
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => w, transitionDuration: Duration.zero),
    ],
  );
}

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
