import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/hold.dart';
import 'package:yfme/chat/menu.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/share_out.dart';
import 'package:yfme/system/unlock.dart';

import '../support/checks.dart';
import '../support/fake_lock.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';
import '../support/told.dart' show ToldCore;

void main() {
  late FakeCore core;
  late FakePaste paste;
  late FakeShare share;

  setUp(() {
    core = FakeCore.full()..story.plugins = [];
    paste = FakePaste();
    share = FakeShare();
  });

  List<Object> stand() => [
    pasteProvider.overrideWithValue(paste),
    shareOutProvider.overrideWithValue(share),
    systemLockProvider.overrideWithValue(FakeLock(kept: 'key')),
  ];

  Future<void> show(WidgetTester t, List<String> ids, {Widget? page}) => pumpScreen(
    t,
    page ?? HoldPage(things: ids),
    core: core,
    size: const Size(390, 1200),
    overrides: stand().cast(),
  );
  Thing at(String id) => core.story.things[id]!;
  Future<void> tap(WidgetTester t, String text) async {
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Future<void> press(WidgetTester t, String label) async {
    await t.tap(find.bySemanticsLabel(label).last);
    await settle(t);
  }

  testWidgets('star, pin, copy and remind', (t) async {
    await show(t, ['wifi']);
    await press(t, 'Star');
    expect(at('wifi').yes('starred'), isTrue);
    await press(t, 'Take the star away');
    expect(at('wifi').yes('starred'), isFalse);
    await press(t, 'Pin');
    expect(at('wifi').pinned, isTrue);
    await press(t, 'Copy');
    expect(paste.got!['text'], at('wifi').words);
    await press(t, 'Remind me');
    expect(find.text('/remind?thing=wifi'), findsOneWidget);
  });

  testWidgets('it goes into collections, also a new one', (t) async {
    await show(t, ['pasta']);
    await press(t, 'Put in a collection');
    await tap(t, 'Home');
    await tap(t, 'Recipes');
    expect(at('pasta').collections, {'home'});
    await t.enterText(find.byType(TextField), 'Sunday');
    await press(t, 'Add');
    expect(at('pasta').collections.length, 2);
    expect(find.text('Sunday'), findsOneWidget);
    await tap(t, 'Done');
    expect(find.text('New collection'), findsNothing);
  });

  testWidgets('it opens on another device', (t) async {
    await show(t, ['pasta']);
    await tap(t, 'Open on another device');
    await tap(t, 'Desk PC');
    expect(find.text('It is open on Desk PC'), findsOneWidget);
    await tap(t, 'Open on another device');
    await tap(t, 'iPad');
    expect(find.text(const AppFailure('no_link').text), findsOneWidget);
  });

  testWidgets('rows lead to their pages', (t) async {
    for (final (label, to) in [
      ('Share or send to a friend', '/friend/pasta'),
      ('Trim, crop, shrink, change type', '/edit/pasta'),
      ('One-pot tomato pasta, 15 minutes', '/thing/pasta'),
      ('Back to the chat', '/chat'),
    ]) {
      await show(t, ['pasta']);
      await tap(t, label);
      expect(find.text(to), findsOneWidget);
    }
  });

  testWidgets('the words in it are copied and translated', (t) async {
    await show(t, ['pasta']);
    await tap(t, 'Copy the words in it');
    expect(paste.got!['text'], startsWith('Everything goes in one pot'));
    await tap(t, 'Translate');
    await tap(t, 'Deutsch');
    expect(find.textContaining('needs a download of 104 MB'), findsOneWidget);
    await tap(t, 'Get the language');
    expect(core.now.job('translate:en-de').getting, isTrue);
    for (var i = 0; i < 9; i++) {
      core.tick();
    }
    await settle(t);
    expect(find.byType(SelectableText), findsOneWidget);
  });

  testWidgets('tags are put on and taken off', (t) async {
    await show(t, ['pasta']);
    expect(find.text('dinner, quick'), findsOneWidget);
    await tap(t, 'Tags');
    await tap(t, 'quick');
    await t.enterText(find.byType(TextField), '#Sunday/lunch');
    await press(t, 'Add');
    expect(at('pasta').tags, {'dinner', 'sunday lunch'});
  });

  testWidgets('where it is, and getting it', (t) async {
    await show(t, ['poster']);
    await tap(t, 'Where it is');
    expect(find.text('All of it, original'), findsOneWidget);
    await tap(t, 'Get');
    expect(core.now.transfers.first.thing, 'poster');
  });

  testWidgets('hiding asks for the PIN and locks again', (t) async {
    await show(t, ['wifi']);
    await tap(t, 'Hide');
    await t.enterText(find.byType(TextField), '2580');
    await tap(t, 'Unlock');
    expect(at('wifi').yes('hidden'), isTrue);
    expect(core.now.lock.open, isFalse);
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('it goes by itself after a while, or stays after all', (t) async {
    await show(t, ['wifi']);
    await tap(t, 'Remove after a while');
    await tap(t, 'In a day');
    expect(momentOr(at('wifi').f['until']), Clock.now().add(const Duration(days: 1)));
    expect(find.text('Goes Friday, 10:24'), findsOneWidget);
    await tap(t, 'Remove after a while');
    await tap(t, 'Keep it');
    expect(at('wifi').f['until'], isNull);
  });

  testWidgets('removing can be taken back', (t) async {
    await show(t, ['wifi']);
    await tap(t, 'Remove');
    expect(at('wifi').yes('removed'), isTrue);
    await tap(t, 'Bring back');
    expect(at('wifi').yes('removed'), isFalse);
  });

  testWidgets('a plugin has its button', (t) async {
    core = FakeCore.full();
    await show(t, ['wifi']);
    await tap(t, 'Shout it');
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('what a kind cannot do is not there', (t) async {
    await show(t, ['studio']);
    expect(find.byIcon(Ph.copy), findsNothing);
    expect(find.byIcon(Ph.scissors), findsNothing);
    expect(find.text('Translate'), findsNothing);
    await show(t, ['contract']);
    expect(find.text('Sign, draw, change its pages'), findsOneWidget);
    await show(t, ['wifi']);
    expect(find.text('Copy the words in it'), findsNothing);
    await show(t, ['nobody']);
    expect(find.text('It is not there any more'), findsOneWidget);
  });

  testWidgets('several are picked in the chat and act together', (t) async {
    await show(t, const [], page: const _Both());
    await press(t, 'Pick more');
    expect(find.text('1 picked'), findsOneWidget);
    await tap(t, 'Holiday videos');
    expect(find.text('2 picked'), findsOneWidget);
    await tap(t, 'What to do');
    expect(find.text('/hold/wifi,holiday'), findsOneWidget);

    await show(t, ['wifi', 'holiday']);
    expect(find.text('2 things'), findsOneWidget);
    expect(find.text('Open on another device'), findsNothing);
    await press(t, 'Pin');
    expect([at('wifi').pinned, at('holiday').pinned], [true, true]);
    await tap(t, 'Share them');
    expect(share.did.single.$2, hasLength(1));
    expect(share.did.single.$1, at('wifi').words);
    await tap(t, 'Remove');
    expect(at('holiday').yes('removed'), isTrue);
  });

  testWidgets('picking ends with the cross', (t) async {
    await show(t, const [], page: const _Both());
    await press(t, 'Pick more');
    await t.tap(button('Pick nothing'));
    await settle(t);
    expect(find.text('Drop anything, or @'), findsOneWidget);
  });

  testWidgets(
    'Hold fits everywhere',
    (t) => everywhere(t, () => const HoldPage(things: ['pasta']), overrides: stand().cast()),
  );

  group('the menu', () {
    testWidgets('every part has its number and its page', (t) async {
      for (final (label, detail, to) in [
        ('Library', '4,218 things', '/library'),
        ('Collections', 'Recipes, Cabin trip, Workouts', '/collections'),
        ('Clipboard', 'Copied anywhere', '/clipboard'),
        ('Remember', '5 coming up', '/remember'),
        ('Days', 'On this day', '/days'),
        ('Moving now', '2 files', '/transfers'),
        ('My devices', '4, all up to date', '/devices'),
        ('Backup', 'Yesterday, to “Blue disk”', '/backup'),
        ('Space', 'What stays on this phone', '/storage'),
        ('Rules', 'PDFs to Desk PC, and 3 more', '/rules'),
        ('Hidden', 'Opens with your fingerprint', '/hidden'),
        ('Recycle bin', 'What you removed, and past edits', '/history'),
        ('Settings', null, '/settings'),
      ]) {
        await show(t, const [], page: const MenuPage());
        if (detail != null) expect(find.text(detail), findsOneWidget);
        await tap(t, label);
        expect(find.text(to), findsOneWidget);
      }
    });

    testWidgets('a friend gets a thing that is picked first', (t) async {
      await show(t, const [], page: const MenuPage());
      await tap(t, 'Send to a friend');
      await tap(t, 'Holiday videos');
      expect(find.text('/friend/holiday'), findsOneWidget);
    });

    testWidgets('it fits everywhere', (t) async {
      await everywhere(t, MenuPage.new);
      await everywhere(t, MenuPage.new, core: FakeCore.empty);
    });
  });

  testWidgets('past edits stand there when there are some', (t) async {
    await show(t, ['cabinnote']);
    await tap(t, 'Past edits');
    expect(find.text('/history?thing=cabinnote'), findsOneWidget);
    await show(t, ['wifi']);
    expect(find.text('Past edits'), findsNothing);
  });

  testWidgets('a picture is printed on a computer, here or there', (t) async {
    final told = ToldCore();
    core = told..story.plugins = [];
    final photo = core.story.living.firstWhere((x) => x.kind == 'photo' && x.mains.length == 1).id;
    await show(t, [photo]);
    await tap(t, 'Print it');
    expect(told.last<DoOn>().what, {'t': 'print', 'thing': photo});
    final pc = ToldCore(on: 'pc');
    core = pc..story.plugins = [];
    await show(t, [photo]);
    await tap(t, 'Print it');
    expect(pc.last<PrintThing>().thing, photo);
    await show(t, ['cabinnote']);
    expect(find.text('Print it'), findsOneWidget);
    // There is nothing to print in a reel.
    await show(t, ['pasta']);
    expect(find.text('Print it'), findsNothing);
  });
}

/// The chat and Hold in one app.
class _Both extends StatelessWidget {
  const _Both();
  @override
  Widget build(BuildContext context) => const Column(
    children: [
      Expanded(child: ChatPage()),
      SizedBox(height: 200, child: Pushed(HoldPage(things: ['wifi']))),
    ],
  );
}
