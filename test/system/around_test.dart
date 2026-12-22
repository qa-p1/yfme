import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/around.dart';

import '../support/told.dart';

class FakeSenses implements Senses {
  Surroundings now = const Surroundings();
  final change = StreamController<void>.broadcast(sync: true);
  int looks = 0;
  @override
  Future<Surroundings> look() async {
    looks++;
    return now;
  }

  @override
  Stream<void> get changes => change.stream;
}

void main() {
  test('what costs and what does not', () {
    expect(isFree([ConnectivityResult.wifi]), isTrue);
    expect(isFree([ConnectivityResult.ethernet, ConnectivityResult.vpn]), isTrue);
    expect(isFree([ConnectivityResult.mobile, ConnectivityResult.vpn]), isFalse);
    expect(isFree([ConnectivityResult.mobile]), isFalse);
    expect(isFree([ConnectivityResult.none]), isFalse);
    expect(isFree([ConnectivityResult.other]), isTrue);
    expect(isConnected([ConnectivityResult.none]), isFalse);
  });

  testWidgets('tells the core only what changed, and says when the network is back', (t) async {
    final core = ToldCore()..still();
    final senses = FakeSenses();
    var back = 0;
    final w = Watching(core, senses, onBack: () => back++);
    await w.start();
    await t.pump();
    expect(core.told.whereType<Around>(), hasLength(1));
    Future<void> to(Surroundings s) async {
      senses
        ..now = s
        ..change.add(null)
        ..change.add(null);
      await t.pump(const Duration(seconds: 1));
    }

    await to(const Surroundings());
    expect(core.told.whereType<Around>(), hasLength(1));
    await to(const Surroundings(network: false, wifi: false, battery: 41, charging: false));
    expect(core.last<Around>().toJson(), const Around(false, 41, false).toJson());
    expect(back, 0);
    await to(const Surroundings(wifi: false, battery: 41, charging: false));
    expect(back, 1);
    await to(const Surroundings(battery: 41, charging: false));
    expect(back, 1);
    // The battery falls without a word from the system.
    senses.now = const Surroundings(battery: 12, charging: false);
    await t.pump(const Duration(minutes: 6));
    expect(core.last<Around>().battery, 12);
    final n = senses.looks;
    w.dispose().ignore();
    await t.pump(const Duration(hours: 1));
    expect(senses.looks, n);
  });
}
