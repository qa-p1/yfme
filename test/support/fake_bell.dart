import 'dart:async';

import 'package:yfme/system/notify.dart';
import 'package:yfme/system/places.dart' show Spot;

/// The notifications of a system, as lists.
class FakeBell implements Bell {
  FakeBell({this.plans = true, this.may = BellRight.exact, this.afterAsking = BellRight.exact});
  @override
  final bool plans;
  BellRight may;

  /// What the person answers when they are asked.
  BellRight afterAsking;
  int asked = 0;
  int opened = 0;
  final waiting = <int, Ring>{};
  final seen = <int, Ring>{};
  final exact = <bool>[];

  /// How often something was handed over, so that nothing is done for nothing.
  int handed = 0;
  final says = StreamController<Answered>.broadcast(sync: true);

  @override
  Future<BellRight> right({bool ask = false}) async {
    if (ask) {
      asked++;
      may = afterAsking;
    }
    return may;
  }

  @override
  Future<void> openSettings() async => opened++;
  @override
  Future<void> plan(Ring r, {required bool exact}) async {
    handed++;
    this.exact.add(exact);
    waiting[r.id] = r;
  }

  @override
  Future<void> show(Ring r) async => seen[r.id] = r;
  @override
  Future<void> cancel(int id) async {
    waiting.remove(id);
    seen.remove(id);
  }

  /// The system rings by itself.
  void ring(String thing) {
    final r = waiting.values
        .where((r) => r.thing == thing)
        .reduce((a, b) => a.at.isBefore(b.at) ? a : b);
    seen[r.id] = waiting.remove(r.id)!;
  }

  @override
  Future<List<Ring>> planned() async => plans ? [...waiting.values] : const [];
  @override
  Future<List<(int, String)>> showing() async =>
      plans ? [for (final r in seen.values) (r.id, r.thing)] : const [];
  @override
  Stream<Answered> get answers => says.stream;
}

class FakeMemory implements NotifyMemory {
  Map<String, Object?> all = {};
  @override
  Future<Map<String, Object?>> read() async => all;
  @override
  Future<void> write(Map<String, Object?> all) async => this.all = {
    for (final e in all.entries) e.key: {...e.value! as Map<String, Object?>},
  };
}

class FakeWhere implements Whereabouts {
  Spot? here;
  int followed = 0;
  final walk = StreamController<Spot>.broadcast(sync: true);
  @override
  Future<Spot?> now() async => here;
  @override
  Stream<Spot> moves() {
    followed++;
    return walk.stream;
  }
}

/// A phone that watches places by itself, or one that does not.
class FakeFences implements Fences {
  FakeFences({this.does = true});
  bool does;
  final given = <List<Map<String, Object?>>>[];
  final talk = StreamController<({String thing, bool inside})>.broadcast(sync: true);
  @override
  Future<bool> watch(List<Map<String, Object?>> places) async {
    given.add(places);
    return does;
  }

  @override
  Stream<({String thing, bool inside})> get crossed => talk.stream;
}
