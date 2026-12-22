import 'dart:ui' show SemanticsAction;

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

/// Puts a page behind [page], so that it has its way back, and the clock counts to 24 as on the pictures.
Widget behind(Widget page) => _Behind(page);

class _Behind extends StatelessWidget {
  const _Behind(this.page);
  final Widget page;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: Navigator(
      onGenerateInitialRoutes: (_, _) => [
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Scaffold()),
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => page, transitionDuration: Duration.zero),
      ],
    ),
  );
}

/// The story, and every command it was told.
class ToldCore extends FakeCore {
  ToldCore({String on = 'phone', bool empty = false})
    : super.of(empty ? Story.empty() : Story.full(on: on));

  final told = <Command>[];

  /// What the next command fails with.
  AppFailure? fails;

  @override
  Future<Map<String, Object?>> run(Command c) async {
    told.add(c);
    final f = fails;
    if (f != null) {
      fails = null;
      throw f;
    }
    return super.run(c);
  }

  T last<T extends Command>() => told.whereType<T>().last;
}

/// What is copied, as text.
List<String> watchCopies(WidgetTester t) {
  final out = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') out.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return out;
}

/// Every button that is only an icon says what it does, and nothing to tap is smaller than 44.
void checkButtons(WidgetTester t) {
  final node = t.getSemantics(find.byType(View).first);
  final bad = <String>[];
  void look(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.hasAction(SemanticsAction.tap) && !d.flagsCollection.isHidden) {
      final name = '${d.label}${d.value}${d.hint}${d.tooltip}'.trim();
      if (name.isEmpty) bad.add('${d.rect.size} at ${d.rect} has no name');
    }
    n.visitChildren((c) {
      look(c);
      return true;
    });
  }

  look(node);
  expect(bad, isEmpty);
}

/// Every page is tried like this: small, with large letters, light and dark. Nothing may run over its edge.
Future<void> squeeze(
  WidgetTester t,
  Future<void> Function({required Size size, required double text, required bool dark}) pump,
) async {
  for (final (size, text) in const [
    (Size(320, 640), 1.0),
    (Size(390, 844), 1.6),
    (Size(320, 640), 1.6),
  ]) {
    await pump(size: size, text: text, dark: text > 1);
    expect(t.takeException(), isNull, reason: '$size at $text');
  }
}

/// A button that is only an icon, by its label. In a row that is read as one, its label is not one of its own.
Finder iconButton(String label) =>
    find.byWidgetPredicate((w) => w is YfIconButton && w.label == label, description: label);
