import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// Writes what the phone's own parts show into small files beside the chat: `reels.json` for "Reels" on the keyboard, and `into.json`,
/// the collections and devices that the iPhone's share sheet offers. The core writes the copies next to them. A hidden thing is never
/// in any, and goes from there when it is hidden.
class KeyboardLists {
  KeyboardLists(
    this._core, {
    Future<Directory> Function()? folder,
    this.changed,
    this.together = const Duration(seconds: 1),
  }) : _folder = folder ?? getApplicationSupportDirectory {
    _sub = _core.changed.listen((_) => _again());
    _again();
  }

  final CoreApi _core;
  final Future<Directory> Function() _folder;

  /// Called after each write, also when only the copies are new.
  final Future<void> Function()? changed;

  /// Things change in bunches.
  final Duration together;

  /// More than anybody looks through on a keyboard.
  static const most = 30;

  late final StreamSubscription<Set<String>> _sub;
  Timer? _soon;
  final _was = <String, String>{};

  void _again() {
    _soon?.cancel();
    _soon = Timer(together, () => write().ignore());
  }

  Future<void> write() async {
    try {
      for (final (name, now) in [
        ('reels.json', await reels(_core)),
        ('into.json', await into(_core)),
      ]) {
        final text = jsonEncode(now);
        if (text == _was[name]) continue;
        final dir = await Directory(path.join((await _folder()).path, 'keyboard'))
            .create(recursive: true);
        // The keyboard may read at any moment, so it never sees half a file.
        final half = File(path.join(dir.path, '$name.new'));
        await half.writeAsString(text, flush: true);
        await half.rename(path.join(dir.path, name));
        _was[name] = text;
      }
      await changed?.call();
    } on Object catch (e) {
      Log.error('keyboard: its list', e);
    }
  }

  /// The newest reels that still have their address: the keyboard pastes that.
  static Future<List<Map<String, Object?>>> reels(CoreApi core) async {
    if (!core.now.setUp) return const [];
    final got = await core.things(const Query(kinds: {'reel', 'video'}), limit: 100);
    String name(String id) => id == core.now.me.id
        ? core.now.me.name
        : core.now.devices.where((d) => d.id == id).firstOrNull?.name ?? '';
    return [
      for (final t in got.things.where(
        (t) => !yes(t.f['hidden']) && str(object(t.f['link'])['url']).isNotEmpty,
      ))
        {
          'id': t.id,
          'title': [
            t.title,
            t.note,
            str(object(t.f['link'])['url']),
          ].map((x) => x.replaceAll(RegExp(r'\s+'), ' ').trim()).firstWhere((x) => x.isNotEmpty),
          'url': str(object(t.f['link'])['url']),
          'by': name(t.by),
          'at': t.at.millisecondsSinceEpoch,
        },
    ].take(most).toList();
  }

  /// Where something can go, the collections used last first.
  static Future<Map<String, Object?>> into(CoreApi core) async {
    if (!core.now.setUp) return const {'collections': <Object?>[], 'devices': <Object?>[]};
    final all = listOf((await core.ask(const Ask('collections')))['collections'], object);
    final newest = await core.things(const Query());
    final last = newest.things.where((t) => t.collections.isNotEmpty).firstOrNull?.collections;
    bool first(Map<String, Object?> c) => last?.contains(c['id']) ?? false;
    return {
      'collections': [
        for (final c in [...all.where(first), ...all.where((c) => !first(c))])
          {'id': str(c['id']), 'name': str(c['name'])},
      ],
      'devices': [
        for (final d in core.now.devices)
          if (d.id != core.now.me.id) {'id': d.id, 'name': d.name},
      ],
    };
  }

  Future<void> stop() async {
    _soon?.cancel();
    await _sub.cancel();
  }
}
