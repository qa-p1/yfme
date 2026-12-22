import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/look_at.dart';
import 'package:yfme/system/share_in.dart';
import 'package:yfme/thing/share.dart';
import 'package:yfme/ui/night.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';

/// Takes its time to drop, as a core does that starts with the page.
class SlowCore extends FakeCore {
  SlowCore() : super.of(Story.full());
  final drops = <Drop>[];
  Completer<void>? waits;

  @override
  Future<String> drop(Drop d) async {
    drops.add(d);
    await waits?.future;
    return super.drop(d);
  }
}

const _reel = 'https://www.instagram.com/reel/C5nonna15min/';

void main() {
  late SlowCore core;
  late StreamController<LinkLook> looks;
  late ShareIn into;
  setUp(() {
    core = SlowCore()..still();
    looks = StreamController();
    into = ShareIn(core);
  });
  tearDown(() => looks.close().ignore());

  List<Override> stand() => [
    shareInProvider.overrideWithValue(into),
    lookAtProvider.overrideWithValue((_) => looks.stream),
  ];
  const page = Night(child: SharePage());
  Future<void> show(WidgetTester t, {Size size = const Size(390, 1000)}) =>
      pumpScreen(t, const Pushed(page), core: core, size: size, overrides: stand());
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  const known = LinkLook(
    url: _reel,
    kind: 'video',
    title: 'One-pot tomato pasta, 15 minutes',
    creator: '@nonna.cooks',
    site: 'instagram.com',
    picture: 'fake:///pasta.t/x.jpg',
    size: 18 << 20,
    sure: true,
  );

  testWidgets('Share', (t) async {
    into.offer(const Shared([SharedItem(text: _reel)]));
    looks.add(known);
    await shoot(
      t,
      'Share',
      const Pushed(page),
      size: const Size(390, 883),
      light: false,
      overrides: stand(),
      before: () async {
        await t.enterText(find.byType(TextField), 'For Sunday. Buy basil.');
        await settle(t);
        await tap(t, find.text('Recipes'));
        await tap(t, find.text('Remind me'));
      },
    );
  });

  testWidgets('it is there at once, and kept before anything is known', (t) async {
    into.offer(const Shared([SharedItem(text: _reel)]));
    core.waits = Completer();
    await show(t);
    expect(find.text('Keep this reel'), findsOneWidget);
    expect(find.text(_reel), findsOneWidget);
    await t.tap(find.text('Keep it'));
    await settle(t);
    // The core still works on it, and the page is gone.
    expect(find.byType(SharePage), findsNothing);
    expect(object(core.drops.single.more['link'])['url'], _reel);
    core.waits!.complete();
    await settle(t);
  });

  testWidgets('title, picture and size fill in; what was chosen is in the drop', (t) async {
    into.offer(const Shared([SharedItem(text: _reel)]));
    await show(t);
    looks.add(const LinkLook(url: _reel, title: 'One-pot tomato pasta, 15 minutes'));
    await settle(t);
    expect(find.text('One-pot tomato pasta, 15 minutes'), findsOneWidget);
    expect(find.text('18 MB'), findsNothing);
    looks.add(known);
    await settle(t);
    expect(find.text('18 MB'), findsNWidgets(2));
    await t.enterText(find.byType(TextField), 'For Sunday. Buy basil.');
    await settle(t);
    await tap(t, find.text('Recipes'));
    await tap(t, find.text('To buy'));
    await tap(t, find.text('To buy'));
    await tap(t, find.text('Remind me'));
    await tap(t, find.text('On all devices'));
    await tap(t, find.text('Desk PC'));
    await tap(t, find.text('Keep it'));
    final d = core.drops.single;
    expect(
      (d.title, d.note, d.to),
      ('One-pot tomato pasta, 15 minutes', 'For Sunday. Buy basil.', 'pc'),
    );
    expect(d.collections, ['recipes']);
    expect(d.remind!.at!.weekday, DateTime.sunday);
    expect((await core.things(const Query(), limit: 1)).things.single.kind, 'reel');
  });

  testWidgets('a reminder without a time in the note is asked for', (t) async {
    into.offer(const Shared([SharedItem(text: 'Ask Sam')]));
    await show(t);
    expect(find.text('Keep this text'), findsOneWidget);
    await tap(t, find.text('Remind me'));
    await t.enterText(find.byType(TextField).last, 'tomorrow at 10:00');
    await settle(t);
    await tap(t, find.text('Remind me then'));
    expect(find.text('Friday at 10:00'), findsOneWidget);
    await tap(t, find.text('Remind me'));
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets('a new collection', (t) async {
    into.offer(const Shared([SharedItem(text: 'Ask Sam')]));
    await show(t);
    await t.dragUntilVisible(find.text('New'), find.text('Recipes'), const Offset(-200, 0));
    await tap(t, find.text('New'));
    await t.enterText(find.byType(TextField).last, 'Car');
    await tap(t, find.text('Make it'));
    await tap(t, find.text('Keep it'));
    final id = core.drops.single.collections.single;
    expect(core.story.collections[id]!['name'], 'Car');
  });

  testWidgets('closing keeps nothing', (t) async {
    final before = core.now.counts.things;
    into.offer(
      const Shared([SharedItem(path: 'fake:/house/a.jpg', name: 'House.jpg', size: 3 << 20)]),
    );
    await show(t);
    expect(find.text('Keep this photo'), findsOneWidget);
    expect(find.text('3 MB'), findsNWidgets(2));
    await tap(t, button('Close without keeping it'));
    expect(find.byType(SharePage), findsNothing);
    expect(core.drops, isEmpty);
    expect(core.now.counts.things, before);
    expect(into.now.value, isNull);
    await show(t);
    expect(find.text('Nothing to keep yet'), findsOneWidget);
    await tap(t, button('Close'));
    expect(find.byType(SharePage), findsNothing);
  });

  testWidgets('several, a problem of the site, and one that did not work before', (t) async {
    into.offer(
      const Shared([
        SharedItem(uri: 'content://1', name: 'a.jpg', mime: 'image/jpeg'),
        SharedItem(uri: 'content://2', name: 'b.jpg', mime: 'image/jpeg'),
      ]),
    );
    await show(t);
    expect(find.text('Keep 2 photos'), findsOneWidget);
    into.offer(const Shared([SharedItem(text: 'https://a.example/x')]));
    looks.add(
      const LinkLook(url: 'https://a.example/x', problem: AppFailure('needs_sign_in'), sure: true),
    );
    await settle(t);
    expect(find.text('Keep this page'), findsOneWidget);
    expect(find.textContaining('You can keep the link'), findsOneWidget);
    into.offer(
      const Shared(
        [SharedItem(text: 'Ask Sam')],
        problem: AppFailure('disk_full'),
        drop: Drop(text: 'Ask Sam', note: 'Soon', collections: ['cabin']),
      ),
    );
    await settle(t);
    expect(find.textContaining('The disk is full'), findsOneWidget);
    expect(find.text('Soon'), findsOneWidget);
  });

  testWidgets('fits everywhere', (t) async {
    into.offer(const Shared([SharedItem(text: _reel)]));
    looks.add(known);
    final copy = looks.stream.asBroadcastStream();
    await everywhere(
      t,
      () => page,
      overrides: [
        shareInProvider.overrideWithValue(into),
        lookAtProvider.overrideWithValue((_) => copy),
      ],
      sizes: const [Size(320, 640), Size(390, 844), Size(1100, 760)],
    );
    expect(find.byIcon(Ph.x), findsOneWidget);
  });
}
