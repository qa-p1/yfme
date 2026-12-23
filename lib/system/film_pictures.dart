import 'dart:async';

import '../core/core_api.dart';
import '../core/log.dart';
import 'video_tools.dart';

/// Makes the pictures that the core asks for and cannot make itself: a small one of each video (`ThumbWanted`), and
/// several to find a video by what it shows (`FramesWanted`). One after the other, so that the device stays quick.
class FilmPictures {
  FilmPictures(this.core, this.tools, {this.others});
  final CoreApi core;
  final VideoTools tools;

  /// Makes a JPEG of a file that is no video, like a PDF, and gives its path, or null.
  final Future<String?> Function(Uri from, FileRef file)? others;

  StreamSubscription<CoreEvent>? _sub;
  Future<void> _last = Future.value();

  void start() {
    if (_sub != null) return;
    _sub = core.events.listen((e) {
      if (e is ThumbWanted) _next(() => _small(e.thing));
      if (e is FramesWanted) _next(() => _several(e.thing));
    });
    _next(_missed);
  }

  /// The core asks once. What it asked for while nobody listened, or while yfme was stopped, is made at the next start.
  Future<void> _missed() async {
    final page = await core.things(const Query(kinds: {'video', 'reel', 'file'}), limit: 200);
    for (final t in page.things) {
      if (_sub == null) return;
      final without = t.mains.any(
        (f) => !t.files.any((x) => x.role == 'thumb' && x.name == f.name),
      );
      if (without && t.isHere) await _small(t.id);
    }
  }

  void _next(Future<void> Function() what) => _last = _last.then((_) async {
    if (_sub == null) return;
    try {
      await what();
    } on Object catch (e) {
      // The thing stays as it is, with the picture of its kind.
      Log.error('video: no pictures', e);
    }
  });

  static bool _film(FileRef f) => f.mime.startsWith('video/');

  Future<void> _small(String id) async {
    final t = await core.thing(id);
    if (t == null) return;
    for (final f in t.mains) {
      if (t.files.any((x) => x.role == 'thumb' && x.name == f.name)) continue;
      final from = core.file(f.root, f.name);
      String? path;
      try {
        path = _film(f)
            ? await tools.frame('$from', VideoTools.lead(Duration(milliseconds: f.ms ?? 10000)))
            : await others?.call(from, f);
      } on AppFailure catch (e) {
        Log.info('video: no small picture: ${e.code}');
      }
      if (path == null) continue;
      await core.run(Attach(id, [DropFile(path: path, name: f.name, role: 'thumb')]));
    }
  }

  Future<void> _several(String id) async {
    final f = (await core.thing(id))?.mains.where(_film).firstOrNull;
    if (f == null) return;
    final paths = await tools.frames(
      '${core.file(f.root, f.name)}',
      const Duration(seconds: 5),
      12,
    );
    await core.run(Frames(id, paths));
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _last;
  }
}
