import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/friend.dart';
import 'package:yfme/system/share_out.dart';
import 'package:yfme/ui/night.dart';
import 'package:yfme/ui/qr_card.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

void main() {
  late ToldCore core;
  late FakeShare share;
  late List<Override> overrides;
  setUp(() {
    core = ToldCore();
    // All of the folder is on the phone, as pictured.
    core.story.parts['holiday']?['phone'] = 1;
    share = FakeShare();
    overrides = [shareOutProvider.overrideWithValue(share)];
  });

  Future<void> open(
    WidgetTester t, {
    String thing = 'holiday',
    Size size = const Size(390, 846),
    double text = 1,
    bool dark = true,
  }) => pumpScreen(
    t,
    behind(Night(child: FriendPage(thing: thing))),
    core: core,
    size: size,
    dark: dark,
    text: text,
    overrides: overrides,
  );

  testWidgets('looks as pictured, near and far', (t) async {
    const page = Night(child: FriendPage(thing: 'holiday'));
    await shoot(
      t,
      'Friend',
      behind(page),
      core: core,
      size: const Size(390, 846),
      light: false,
      overrides: overrides,
    );
    await shoot(
      t,
      'Friend-far',
      behind(page),
      core: core,
      light: false,
      overrides: overrides,
      before: () async {
        await t.tap(find.text('Far away'));
        await settle(t);
      },
    );
  });

  testWidgets('fits small screens and large letters', (t) async {
    await squeeze(t, ({required size, required text, required dark}) async {
      await t.pumpWidget(const SizedBox());
      await open(t, size: size, text: text, dark: dark);
      checkButtons(t);
    });
  });

  testWidgets('gives on the same Wi-Fi, says who can get it, and ends with the screen', (t) async {
    final copied = watchCopies(t);
    await open(t);
    expect(core.now.gift?.thing, 'holiday');
    expect(t.widget<QrCard>(find.byType(QrCard)).data, core.now.gift!.url);
    expect(find.textContaining('anyone on this Wi-Fi who has the code'), findsOneWidget);
    await t.tap(find.text('Copy the link'));
    await settle(t);
    expect(copied, [core.now.gift!.url]);

    core.become((s) => s.copyWith(gift: s.gift!.copyWith(seen: 1)));
    await settle(t);
    expect(find.text('Somebody opened the page'), findsOneWidget);
    core.become((s) => s.copyWith(gift: s.gift!.copyWith(sent: s.gift!.size ~/ 4)));
    await settle(t);
    expect(find.text('Going over, 25%'), findsOneWidget);
    core.become((s) => s.copyWith(gift: s.gift!.copyWith(done: 1)));
    await settle(t);
    expect(find.text('Somebody has it'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Back').first);
    await settle(t);
    expect(core.told.last, isA<StopGiving>());
    expect(core.now.gift, isNull);
  });

  testWidgets('far away: once, for a day, and it goes on when the screen is left', (t) async {
    await open(t);
    await t.tap(find.text('Far away'));
    await settle(t);
    expect(core.last<Give>().far, isTrue);
    expect(find.text('Works until Friday at 10:24'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Send the link'), 100);
    await t.tap(find.text('Send the link'));
    await settle(t);
    expect(share.did.single.$1, contains('#g='));
    await t.tap(find.bySemanticsLabel('Back').first);
    await settle(t);
    expect(core.now.gift?.far, isTrue);

    // Coming back shows the same link, and another thing asks before it ends it.
    core.told.clear();
    await open(t);
    expect(core.told, isEmpty);
    expect(find.text('Send them the link'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await open(t, thing: 'pasta');
    expect(find.text('A link you sent still works'), findsOneWidget);
    expect(core.told, isEmpty);
    await t.tap(find.text('Give this one'));
    await settle(t);
    expect(core.now.gift?.thing, 'pasta');
  });

  testWidgets('a link that was used says so', (t) async {
    await open(t);
    await t.tap(find.text('Far away'));
    await settle(t);
    core.become((s) => s.copyWith(gift: s.gift!.copyWith(done: 1)));
    await settle(t);
    expect(find.text('They have it'), findsOneWidget);
  });

  testWidgets('ending the link', (t) async {
    await open(t);
    await t.tap(find.text('Far away'));
    await settle(t);
    await t.scrollUntilVisible(find.text('End the link'), 100);
    await t.tap(find.text('End the link'));
    await settle(t);
    expect(core.now.gift, isNull);
  });

  testWidgets('what is not here yet comes first, then goes by itself', (t) async {
    core.story.parts['holiday']!['phone'] = .62;
    await open(t);
    expect(find.text('It comes to your phone first'), findsOneWidget);
    core.story.parts['holiday']!['phone'] = 1;
    await core.run(const SetField('holiday', 'note', 'x'));
    await settle(t);
    expect(core.now.gift?.thing, 'holiday');
    expect(find.byType(QrCard), findsOneWidget);
  });

  testWidgets('away from home off, no Wi-Fi, hidden: each says what helps', (t) async {
    core.become((s) => s.copyWith(settings: {...s.settings, 'away': false}));
    await open(t);
    await t.tap(find.text('Far away'));
    await settle(t);
    expect(find.text('Away from home is off'), findsOneWidget);
    await t.tap(find.text('Turn it on'));
    await settle(t);
    expect(core.now.on('away'), isTrue);
    expect(core.now.gift?.far, isTrue);
    for (final (code, says) in [
      ('no_link', 'Your phone is in no Wi-Fi'),
      ('locked', 'This one is hidden'),
      ('unknown', 'It cannot be given now'),
    ]) {
      await core.run(const StopGiving());
      await t.pumpWidget(const SizedBox());
      core.fails = AppFailure(code);
      await open(t);
      expect(find.text(says), findsOneWidget);
    }
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(core.now.gift, isNotNull);
  });

  testWidgets('other apps get it from here too', (t) async {
    await open(t);
    await t.tap(iconButton('Send it with another app'));
    await settle(t);
    expect(share.did, hasLength(1));
  });
}
