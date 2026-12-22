import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/failure.dart';
import 'pick.dart' show passing;
import 'video_tools.dart';

export 'video_tools.dart' show VideoInfo, VideoTools;

/// What is wanted of a video or a sound.
@immutable
class FilmWish {
  const FilmWish({
    required this.from,
    required this.to,
    required this.lines,
    this.part,
    this.over,
    this.as = FilmAs.video,
  });
  final Duration from;
  final Duration to;

  /// Lines of the new picture. The video's own ones for no change.
  final int lines;

  /// Only this part of the picture, from 0 to 1.
  final Rect? part;

  /// A see-through PNG over the result, as [VideoTools.shrink] wants it.
  final String? over;
  final FilmAs as;
}

enum FilmAs { video, gif, sound }

/// Something that is being made.
class EditWork {
  const EditWork({required this.steps, required this.done, required this.stop});

  /// How much is done, 0 to 1.
  final Stream<double> steps;

  /// The new file and its size, or null when it was stopped. Throws `AppFailure`.
  final Future<(String path, int size)?> done;
  final Future<void> Function() stop;
}

/// Changes videos for the page Edit.
abstract interface class FilmEdits {
  Future<VideoInfo> probe(String file);

  /// Small pictures from beginning to end.
  Future<List<String>> strip(String file, Duration length, int count);
  EditWork make(String file, VideoInfo info, FilmWish wish);
}

final filmEditsProvider = Provider<FilmEdits>((ref) {
  final edits = SystemFilmEdits();
  ref.onDispose(() => edits.dispose().ignore());
  return edits;
});

class SystemFilmEdits implements FilmEdits {
  Future<VideoTools>? _made;
  Future<VideoTools> get _tools => _made ??= () async {
    final tools = VideoTools.system(folder: path.join((await passing()).path, 'edits'));
    await tools.clear();
    return tools;
  }();

  @override
  Future<VideoInfo> probe(String file) async => (await _tools).probe(file);

  @override
  Future<List<String>> strip(String file, Duration length, int count) async {
    final tools = await _tools;
    final out = <String>[];
    for (var i = 0; i < count; i++) {
      out.add(await tools.frame(file, length * ((i + .5) / count), widest: 160));
    }
    return out;
  }

  @override
  EditWork make(String file, VideoInfo info, FilmWish wish) {
    final steps = StreamController<double>.broadcast();
    VideoWork? now;
    var stopped = false;
    Future<String?> run(VideoWork w, double from, double to) async {
      now = w;
      final sub = w.steps.listen((x) => steps.isClosed ? null : steps.add(from + x * (to - from)));
      try {
        return await w.done;
      } finally {
        sub.cancel().ignore();
      }
    }

    Future<(String, int)?> all() async {
      try {
        final tools = await _tools;
        if (stopped) return null;
        final drawn = wish.part != null || wish.over != null;
        final small = wish.lines < info.lines;
        String? out;
        if (wish.as == FilmAs.sound) {
          out = await run(tools.sound(file, from: wish.from, to: wish.to), 0, 1);
        } else if (wish.as == FilmAs.gif) {
          var (at, from, to) = (file, wish.from, wish.to);
          String? cut;
          if (drawn) {
            // Cut and drawn on first, and then made a GIF.
            cut = await run(
              tools.shrink(
                file,
                lines: wish.lines.clamp(0, 720),
                from: from,
                to: to,
                part: wish.part,
                over: wish.over,
              ),
              0,
              .5,
            );
            if (cut == null || stopped) return null;
            (at, from, to) = (cut, Duration.zero, to - from);
          }
          out = await run(tools.gif(at, from: from, to: to), drawn ? .5 : 0, 1);
          if (cut != null) await File(cut).delete().catchError((Object _) => File(cut!));
        } else if (drawn || small) {
          out = await run(
            tools.shrink(
              file,
              lines: wish.lines,
              from: wish.from,
              to: wish.to,
              part: wish.part,
              over: wish.over,
            ),
            0,
            1,
          );
        } else {
          out = await run(tools.trim(file, from: wish.from, to: wish.to), 0, 1);
        }
        return out == null || stopped ? null : (out, await File(out).length());
      } on FileSystemException {
        throw const AppFailure('unknown', why: 'edit');
      } finally {
        unawaited(steps.close());
      }
    }

    final done = all()..ignore();
    return EditWork(
      steps: steps.stream,
      done: done,
      stop: () async {
        stopped = true;
        await now?.stop();
      },
    );
  }

  Future<void> dispose() async => (await _made)?.dispose();
}
