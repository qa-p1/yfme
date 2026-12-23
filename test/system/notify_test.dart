import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/bell.dart';
import 'package:yfme/system/notify.dart';

import '../support/fake_bell.dart';
import '../support/told.dart';

/// Says what is to ring, as the core would.
class Planner extends ToldCore {
  List<Map<String, Object?>> rings = [];
  List<Map<String, Object?>> places = [];
  List<Map<String, Object?>> on = [];

  @override
  Future<Map<String, Object?>> ask(Ask a) async =>
      a.name == 'plan' ? {'rings': rings, 'places': places, 'on': on} : await super.ask(a);

  void ring(String thing, DateTime at, {Duration wait = Duration.zero, String text = ''}) =>
      rings.add({
        'thing': thing,
        'at': at.millisecondsSinceEpoch,
        'ring': at.add(wait).millisecondsSinceEpoch,
        'title': 'About $thing',
        'text': text,
      });
}

void main() {
  late Planner core;
  late FakeBell bell;
  late FakeMemory memory;
  late FakeWhere where;
  final now = DateTime(2026, 3, 12, 14, 5);
  setUp(() {
    core = Planner()..still();
    // The story brings its own clock.
    Clock.stop(now);
    bell = FakeBell();
    memory = FakeMemory();
    where = FakeWhere();
  });
  tearDown(Clock.reset);

  Notify make([FakeBell? b]) => Notify(core, b ?? bell, memory, where: where);
  DateTime after(int minutes) => now.add(Duration(minutes: minutes));

  test('hands the system what is to come, once', () async {
    core
      ..ring('a', after(5), text: 'The note')
      ..ring('b', after(60), wait: const Duration(minutes: 1));
    final n = make();
    await n.start();
    expect(bell.waiting.values.map((r) => (r.thing, r.at)), [('a', after(5)), ('b', after(61))]);
    expect(bell.waiting.values.first.text, 'The note');
    expect(bell.exact, [true, true]);
    await n.plan();
    expect(bell.handed, 2);
    // This device is in use now, so it rings first.
    core.rings[1]['ring'] = after(60).millisecondsSinceEpoch;
    await n.plan();
    expect(bell.handed, 3);
    expect(bell.waiting, hasLength(2));
    core.rings.removeAt(0);
    await n.plan();
    expect(bell.waiting.values.single.thing, 'b');
    await n.dispose();
  });

  test('without exact times it is told to be about then, and without the right nothing', () async {
    core.ring('a', after(5));
    bell.may = BellRight.late;
    await make().start();
    expect(bell.exact, [false]);
    final deaf = FakeBell(may: BellRight.none);
    memory = FakeMemory();
    final n = make(deaf);
    await n.start();
    expect(deaf.waiting, isEmpty);
    deaf.may = BellRight.exact;
    await n.plan();
    expect(deaf.waiting, hasLength(1));
  });

  test('what was missed while the device was off rings at the start, but only once', () async {
    core.ring('a', after(-30));
    await make().start();
    expect(bell.seen.values.single.thing, 'a');
    final again = FakeBell();
    await make(again).start();
    expect(again.seen, isEmpty);
  });

  test('what the system rang by itself does not ring again', () async {
    core.ring('a', after(5));
    await make().start();
    bell.ring('a');
    Clock.stop(after(6));
    final next = FakeBell()..seen.addAll(bell.seen);
    await make(next).start();
    expect(next.seen, hasLength(1));
    expect(next.handed, 0);
  });

  test('Done, In 10 minutes and Tomorrow', () async {
    final n = make();
    await n.start();
    bell.says.add((what: BellAnswer.done, thing: 'pasta', at: now));
    await pumpEventQueue();
    expect(core.last<RemindDone>().thing, 'pasta');
    bell.says.add((what: BellAnswer.ten, thing: 'pasta', at: now));
    await pumpEventQueue();
    expect(core.last<RemindLater>().at, after(10));
    bell.says.add((what: BellAnswer.tomorrow, thing: 'pasta', at: DateTime(2026, 3, 12, 9, 30)));
    await pumpEventQueue();
    expect(core.last<RemindLater>().at, DateTime(2026, 3, 13, 9, 30));
    String? opened;
    n.onOpen = (t) => opened = t;
    bell.says.add((what: BellAnswer.open, thing: 'pasta', at: now));
    await pumpEventQueue();
    expect(opened, 'pasta');
  });

  test('done elsewhere, or in yfme itself, takes the notification away', () async {
    core
      ..ring('a', after(-1))
      ..ring('b', after(-1));
    final n = make();
    await n.start();
    expect(bell.seen, hasLength(2));
    core.rings.removeAt(0);
    core.raise(const DoneElsewhere('a'));
    await pumpEventQueue();
    expect(bell.seen.values.single.thing, 'b');
    core.rings.clear();
    await n.plan();
    expect(bell.seen, isEmpty);
  });

  testWidgets('where the system does not plan, yfme waits itself', (t) async {
    final linux = FakeBell(plans: false);
    core
      ..ring('a', after(3))
      ..ring('b', after(20));
    final n = make(linux);
    await n.start();
    expect(linux.seen, isEmpty);
    Clock.stop(after(3));
    await t.pump(const Duration(minutes: 3));
    expect(linux.seen.values.single.thing, 'a');
    // The computer slept through it.
    Clock.stop(after(45));
    await t.pump(const Duration(minutes: 5));
    expect(linux.seen.values.map((r) => r.thing), ['a', 'b']);
    core.rings.clear();
    await n.plan();
    expect(linux.seen, isEmpty);
    n.dispose().ignore();
  });

  testWidgets('a change is planned after a moment, many of them once', (t) async {
    final n = make();
    await n.start();
    core.ring('a', after(5));
    for (var i = 0; i < 5; i++) {
      n.again();
    }
    await t.pump(const Duration(seconds: 2));
    expect(bell.handed, 1);
    n.dispose().ignore();
  });

  group('at a place', () {
    const home = (lat: 53.55, lon: 9.99);
    const near = (lat: 53.5511, lon: 9.99);
    const far = (lat: 53.60, lon: 9.99);

    void place({bool leaving = false}) => core.places = [
      {
        'thing': 'keys',
        'title': 'Water the plants',
        'place': Place(lat: home.lat, lon: home.lon, name: 'Home', leaving: leaving).toJson(),
      },
    ];

    test('it rings on arriving, not for being there already, and once', () async {
      place();
      where.here = home;
      final n = make();
      await n.start();
      await pumpEventQueue();
      expect(bell.seen, isEmpty);
      await n.at(far);
      expect(bell.seen, isEmpty);
      await n.at(near);
      expect(bell.seen.values.single.title, 'Water the plants');
      expect(bell.seen.values.single.text, 'You are at Home');
      bell.seen.clear();
      await n.at(home);
      expect(bell.seen, isEmpty);
    });

    test('leaving needs more than a jump, and a new start knows where it was', () async {
      place(leaving: true);
      where.here = home;
      final n = make();
      await n.start();
      await pumpEventQueue();
      await n.dispose();
      final m = make();
      where.here = null;
      await m.start();
      // 170 metres away: a position may be wrong by that.
      await m.at((lat: 53.55153, lon: 9.99));
      expect(bell.seen, isEmpty);
      await m.at(far);
      expect(bell.seen.values.single.text, 'You left Home');
    });

    test('a phone that watches places itself is asked once, and nobody follows it', () async {
      final fences = FakeFences();
      Notify make() => Notify(core, bell, memory, where: where, fences: fences);
      place();
      where.here = far;
      final n = make();
      await n.start();
      await pumpEventQueue();
      expect(fences.given.single.single, containsPair('thing', 'keys'));
      expect(where.followed, 0);
      await n.plan();
      expect(fences.given, hasLength(1));
      fences.talk.add((thing: 'keys', inside: true, rang: false));
      await pumpEventQueue();
      expect(bell.seen.values.single.text, 'You are at Home');
      fences.talk.add((thing: 'gone', inside: true, rang: false));
      await pumpEventQueue();
      expect(bell.seen, hasLength(1));
      core.places = [];
      await n.plan();
      expect(fences.given.last, isEmpty);
      await n.dispose();
    });

    test('being there when it is made does not ring, also without a position', () async {
      final fences = FakeFences();
      place();
      final n = Notify(core, bell, memory, where: where, fences: fences);
      await n.start();
      fences.talk.add((thing: 'keys', inside: true, rang: false));
      await pumpEventQueue();
      expect(bell.seen, isEmpty);
      await n.dispose();
      // But the first word after an hour is an arrival.
      memory = FakeMemory();
      final m = Notify(core, bell, memory, where: where, fences: fences);
      await m.start();
      Clock.stop(after(60));
      fences.talk.add((thing: 'keys', inside: true, rang: false));
      await pumpEventQueue();
      expect(bell.seen, hasLength(1));
      await m.dispose();
    });

    test('without the right the phone does not watch, and it is followed as before', () async {
      final fences = FakeFences(does: false);
      place();
      final n = Notify(core, bell, memory, where: where, fences: fences);
      await n.start();
      expect(where.followed, 1);
      fences.does = true;
      await n.plan();
      expect(fences.given, hasLength(2));
      await n.dispose();
    });

    test('nobody is followed without such a reminder', () async {
      final n = make();
      await n.start();
      expect(where.followed, 0);
      place();
      await n.plan();
      await n.plan();
      expect(where.followed, 1);
    });

    test('now and then a phone only looks once', () async {
      place();
      memory.all = {
        'given': <String, Object?>{},
        'inside': <String, Object?>{'keys': false},
      };
      where.here = home;
      await make().once();
      expect(bell.seen, hasLength(1));
    });

    test('metres', () {
      expect(Notify.metres(home, near), closeTo(122, 2));
      expect(Notify.metres(home, home), 0);
    });
  });

  test('what waits here rings when somebody sits down, once', () async {
    core.on = [
      {'thing': 'print', 'title': 'Print the ticket'},
    ];
    final n = make();
    await n.start();
    expect(bell.seen, isEmpty);
    core
      ..raise(const SatDown())
      ..raise(const SatDown());
    await pumpEventQueue();
    expect(bell.seen.values.single.title, 'Print the ticket');
    core.on = [];
    await n.plan();
    expect(bell.seen, isEmpty);
  });

  test('what the system gives back', () {
    final r = Ring(id: 1, thing: 'a', at: now, title: 'A');
    expect(answeredOf(null, r.tag), (what: BellAnswer.open, thing: 'a', at: now));
    expect(answeredOf('ten', r.tag)!.what, BellAnswer.ten);
    // Windows gives what stands behind the button for both.
    final windows = r.tag.replaceFirst('open', 'done');
    expect(answeredOf(windows, windows)!.what, BellAnswer.done);
    expect(answeredOf('done', 'something else'), isNull);
    expect(answeredOf(null, null), isNull);
  });

  test('the file of what rang', () async {
    final dir = Directory.systemTemp.createTempSync('yfme-rung');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = FileMemory('${dir.path}/rung.json');
    expect(await f.read(), isEmpty);
    await f.write({
      'given': {'1': 2},
    });
    expect(object((await f.read())['given'])['1'], 2);
    File(f.path).writeAsStringSync('{half');
    expect(await f.read(), isEmpty);
  });

  test('what rang is written down one after the other', () async {
    final dir = Directory.systemTemp.createTempSync('yfme rang');
    addTearDown(() => dir.deleteSync(recursive: true));
    final memory = FileMemory('${dir.path}/rang.json');
    await Future.wait([
      for (var i = 0; i < 20; i++) memory.write({'n': i}),
    ]);
    expect(await memory.read(), {'n': 19});
  });
}
