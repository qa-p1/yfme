import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/router.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

import '../support/pump.dart';
import '../support/saved_core.dart';

/// What the real core gives too, only not to the questions that were saved: a rule on something else, no paper on the picture.
const _known = {
  'state: .me.seen', 'state: .nearby[].', 'state: .transfers[].to', //
  'rules: .rules[].then[].', 'rules: .rules[].when.', //
  'copy: .files',
  'paper: .corners',
  'suits: .collection',
  'watched: .folders[].device',
  'watched: .folders[].to',
};

/// Maps whose keys are data.
const _open = {
  'days',
  'tags',
  'kinds',
  'all_kinds',
  'taking',
  'jobs',
  'per_euro',
  'settings',
  'bad',
  'f',
  'wants',
  'save', //
};

/// All that stands in an answer, as paths: `rules[].when`.
Map<String, Type> paths(Object? v, [String at = '']) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final e in m.entries)
      if (e.value != null) '$at.${e.key}': _type(e.value),
    for (final e in m.entries)
      if (!_open.contains(e.key)) ...paths(e.value, '$at.${e.key}'),
  },
  final List<Object?> l => {for (final x in l) ...paths(x, '$at[]')},
  _ => const {},
};

Type _type(Object? v) => switch (v) {
  num _ => num,
  Map<Object?, Object?> _ => Map,
  List<Object?> _ => List,
  _ => v.runtimeType,
};

