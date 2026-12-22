import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/nearby.dart';

import '../support/told.dart' show ToldCore;

/// A core that says who this phone is.
class _Core extends ToldCore {
  int port = 4711;
  Map<String, String> words = {'h': 'aaaa'};
  bool knows = true;

  final _events = StreamController<CoreEvent>.broadcast(sync: true);
  @override
  Stream<CoreEvent> get events => _events.stream;
  void offer() => _events.add(const OfferChanged());

  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    if (a.name != 'near') return super.ask(a);
    if (!knows) throw const AppFailure('not_supported', why: 'question');
    return {'port': port, 'words': words};
  }

  List<List<Map<String, Object?>>> get hears => [for (final n in told.whereType<Near>()) n.list];
}

/// A network without a network.
class _Air implements NearbySystem {
  final did = <String>[];
  final said = <HeardService>[];
  bool refuses = false;
  late ValueChanged<HeardService> found;
  late ValueChanged<String> lost;
  late VoidCallback problem;

  @override
  Future<void> say(HeardService me) async {
    did.add('say');
    said.add(me);
  }

  @override
  Future<void> quiet() async => did.add('quiet');
  @override
  Future<void> listen({
    required ValueChanged<HeardService> onFound,
    required ValueChanged<String> onLost,
    required VoidCallback onProblem,
  }) async {
    did.add('listen');
    if (refuses) throw const AppFailure('no_permission');
    found = onFound;
    lost = onLost;
    problem = onProblem;
  }

  @override
  Future<void> deaf() async => did.add('deaf');
}

void main() {
  const desk = HeardService(
    name: 'd1',
    addresses: ['192.168.1.20', 'fe80::1%wlan0', '127.0.0.1', 'nonsense'],
    port: 5000,
    words: {'h': 'bbbb'},
  );
  const pairing = HeardService(
    name: 'p1',
    addresses: ['192.168.1.21', '2001:db8::5'],
    port: 5001,
    words: {'h': 'cccc', 'p': '1', 'id': 'id-of-it', 'name': 'iPad', 'kind': 'ipad'},
  );
  late _Core core;
  late _Air air;
  late Nearness near;
  setUp(() {
    core = _Core()..still();
    air = _Air();
    near = Nearness(core, air);
  });
  const soon = Duration(milliseconds: 250);

  testWidgets('says who it is, and hands in all it heard at once', (t) async {
    await near.start();
    expect(air.did..sort(), ['listen', 'say']);
    expect(air.said.single.port, 4711);
    expect(air.said.single.words, core.words);
    expect(air.said.single.name, matches(RegExp(r'^[0-9a-f]{12}$')));
    air
      ..found(desk)
      ..found(pairing);
    await t.pump(soon);
    expect(core.hears, [
      [
        {
          'h': 'bbbb',
          'addrs': ['192.168.1.20'],
          'port': 5000,
        },
        {
          'h': 'cccc',
          'addrs': ['192.168.1.21', '2001:db8::5'],
          'port': 5001,
          'id': 'id-of-it',
          'name': 'iPad',
          'kind': 'ipad',
        },
      ],
    ]);
    air.lost('d1');
    await t.pump(soon);
    expect(core.hears.last.single['h'], 'cccc');
    await near.stop();
  });

  testWidgets('leaves out itself, and what is no yfme', (t) async {
    await near.start();
    air
      ..found(HeardService(name: 'x', addresses: const ['10.0.0.1'], port: 1, words: core.words))
      ..found(const HeardService(name: 'y', addresses: ['10.0.0.1'], port: 1))
      ..found(const HeardService(name: 'z', port: 1, words: {'h': 'dddd'}));
    await t.pump(soon);
    expect(core.hears, isEmpty);
    await near.stop();
  });

  testWidgets('says its name only while the pairing page is open', (t) async {
    await near.start();
    core
      ..words = {'h': 'aaaa', 'p': '1', 'id': 'me', 'name': 'My phone', 'kind': 'android'}
      ..offer();
    await t.pump();
    expect(air.said.last.words['name'], 'My phone');
    expect(air.said.last.name, isNot(air.said.first.name));
    core
      ..words = {'h': 'aaaa'}
      ..offer();
    await t.pump();
    expect(air.said.last.words.keys, ['h']);
    core.offer();
    await t.pump();
    expect(air.said.length, 3, reason: 'the same is not said again');
    // The port changed with the network.
    core.port = 4712;
    await t.pump(const Duration(seconds: 31));
    expect(air.said.last.port, 4712);
    await near.stop();
    expect(air.did.last, 'quiet');
  });

  testWidgets('rests while the app is not in front', (t) async {
    await near.start();
    void to(AppLifecycleState s) => near.didChangeAppLifecycleState(s);
    to(AppLifecycleState.paused);
    await t.pump();
    expect(air.did.sublist(2), ['deaf', 'quiet']);
    await t.pump(const Duration(minutes: 5));
    expect(air.did.length, 4);
    expect(core.hears, isEmpty, reason: 'the core keeps what it knows');
    to(AppLifecycleState.resumed);
    await t.pump();
    expect(air.did.sublist(4)..sort(), ['listen', 'say']);
    await near.stop();

    air.did.clear();
    near = Nearness(core, air, staysInBackground: true);
    await near.start();
    to(AppLifecycleState.paused);
    await t.pump();
    expect(air.did.last, 'deaf', reason: 'Android goes on saying who it is');
    await near.stop();
  });

  testWidgets('tries again after the system refused', (t) async {
    air.refuses = true;
    await near.start();
    air.refuses = false;
    await t.pump(const Duration(seconds: 31));
    expect(air.did.where((d) => d == 'listen').length, 2);
    air.problem();
    await t.pump(const Duration(seconds: 31));
    expect(air.did.where((d) => d == 'listen').length, 3);
    await near.stop();
  });

  testWidgets('hears others even when the core cannot say who this is', (t) async {
    core.knows = false;
    await near.start();
    expect(air.said, isEmpty);
    air.found(desk);
    await t.pump(soon);
    expect(core.hears.single.single['h'], 'bbbb');
    await near.stop();
  });
}
