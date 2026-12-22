import 'dart:async';
import 'dart:ui';

import 'package:yfme/system/screenshot.dart';
import 'package:yfme/system/windows.dart';

/// The windows of a computer, as a list of what was done with them.
class FakeDesk implements DeskWindows {
  final did = <String>[];
  final prepared = <Small>[];
  final close = StreamController<void>.broadcast(sync: true);
  final asks = StreamController<String>.broadcast(sync: true);
  final up = <Small>{};

  /// Whether there can be small windows.
  bool can = true;
  @override
  bool mainShown = true;

  @override
  Stream<void> get closing => close.stream;
  @override
  Stream<String> get wanted => asks.stream;
  @override
  Future<bool> prepare(Small w) async {
    prepared.add(w);
    return can;
  }

  @override
  bool isShown(Small w) => up.contains(w);
  @override
  Future<void> show(Small w, [String what = '']) async {
    up.add(w);
    did.add('show ${w.name}${what.isEmpty ? '' : ' $what'}');
  }

  @override
  Future<void> hide(Small w) async {
    up.remove(w);
    did.add('hide ${w.name}');
  }

  @override
  void showMain() {
    mainShown = true;
    did.add('main');
  }

  @override
  void hideMain() {
    mainShown = false;
    did.add('hide main');
  }

  @override
  Future<Rect> screen() async => const Rect.fromLTWH(0, 0, 800, 600);
  @override
  Future<void> end() async => did.add('end');
}

class FakeTray implements Tray {
  FakeTray({this.can = true});
  final bool can;
  List<(String, void Function())?> menu = const [];
  void Function()? tap;
  @override
  bool show(List<(String, void Function())?> menu, {required void Function() onTap}) {
    this.menu = menu;
    tap = onTap;
    return can;
  }

  void press(String label) => menu.firstWhere((m) => m?.$1 == label)!.$2();
  @override
  void remove() => menu = const [];
}

class FakeShots implements Screenshots {
  /// What taking one gives, or throws.
  Object? next = const Shot('/tmp/shot.png');
  final cuts = <Rect>[];
  @override
  Future<Shot?> take(Rect area) async => switch (next) {
    final Shot s => s,
    null => null,
    final Object e => throw e,
  };
  @override
  Future<String> cut(String picture, Rect part) async {
    cuts.add(part);
    return '$picture.part.png';
  }
}
