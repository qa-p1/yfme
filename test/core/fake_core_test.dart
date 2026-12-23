import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';

void main() {
  late FakeCore core;
  setUp(() => core = FakeCore.full()..still());
  tearDown(() => core.dispose());

  Future<List<Thing>> all(Query q, {int limit = 100}) async {
    final out = <Thing>[];
    String? before;
    do {
      final p = await core.things(q, before: before, limit: limit);
      out.addAll(p.things);
      before = p.before;
    } while (before != null);
    return out;
  }

  Future<List<String>> ids(Query q, [int limit = 10]) async => [
    for (final t in (await core.things(q, limit: limit)).things) t.id,
  ];

  Matcher fails(String code) => throwsA(isA<AppFailure>().having((e) => e.code, 'code', code));

  group('the story', () {
    test('has the numbers of the pictures', () async {
      final s = core.now;
      expect(s.counts.things, 4218);
      expect(s.counts.of('reel') + s.counts.of('video'), 312);
      expect(s.counts.of('photo'), 2907);
      expect(s.counts.of('file') + s.counts.of('folder'), 841);
      expect(s.counts.of('link'), 158);
      expect(s.counts.of('voice'), 64);
      expect(s.counts.reminders, 5);
      expect([for (final d in s.all) d.name], ['This phone', 'Desk PC', 'Home server', 'iPad']);
      const shelves = {'reel', 'video', 'photo', 'file', 'folder', 'link'};
      final here = core.story.living.where(
        (t) => shelves.contains(t.kind) && (core.story.parts[t.id]?['phone'] ?? 1) >= 1,
      );
      expect(here.length, s.me.things);
    });

    test('has the two days of the chat, newest first', () async {
      final now = Story.now;
      expect(await ids(Query(since: DateTime(now.year, now.month, now.day))), [
        'wifi',
        'holiday',
        'pasta',
        'contract',
      ]);
      final yesterday = await ids(Query(since: DateTime(2026, 4), until: DateTime(2026, 4, 2)));
      expect(yesterday.reversed, [
        'cabin',
        'tinyhouse',
        'voice',
        'dentist',
        'shopping',
        'headphones',
        'studio',
        'parked',
        'stash',
        'sum',
      ]);
      expect((await core.thing('pasta'))!.devices, 4);
      expect((await core.thing('wifi'))!.devices, 3);
    });

    test('has collections, days, receipts and what was saved twice', () async {
      final c = await core.ask(const Ask('collections'));
      expect(
        {for (final x in listOf(c['collections'], object)) x['name']: x['count']},
        {'Recipes': 47, 'Cabin trip': 31, 'Workouts': 22, 'To buy': 18, 'Home': 63, 'Work': 140},
      );
      expect(object(c['sorted']), {'receipts': 86, 'tickets': 2, 'codes': 0, 'places': 19});
      final days = object((await core.ask(const Ask('days')))['days']);
      expect(days['2026-03-14'], 9);
      expect(
        [
          1,
          4,
          7,
          8,
          11,
          15,
          18,
          21,
          22,
          25,
          28,
          29,
        ].map((d) => days['2026-03-${'$d'.padLeft(2, '0')}']),
        everyElement(isNull),
      );
      final storage = await core.ask(const Ask('storage'));
      expect(storage['twice'], 14);
      final groups = listOf((await core.ask(const Ask('twice')))['groups'], (g) => listOf(g, str));
      final again = [for (final g in groups) core.story.things[g.last]!.size];
      expect(again.fold<int>(0, (n, x) => n + x), 320 * 1024 * 1024);
    });

    test('is found as on the pictures', () async {
      final f = await core.find('tomato');
      expect(
        [for (final h in f.words) (h.thing.id, h.field, h.before, h.match, h.after, h.ms)],
        [
          ('pasta', 'said', 'six hundred grams of ', 'tomato', '', 6000),
          ('market', 'read', '', 'Tomato', ' 2.40', null),
          ('shopping', 'text', '', 'Tomato', 'es, basil, pasta', null),
          ('garden', 'read', '', 'tomato', ' plants need six hours of sun', null),
        ],
      );
      expect([for (final h in f.meaning) (h.thing.id, h.field)], [('sunday', 'meaning')]);
      expect(f.ms, 40);
      final g = await core.find('someone lifting weights');
      expect(
        [for (final h in g.meaning) (h.field, h.thing.main!.ms! ~/ 1000)],
        [('picture', 31), ('picture', 64), ('picture', 22), ('maybe', 15), ('maybe', 48)],
      );
    });

    test('plain sentences become filters', () async {
      final pdf = await core.find('pdf from last week');
      expect((pdf.understood.ext, pdf.text), ('pdf', ''));
      expect([for (final h in pdf.words) h.thing.id], ['ticket', 'film']);
      expect((await core.find('things I never opened')).understood.opened, false);
      expect((await core.find('from Desk PC')).understood.from, 'pc');
      final about = await core.find('reels about cooking');
      expect((about.understood.kinds.single, about.text), ('reel', 'cooking'));
      for (final odd in ['"', '*', '(', '', '  ', '" OR 1', 'नमस्ते']) {
        await core.find(odd);
      }
    });

    test('remembers five things, and reads times and sums', () async {
      final r = await core.ask(const Ask('reminders'));
      expect(
        [for (final c in listOf(r['coming'], object)) c['title']],
        [
          'Dentist',
          'Train to the cabin',
          'One-pot tomato pasta',
          'Buy basil',
          'Headphone warranty ends',
        ],
      );
      final todo = listOf(r['todo'], object);
      expect((todo.where((t) => t['done'] == true).length, todo.length), (2, 5));
      expect('${r['later']}', isNot(contains('sea')));
      expect((await core.find('sea')).words.where((h) => h.thing.id == 'letter'), isEmpty);
      final w = object(
        (await core.ask(const Ask('when', {'text': 'dentist tomorrow at half nine'})))['when'],
      );
      expect((moment(w['at']), w['text']), (DateTime(2026, 4, 3, 9, 30), 'dentist'));
      expect((await core.ask(const Ask('when', {'text': 'a plain line'})))['when'], isNull);
      final sum = object((await core.ask(const Ask('sum', {'text': '18% of 129'})))['answer']);
      expect(sum['text'], '23.22');
      expect((await core.ask(const Ask('sum', {'text': '1/0'})))['answer'], isNull);
      final old = await core.ask(const Ask('old'));
      expect((object(old['thing'])['id'], old['years']), ('shoes', 2));
    });

    test('the same from the computer', () {
      final c = FakeCore.full(on: 'pc');
      expect((c.now.me.name, c.now.device('phone')!.name), ('Desk PC', 'My phone'));
      expect(c.now.me.keep.limit, 1024 * 1024 * 1024 * 1024);
    });
  });

  group('lists', () {
    test('paging gives everything once, in every order', () async {
      for (final sort in ['', 'old', 'size', 'name']) {
        final list = await all(Query(sort: sort), limit: 97);
        expect({for (final t in list) t.id}.length, list.length, reason: sort);
        expect(list.length, core.story.living.length, reason: sort);
      }
    });

    test('a thing that arrives meanwhile moves nothing', () async {
      final first = await core.things(const Query(), limit: 5);
      await core.drop(const Drop(text: 'new'));
      final second = await core.things(const Query(), before: first.before, limit: 5);
      final ids = [...first.things, ...second.things].map((t) => t.id);
      expect(ids.toSet().length, 10);
      expect((await core.things(const Query(), limit: 1)).things.single.words, 'new');
    });

    test('every filter filters', () async {
      expect(await ids(const Query(tag: 'dinner')), ['pasta']);
      expect(await ids(const Query(host: 'tinylife.example'), 1), ['tinyhouse']);
      expect(await ids(const Query(fact: 'seat')), ['ticket', 'film']);
      expect(await ids(const Query(kinds: {'clip'}, pinned: true)), ['copy6']);
      expect(await ids(const Query(removed: true)), ['oldlist', 'blurry', 'dance']);
      expect((await all(const Query(clips: true))).length, core.story.living.length + 6);
      expect((await all(const Query(opened: false))).every((t) => !t.yes('opened')), isTrue);
      final large = (await core.things(const Query(sort: 'size'), limit: 2)).things;
      expect([for (final t in large) t.id], ['studio', 'holiday']);
      await expectLater(core.things(const Query(hidden: true)), fails('locked'));
    });
  });

  group('commands', () {
    test('writing drops at once and tells everybody', () async {
      final told = core.changed.first;
      final id = await core.drop(const Drop(text: '3 + 4'));
      expect(await told, {id});
      final t = (await core.thing(id))!;
      expect((t.kind, object(t.f['answer'])['text']), ('sum', '7'));
      expect(core.now.counts.of('sum'), 2);
      await expectLater(core.drop(const Drop(text: '  ')), fails('refused'));
    });

    test('a link is saved after a while', () async {
      final id = await core.drop(const Drop(text: 'https://www.instagram.com/reel/abc/'));
      expect((await core.thing(id))!.saveState, 'saving');
      core.tick();
      final t = (await core.thing(id))!;
      expect((t.kind, t.saveState, t.main!.mime), ('reel', '', 'video/mp4'));
    });

    test('ticking, removing, bringing back, emptying', () async {
      final (field, _) = tickLines('Tomatoes\nBasil')[1];
      await core.run(SetField('shopping', field, true));
      expect((await core.thing('shopping'))!.yes(field), isTrue);
      await core.run(SetField('shopping', field, null));
      expect((await core.thing('shopping'))!.f, isNot(contains(field)));
      await core.run(const Remove(['pasta']));
      expect((core.now.counts.things, core.now.counts.removed), (4217, 4));
      expect((await core.find('tomato')).words.first.thing.id, 'market');
      await core.run(const BringBack(['pasta']));
      expect(core.now.counts.things, 4218);
      await core.run(const EmptyRemoved());
      expect(core.now.counts.removed, 0);
      await expectLater(core.run(const SetField('nobody', 'title', 'x')), fails('not_found'));
      await expectLater(core.run(const SetField('pasta', 'on/pc', 1)), fails('refused'));
    });

    test('the lock opens with the PIN and shows what is hidden', () async {
      await expectLater(core.run(const Unlock(pin: '0000')), fails('wrong_password'));
      await core.run(const Unlock(pin: '2580'));
      expect((await all(const Query(hidden: true))).length, 3);
      await core.run(const Hide(['parked']));
      expect((await core.find('lift')).words, isEmpty);
      await core.run(const LockNow());
      await expectLater(core.thing('parked'), fails('locked'));
    });

    test('a transfer moves, stops, goes on and arrives', () async {
      Transfer holiday() => core.now.transfers.firstWhere((t) => t.id == 'holiday');
      final before = holiday().done;
      core.tick(const Duration(seconds: 1));
      expect(holiday().done - before, 112 * 1024 * 1024);
      await core.run(const PauseMove(id: 'holiday'));
      final still = holiday().done;
      core.tick();
      expect(holiday().done, still);
      await core.run(const PauseMove(id: 'holiday', paused: false));
      core.tick(const Duration(minutes: 10));
      expect(holiday().state, TransferState.done);
      expect((await core.thing('holiday'))!.devices, 3);
    });

    test('one file of a folder comes alone', () async {
      await core.run(const Get('studio', path: 'Final cut v7.mov'));
      core.tick(const Duration(hours: 1));
      final list = listOf(
        (await core.ask(const Ask('folder', {'thing': 'studio'})))['list'],
        object,
      );
      expect(list.firstWhere((x) => x['name'] == 'Final cut v7.mov')['here'], 1);
      expect((await core.thing('studio'))!.isHere, isFalse);
      expect((await core.ask(const Ask('folder', {'thing': 'studio'})))['files'], 1204);
    });

    test('space is freed only when another device has it all', () async {
      expect(whole((await core.run(const FreeUp()))['bytes']) / (1 << 30), closeTo(6.2, .01));
      expect((await core.ask(const Ask('free')))['bytes'], 0);
      await expectLater(core.run(const LetGo('poster')), fails('not_found'));
      core.story.parts['pasta'] = {'phone': 1, 'pc': 0, 'server': 0, 'ipad': 1};
      await expectLater(core.run(const LetGo('pasta')), fails('no_copy'));
    });

    test('a new collection gives its id, a removed one keeps its things', () async {
      final made = await core.run(const SaveCollection({'name': 'Garden'}));
      expect(core.now.counts.collections, 7);
      await core.run(RemoveCollection(str(made['value'])));
      await core.run(const RemoveCollection('recipes'));
      expect(core.now.counts.collections, 5);
      expect(await core.thing('pasta'), isNotNull);
    });

    test('a note keeps what it was, and gets it back', () async {
      await core.run(const SetField('dough', 'text', 'Only flour'));
      final v = listOf(
        (await core.ask(const Ask('versions', {'thing': 'dough'})))['versions'],
        object,
      );
      expect(str(v.single['text']), startsWith('500 g flour'));
      await core.run(Restore('dough', str(v.single['id'])));
      expect((await core.thing('dough'))!.words, startsWith('500 g flour'));
    });

    test('passwords and ignored apps are never kept', () async {
      expect(await core.run(const TakeCopy({'text': 'hunter2', 'secret': true})), isEmpty);
      expect(await core.run(const TakeCopy({'text': 'hunter2', 'app': 'KeePassXC'})), isEmpty);
      final a = await core.run(const TakeCopy({'text': '#9c2bb0'}));
      expect(core.now.clip!.colour, '#9C2BB0');
      expect(await core.run(const TakeCopy({'text': '#9c2bb0'})), a);
    });

    test('a rule is tried, a reminder answered, a device asleep', () async {
      final tried = await core.ask(
        const Ask('rules_try', {
          'rule': {
            'when': {'ext': 'pdf'},
          },
        }),
      );
      expect(
        [for (final t in listOf(tried['things'], object)) t['thing']],
        ['contract', 'ticket', 'film'],
      );
      await core.run(const RemindDone('dentist'));
      expect(core.now.counts.reminders, 4);
      await expectLater(core.run(const DoOn('ipad', {'t': 'ring'})), fails('no_link'));
    });

    test('a download, a backup and a gift go on', () async {
      await core.run(const JobOn('translate:en-de'));
      expect(core.now.job('translate:en-de').getting, isTrue);
      for (var i = 0; i < 12; i++) {
        core.tick();
      }
      expect(core.now.job('translate:en-de').ready, isTrue);
      final done = core.events.firstWhere((e) => e is BackedUp);
      await core.run(const Backup(''));
      expect(core.now.backup, const Steps(of: 10));
      for (var i = 0; i < 12; i++) {
        core.tick();
      }
      await done;
      expect(core.now.backup, isNull);
      await core.run(const Give('pasta'));
      expect(core.now.gift!.url, startsWith('http://192.168.'));
      await core.run(const StopGiving());
      expect(core.now.gift, isNull);
    });
  });

  group('the first day', () {
    late FakeCore first;
    setUp(() => first = FakeCore.empty()..still());

    test('is empty until a code brings the chat', () async {
      expect((first.now.setUp, first.now.counts.things), (false, 0));
      await expectLater(first.run(const JoinCode('pc', '111 111')), fails('wrong_code'));
      await first.run(const JoinCode('pc', '730 462'));
      expect((first.now.setUp, first.now.counts.things), (true, 4218));
    });

    test('three wrong codes make a new one', () async {
      for (final code in ['wrong_code', 'wrong_code', 'old_code']) {
        await expectLater(first.run(const JoinCode('pc', '1')), fails(code));
      }
    });

    test('two chats ask before they become one, and both stay', () async {
      await first.drop(const Drop(text: 'mine'));
      final ask = first.events.firstWhere((e) => e is PairAsk);
      await first.run(const JoinCode('pc', '730462'));
      expect((await ask as PairAsk).ours, 1);
      expect(first.now.counts.things, 1);
      await first.run(const AnswerJoin(true));
      expect(first.now.counts.things, 4219);
      expect((await first.find('mine')).words.length, 1);
    });

    test('a backup brings it all back', () async {
      const folder = '/media/Blue disk';
      await expectLater(
        first.run(const RestoreBackup(folder, password: 'x')),
        fails('wrong_password'),
      );
      await first.run(const RestoreBackup(folder, password: 'blue disk'));
      expect(first.now.counts.things, 4218);
    });
  });

  test('every question has an answer', () async {
    const args = {
      'text': '3 + 4',
      'thing': 'pasta',
      'bought': '2026-03-12',
      'folder': '/media/Blue disk',
      'password': 'blue disk',
      'path': '/home/me/Pictures',
      'from': 'en',
      'to': 'de',
      'start': 'pas',
      'pages': ['a', 'b'],
      'things': ['contract'],
      'do': 'count',
      'rule': {'when': <String, Object?>{}},
      'a': 'one\ntwo',
      'b': 'one\nthree',
    };
    await core.run(const Unlock(pin: '2580'));
    for (final name in _questions) {
      final thing = name == 'folder' ? 'studio' : 'pasta';
      expect(await core.ask(Ask(name, {...args, 'thing': thing})), isNotEmpty, reason: name);
    }
    await expectLater(core.ask(const Ask('nonsense')), fails('not_supported'));
  });

  testWidgets('transfers move while somebody looks, and no timer stays', (t) async {
    final c = FakeCore.full();
    final seen = <int>[];
    final looking = c.states.listen((s) => seen.add(s.transfers.first.done));
    await t.pump(const Duration(seconds: 2));
    expect(seen.length, greaterThan(3));
    expect(seen.last, greaterThan(seen.first));
    looking.cancel().ignore();
    final last = c.now.transfers.first.done;
    await t.pump(const Duration(seconds: 2));
    expect(c.now.transfers.first.done, last);
    // A command takes its time.
    var done = false;
    c.run(const Remove(['pasta'])).then((_) => done = true).ignore();
    await t.pump(const Duration(milliseconds: 100));
    expect((done, c.now.counts.things), (false, 4218));
    await t.pump(const Duration(milliseconds: 100));
    expect((done, c.now.counts.things), (true, 4217));
  });
}

const _questions = [
  'days',
  'collections',
  'tags',
  'storage',
  'versions',
  'versioned',
  'compare',
  'when',
  'folder',
  'where',
  'days_left',
  'free',
  'twice',
  'key',
  'blocks',
  'sum',
  'state',
  'id',
  'facts',
  'code',
  'warranty',
  'plan',
  'reminders',
  'old',
  'rules',
  'rules_try',
  'watched',
  'may_watch',
  'plugins',
  'backup',
  'restore_look',
  'check_words',
  'bring_look',
  'copy',
  'boxes',
  'to_read',
  'wave',
  'languages',
  'translate',
  'suits',
  'fits',
  'may_paste',
  'edit_picture',
  'picture_size',
  'pdf',
  'paper',
  'scan_page',
  'scan_pdf',
];
