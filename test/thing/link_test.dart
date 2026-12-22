import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/save_again.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/ui/page_blocks.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

const _all = <Map<String, Object?>>[
  {'t': 'h', 'text': 'First', 'level': 2},
  {
    't': 'p',
    'text': 'Read the guide, it is bold.',
    'marks': [
      [9, 14, 'https://guide.example/a'],
      [22, 26, 'b'],
    ],
  },
  {'t': 'img', 'root': 'house.x', 'w': 800, 'h': 600, 'text': 'The house'},
  {'t': 'quote', 'text': 'Less is more'},
  {
    't': 'list',
    'items': ['Wood', 'Nails'],
    'numbers': true,
  },
  {'t': 'code', 'text': 'a = 1'},
  {
    't': 'table',
    'items': ['What\tHow many', 'Wood\t12'],
  },
  {'t': 'line'},
  {'t': 'later', 'text': 'A kind from a newer yfme'},
];

void main() {
  late FakeCore core;
  late FakeOpener opener;
  late List<String> again;
  setUp(() {
    core = FakeCore.full()..still();
    opener = FakeOpener();
    again = [];
  });

  List<Override> stand() => [
    fileOpenerProvider.overrideWithValue(opener),
    saveAgainProvider.overrideWithValue((thing, url) async => again.add(url)),
  ];
  Future<void> show(WidgetTester t, String id, {Size size = const Size(390, 1100)}) => pumpScreen(
    t,
    Pushed(ThingPage(thing: id)),
    core: core,
    size: size,
    overrides: stand(),
  );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Finder paragraph(String start) => find.byWidgetPredicate(
    (w) => w is SelectableText && (w.textSpan?.toPlainText().startsWith(start) ?? false),
  );

  testWidgets('Link', (t) async {
    await shoot(
      t,
      'Link',
      const Pushed(ThingPage(thing: 'tinyhouse')),
      size: const Size(390, 883),
      overrides: stand(),
    );
  });

  testWidgets('words are marked, and the mark goes again', (t) async {
    await show(t, 'tinyhouse');
    await t.longPressAt(t.getTopLeft(paragraph('Start with')) + const Offset(12, 12));
    await settle(t);
    await tap(t, find.text('Mark'));
    expect((await core.thing('tinyhouse'))!.f['mark/0'], [
      [0, 5],
    ]);
    await t.longPressAt(t.getTopLeft(paragraph('Windows')) + const Offset(20, 12));
    await settle(t);
    await tap(t, find.text('Take the mark off'));
    expect((await core.thing('tinyhouse'))!.f['mark/1'], isNull);
  });

  testWidgets('notes next to a paragraph', (t) async {
    await show(t, 'tinyhouse');
    await tap(t, find.text('My note'));
    await t.enterText(find.byType(TextField), 'Ask Mum');
    await tap(t, find.text('Keep it'));
    expect((await core.thing('tinyhouse'))!.f['say/1'], 'Ask Mum');
    await t.longPressAt(t.getTopLeft(paragraph('Plan')) + const Offset(12, 12));
    await settle(t);
    await tap(t, find.text('Write a note'));
    await t.enterText(find.byType(TextField), 'Sink first');
    await tap(t, find.text('Keep it'));
    expect((await core.thing('tinyhouse'))!.f['say/2'], 'Sink first');
    await tap(t, find.text('Ask Mum'));
    await tap(t, find.text('Take it away'));
    expect((await core.thing('tinyhouse'))!.f['say/1'], isNull);
  });

  testWidgets('text size and translating', (t) async {
    await show(t, 'tinyhouse');
    await tap(t, button('Text size'));
    await t.drag(find.byType(Slider), const Offset(60, 0));
    await settle(t);
    expect(core.now.settings['text_size'], greaterThan(1));
    core.become(
      (s) => s.copyWith(
        jobs: {...s.jobs, 'translate:en-fr': const JobState(on: true, size: 1, here: 1)},
      ),
    );
    await tap(t, find.text('Translate the page'));
    await tap(t, find.text('Français'));
    expect(find.text('Show the original'), findsOneWidget);
    await tap(t, find.text('Show the original'));
    expect(find.text('Show the original'), findsNothing);
  });

  testWidgets('the live page, and links in the text', (t) async {
    core.story.blocks['tinyhouse'] = _all;
    await show(t, 'tinyhouse', size: const Size(390, 2200));
    await tap(t, find.text('Open the live page'));
    expect(opener.did.last, 'link https://tinylife.example/build-for-less');
    await t.tapAt(t.getTopLeft(paragraph('Read the')) + const Offset(95, 12));
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    expect(opener.did.last, 'link https://guide.example/a');
    for (final s in ['The house', 'Wood', '1.', 'How many', 'a = 1']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(paragraph('A kind from'), findsOneWidget);
  });

  testWidgets('being saved, not saved, and only a link', (t) async {
    final id = await core.drop(const Drop(text: 'https://walks.example/new'));
    await show(t, id);
    expect(find.text('Saving it now'), findsOneWidget);
    await core.run(
      const SetFields('walks', {
        'save': {'state': 'failed', 'code': 'cannot_save'},
        'files': null,
      }),
    );
    core.story.blocks.remove('walks');
    await show(t, 'walks');
    expect(find.textContaining('does not let this be saved'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(again, ['https://walks.example/walks']);
    await show(t, 'shoes');
    expect(find.textContaining('Only the link is kept'), findsOneWidget);
    // It is on another device.
    core.story.blocks.remove('garden');
    await show(t, 'garden');
    await tap(t, find.text('Get it'));
    expect(core.now.transfers.any((x) => x.thing == 'garden'), isTrue);
  });

  testWidgets('More', (t) async {
    await show(t, 'tinyhouse');
    await tap(t, button('More'));
    expect(find.text('/hold/tinyhouse'), findsOneWidget);
  });

  testWidgets('a long page builds only what is seen', (t) async {
    core.story.blocks['tinyhouse'] = [
      for (var i = 0; i < 3000; i++) {'t': 'p', 'text': 'Line $i of a very long page'},
    ];
    await show(t, 'tinyhouse');
    expect(find.byType(SelectableText).evaluate().length, lessThan(60));
  });

  testWidgets('fits everywhere', (t) async {
    core.story.blocks['tinyhouse'] = _all;
    for (final id in ['tinyhouse', 'shoes']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        core: () => core,
        overrides: stand(),
        sizes: const [Size(320, 640), Size(390, 844), Size(1100, 760)],
      );
    }
    expect(find.byIcon(Ph.textAa), findsOneWidget);
    expect(find.byType(PageBlocks), findsNothing);
  });
}
