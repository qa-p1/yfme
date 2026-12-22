import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/camera_roll.dart';

import '../support/told.dart' show ToldCore;

class _Core extends ToldCore {
  final dropped = <Drop>[];
  AppFailure? full;
  @override
  Future<String> drop(Drop d) async {
    if (full != null) throw full!;
    dropped.add(d);
    return super.drop(d);
  }

  List<String> get names => [for (final d in dropped) d.files.single.name!];
}

class _Photos implements PhotoRoll {
  bool may = true;
  final albums = <String, List<RollItem>>{};
  VoidCallback? changed;

  RollItem add(String album, String id, DateTime at, {bool there = true}) {
    final i = RollItem(
      id: id,
      at: at,
      file: () async => there ? DropFile(path: '/dcim/$id.jpg', name: '$id.jpg') : null,
    );
    (albums[album] ??= []).add(i);
    return i;
  }

  @override
  Future<bool> get allowed async => may;
  @override
  Future<List<RollItem>> since(String album, DateTime since) async => albums[album] ?? const [];
  @override
  void watch(VoidCallback changed) => this.changed = changed;
  @override
  void unwatch() => changed = null;
}

class _Memory implements RollMemory {
  String kept = '{}';
  @override
  Future<Map<String, Object?>> read() async => object(jsonDecode(kept));
  @override
  Future<void> write(Map<String, Object?> now) async => kept = jsonEncode(now);
}

void main() {
  late _Core core;
  late _Photos photos;
  late _Memory memory;
  setUp(() {
    core = _Core()..still();
    photos = _Photos();
    memory = _Memory();
  });
  DateTime at(int minutes) => Clock.now().add(Duration(minutes: minutes));
  Future<void> choose(List<String> ids) => core.run(
    Setting('albums', [
      for (final id in ids) {'id': id, 'name': id},
    ]),
  );
  CameraRoll roll() => CameraRoll(core, photos, memory);

  testWidgets('each new one comes once, also when it lies in two albums', (t) async {
    await choose(['camera', 'cat']);
    photos.add('camera', 'old', at(-60));
    final r = roll()..start();
    await t.pump();
    expect(core.dropped, isEmpty, reason: 'what was there before stays where it is');
    photos
      ..add('camera', 'b', at(2))
      ..add('camera', 'a', at(1))
      ..add('cat', 'b', at(2));
    photos.changed!();
    await t.pump(const Duration(seconds: 1));
    expect(core.dropped, isEmpty, reason: 'a film may still be written');
    await t.pump(const Duration(seconds: 2));
    expect(core.names, ['a.jpg', 'b.jpg']);
    expect(core.dropped.first.at, photos.albums['camera']![2].at);
    photos.changed!();
    await t.pump(const Duration(seconds: 3));
    expect(core.dropped.length, 2);
    r.stop();
    expect(photos.changed, isNull);
  });

  testWidgets('a late start brings what came in the meantime, and nothing twice', (t) async {
    await choose(['camera']);
    final first = roll()..start();
    await t.pump();
    photos.add('camera', 'a', at(1));
    await first.look();
    first.stop();
    photos.add('camera', 'b', at(200));
    final r = roll()..start();
    await t.pump();
    expect(core.names, ['a.jpg', 'b.jpg']);
    // Deleted on the phone, it stays in the chat.
    final before = core.now.counts.things;
    photos.albums.clear();
    await r.look();
    expect(core.now.counts.things, before);
    expect(core.told.whereType<Remove>(), isEmpty);
    r.stop();
  });

  testWidgets('stops when no album is chosen, and counts anew when one is again', (t) async {
    await choose(['camera']);
    final r = roll()..start();
    await t.pump();
    await choose([]);
    await t.pump();
    photos.add('camera', 'between', at(1));
    await r.look();
    expect(core.dropped, isEmpty);
    expect(jsonDecode(memory.kept), {'albums': <String, Object?>{}, 'seen': <Object?>[]});
    r.stop();
  });

  testWidgets('waits for the permission, for a file, and for room', (t) async {
    await choose(['camera']);
    photos.may = false;
    final r = roll()..start();
    await t.pump();
    photos.add('camera', 'a', at(1));
    await r.look();
    expect(core.dropped, isEmpty);
    photos
      ..may = true
      ..albums.clear()
      ..add('camera', 'cloud', at(1), there: false)
      ..add('camera', 'c', at(2));
    core.full = const AppFailure('disk_full');
    await r.look();
    expect(core.dropped, isEmpty);
    core.full = null;
    await r.look();
    expect(core.names, ['c.jpg']);
    photos
      ..albums.clear()
      ..add('camera', 'cloud', at(1));
    await r.look();
    expect(core.names, ['c.jpg', 'cloud.jpg']);
    r.stop();
  });
}