void main() {
  setUpAll(loadFonts);
  final saved = SavedCore.saved;

  group('the story and the core answer the same questions in the same shape', () {
    // What the story is asked, so that it has something to say to each.
    const args = <String, Map<String, Object?>>{
      'blocks': {'thing': 'cabin'},
      'boxes': {'thing': 'dentist'},
      'compare': {'a': 'one\ntwo', 'b': 'one\nthree'},
      'copy': {'thing': 'sunrise'},
      'edit_picture': {'thing': 'sunrise'},
      'facts': {'text': '12 March 2026\ntotal 129.00\n2 years warranty'},
      'file': {'thing': 'studio', 'path': 'Mix.wav'},
      'folder': {'thing': 'studio', 'at': ''},
      'id': {'start': 'past'},
      'may_watch': {'path': '/home/me/Downloads'},
      'bring_look': {'path': '/home/me/_chat.txt'},
      'pdf': {
        'do': 'count',
        'things': ['contract'],
      },
      'code': {'text': 'Your code is 482913'},
      'restore_look': {'folder': '/stick', 'password': backupPassword},
      'rules_try': {
        'rule': {
          'when': {'kind': 'photo'},
        },
      },
      'suits': {'thing': 'pasta'},
      'sum': {'text': '18% of 129'},
      'translate': {'text': 'Hello', 'from': 'en', 'to': 'de'},
      'versions': {'thing': 'cabinnote'},
      'warranty': {'bought': '2026-03-12', 'months': 24},
      'wave': {'thing': 'voice', 'bars': 12},
      'when': {'text': 'tomorrow at half nine call Sam'},
      'where': {'thing': 'studio'},
    };
    const lists = {
      'runs',
      'thing',
      'things',
      'things_hidden',
      'things_removed',
      'find',
      'find_filters',
    };
    for (final name in saved.keys.where((n) => !lists.contains(n) && n != 'state_phone')) {
      test(name, () async {
        Clock.start(Story.now);
        addTearDown(Clock.reset);
        final story = FakeCore.full(on: 'pc')..still();
        await story.run(const Unlock(pin: '2580'));
        final said = await story.ask(Ask(name, args[name] ?? const {}));
        final (real, fake) = (paths(saved[name]), paths(said));
        final wrong = {
          for (final e in fake.entries)
            if (real[e.key] == null)
              'only in the story, $name: ${e.key}'
            else if (real[e.key] != e.value)
              '${e.key} is ${real[e.key]} in the core and ${e.value} in the story',
        }..removeWhere((w) => _known.any((k) => w.contains(', $k')));
        expect(wrong, isEmpty);
      });
    }
  });

  test('commands give back the same', () async {
    Clock.start(Story.now);
    addTearDown(Clock.reset);
    final story = FakeCore.full(on: 'pc')..still();
    final real = saved['runs']!;
    for (final c in const <Command>[
      Attach('cabin', [DropFile(path: '/home/me/extra.png', name: 'extra')]),
      Bring('/home/me/_chat.txt'),
      CopyThing('copy1'),
      SetShortcuts(),
      SaveCollection({'name': 'Walks'}),
      FreeUp(),
      Give('sunrise', far: false),
      AddPlugin('/home/me/shout'),
      TakeOut('/home/me/out'),
    ]) {
      final name = str(c.toJson()['t']);
      // An answer of one word comes as `value` from the bridge.
      final mine = real[name] is Map ? paths(real[name]) : {'.value': String};
      for (final e in paths(await story.run(c)).entries) {
        expect(mine[e.key], e.value, reason: '$name ${e.key}');
      }
    }
  });

  test('every model reads it, and loses nothing', () {
    for (final name in ['state', 'state_phone']) {
      final s = CoreState.fromJson(saved[name]!);
      expect(CoreState.fromJson(s.toJson()), s);
      expect(s.me.id, isNotEmpty);
      expect(s.devices, hasLength(1));
    }
    final s = CoreState.fromJson(saved['state']!);
    expect((s.offer?.code.length, s.gift?.thing, s.clip?.clip), (6, 'photo', 'text'));
    expect(s.transfers.map((t) => (t.id, t.state)), contains(('big', TransferState.paused)));
    expect(s.transfers.map((t) => (t.id, t.why)), contains(('save/failed', 'needs_sign_in')));
    for (final e in saved['thing']!.entries) {
      final t = Thing.fromJson(object(e.value));
      expect(Thing.fromJson(t.toJson()), t, reason: e.key);
      expect(t.name, isNotEmpty, reason: e.key);
    }
    final found = Found.fromJson(saved['find']!);
    expect(found.words.first.thing.id, 'reel');
    expect(found.words.first.match, isNotEmpty);
    expect(Found.fromJson(saved['find_filters']!).understood.from, 'pc');
  });

  for (final (which, size) in const [
    ('state', Size(1280, 800)),
    ('state', Size(390, 844)),
    ('state_phone', Size(390, 844)),
  ]) {
    testWidgets('every page is made of it: $which, ${size.width.toInt()} wide', (t) async {
      final core = SavedCore(state: which);
      Clock.start(
        DateTime.fromMillisecondsSinceEpoch(whole(object(saved['thing']!['text'])['at'])),
      );
      addTearDown(Clock.reset);
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      // The phone was not set up by hand; the state says so.
      await t.pumpWidget(Yfme(key: UniqueKey(), core: core, first: '/chat'));
      await settle(t);
      if (!core.now.setUp) return;
      final router = GoRouter.of(t.element(find.byType(Scaffold).first));
      final things = saved['thing']!.keys;
      final all = [
        for (final r in allRoutes.where((r) => r != '/welcome'))
          if (r.contains(':id') && !r.startsWith('/devices') && !r.startsWith('/collections'))
            for (final id in things)
              if (r != '/friend/:id' ||
                  Thing.fromJson(object(saved['thing']![id])).files.isNotEmpty)
                r.replaceFirst(RegExp(':ids?'), id)
              else
                r
                    .replaceFirst('/devices/:id', '/devices/phone')
                    .replaceFirst('/collections/:id', '/collections/recipes'),
        for (final tab in ['photos', 'files', 'links', 'voice']) '/library?tab=$tab',
        for (final c in ['receipts', 'tickets', 'codes', 'places']) '/collections/$c',
        for (final tab in ['restore', 'bring', 'out']) '/backup?tab=$tab',
        '/history?thing=photo',
        '/search?q=tomato',
      ];
      for (final at in all) {
        router.go(at);
        await settle(t);
        expect(t.takeException(), isNull, reason: at);
      }
      expect(core.missing, isEmpty);
    });
  }
}
