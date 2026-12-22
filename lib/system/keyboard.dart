import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// Writes what the yfme keyboard shows under "Reels" into a small file beside the chat, which the keyboards read. The core writes the
/// copies next to it. A hidden thing is never in either, and goes from there when it is hidden.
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
  String _was = '';

  void _again() {
    _soon?.cancel();
    _soon = Timer(together, () => write().ignore());
  }

  Future<void> write() async {
    try {
      final text = jsonEncode(await reels(_core));
      if (text != _was) {
        final dir = await Directory(path.join((await _folder()).path, 'keyboard'))
            .create(recursive: true);
        // The keyboard may read at any moment, so it never sees half a file.
        final half = File(path.join(dir.path, 'reels.json.new'));
        await half.writeAsString(text, flush: true);
        await half.rename(path.join(dir.path, 'reels.json'));
        _was = text;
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

  Future<void> stop() async {
    _soon?.cancel();
    await _sub.cancel();
  }
}
