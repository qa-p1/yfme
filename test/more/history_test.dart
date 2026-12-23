import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/history.dart';
import 'package:yfme/more/versions.dart';
import 'package:yfme/system/open_file.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

/// Older versions cannot be read.
class NoVersions extends ToldCore {
  bool works = false;
  @override
  Future<Map<String, Object?>> ask(Ask a) async =>
      a.name == 'versioned' && !works ? throw const AppFailure('unknown') : super.ask(a);
}

void main() {
  late ToldCore core;
  late FakeOpener opener;
  setUp(() {
    core = ToldCore();
    opener = FakeOpener();
  });

  Future<void> open(WidgetTester t, {String? thing}) => pumpScreen(
    t,
    behind(HistoryPage(thing: thing)),
    core: core,
    overrides: [fileOpenerProvider.overrideWithValue(opener)],
    size: const Size(390, 1100),
  );

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await settle(t);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Future<void> tapIn(WidgetTester t, String row, String button) async {
    await t.tap(
      find.descendant(
        of: find.ancestor(of: find.text(row), matching: find.byType(YfRow)),
        matching: find.text(button),
      ),
    );
    await settle(t);
  }

  testWidgets('pictures', (t) async {
    await shoot(t, 'History', behind(const HistoryPage()), core: core);
    await shoot(
      t,
      'HistoryVersions',
      behind(const HistoryPage()),
      core: core,
      dark: false,
      before: () => tapText(t, 'Older versions'),
    );
    await shoot(
      t,
      'HistoryNote',
      behind(const HistoryPage(thing: 'cabinnote')),
      core: core,
      before: () async {
        await t.tap(find.byIcon(Ph.caretDown).at(3));
        await settle(t);
      },
    );
  });

  testWidgets('small and large', (t) async {
    final names = t.ensureSemantics();
    for (final thing in [null, 'cabinnote', 'speech']) {
      await squeeze(t, ({required size, required text, required dark}) async {
        await pumpScreen(
          t,
          HistoryPage(thing: thing),
          core: ToldCore(),
          size: size,
          text: text,
          dark: dark,
        );
        if (thing == null) return;
        await t.tap(find.byIcon(Ph.caretDown).first);
        await settle(t);
      });
      checkButtons(t);
    }
    names.dispose();
  });

  testWidgets('bring one back', (t) async {
    await open(t);
    expect(find.text('1 day left'), findsOneWidget);
    expect(find.text('27 days left'), findsOneWidget);
    await tapIn(t, 'Old shopping list', 'Bring back');
    expect(core.last<BringBack>().toJson()['ids'], ['oldlist']);
    expect(find.text('Old shopping list'), findsNothing);
  });

  testWidgets('empty now asks once', (t) async {
    await open(t);
    await tapText(t, 'Empty now');
    await tapText(t, 'Keep them');
    expect(core.told, isEmpty);
    await tapText(t, 'Empty now');
    await tapText(t, 'Remove for good');
    expect(core.last<EmptyRemoved>(), isNotNull);
    expect(find.text('Nothing was removed'), findsOneWidget);
    expect(find.text('Empty now'), findsNothing);
  });

  testWidgets('see, compare and bring back an older note', (t) async {
    await open(t);
    await tapText(t, 'Older versions');
    await tapIn(t, 'Cabin weekend', 'See');
    expect(find.byType(VersionsSheet), findsOneWidget);
    await t.tap(find.byIcon(Ph.caretDown).at(3));
    await settle(t);
    // What is different is told in words too.
    expect(find.bySemanticsLabel(RegExp('^Only now: ')), findsWidgets);
    await tapText(t, 'All of it');
    expect(find.byType(SelectableText), findsOneWidget);
    await tapText(t, 'Bring this one back');
    final r = core.last<Restore>();
    expect(r.toJson(), containsPair('thing', 'cabinnote'));
    expect(find.textContaining('It is back'), findsOneWidget);
  });

  testWidgets('a file, opened from its own page', (t) async {
    await open(t, thing: 'speech');
    expect(find.byType(VersionsSheet), findsOneWidget);
    await t.tap(find.byIcon(Ph.caretDown).last);
    await settle(t);
    expect(find.textContaining('Speech.docx, '), findsOneWidget);
    expect(find.text('Compared to now'), findsNothing);
    await tapText(t, 'See this one');
    await tapText(t, 'See the one of now');
    expect(opener.did, hasLength(2));
    expect(opener.did.toSet(), hasLength(2));
    expect(opener.did.first, allOf(startsWith('link '), endsWith('Speech.docx')));
  });

  testWidgets('nothing there, and a core that cannot say', (t) async {
    core = ToldCore(empty: true);
    await open(t);
    expect(find.text('Nothing was removed'), findsOneWidget);
    await tapText(t, 'Older versions');
    expect(find.text('Nothing changed yet'), findsOneWidget);
    final broken = NoVersions();
    core = broken;
    await open(t);
    await tapText(t, 'Older versions');
    expect(find.text('They could not be read'), findsOneWidget);
    broken.works = true;
    await tapText(t, 'Try again');
    expect(find.text('Cabin weekend'), findsOneWidget);
  });

  test('a note as text is written as the core writes an older one', () {
    final t = Thing(
      id: 'n',
      kind: 'note',
      at: DateTime(2026),
      by: 'a',
      f: const {
        'p/b': {'o': 'b', 't': 'check', 's': 'Torch', 'done': true},
        'p/a': {'o': 'a', 't': 'h', 's': 'Cabin'},
        'p/c': {'o': 'c', 't': 'num', 's': 'One'},
        'p/d': {
          'o': 'd',
          't': 'img',
          'file': {'name': 'lake.jpg'},
        },
        'p/e': {'o': 'e', 't': 'code', 's': 'x = 1'},
        'p/f': {
          'o': 'f',
          't': 'table',
          'rows': [
            ['a', 'b'],
            ['1', '2'],
          ],
        },
      },
    );
    expect(
      noteText(t),
      '# Cabin\n- [x] Torch\n1. One\n[lake.jpg]\n```\nx = 1\n```\n| a | b |\n| 1 | 2 |',
    );
  });
}
