import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/log.dart';
import '../saver/ffmpeg.dart';
import '../saver/saver.dart' show Inside;
import 'films_ffmpeg.dart';
import 'films_system.dart';

/// What a video or a sound is.
@immutable
class VideoInfo {
  const VideoInfo({
    required this.length,
    this.w = 0,
    this.h = 0,
    this.bytes = 0,
    this.fps = 0,
    this.videoBits = 0,
    this.soundBits = 0,
    this.codec = '',
    this.soundCodec = '',
    this.start = Duration.zero,
    this.hdr = false,
  });
  final Duration length;

  /// As it is seen, so a video held upright is higher than wide. 0 for a sound.
  final int w;
  final int h;

  /// The size of the file.
  final int bytes;
  final double fps;

  /// Bits a second of the picture, and of the sound.
  final int videoBits;
  final int soundBits;
  final String codec;
  final String soundCodec;

  /// The time its first picture has inside the file.
  final Duration start;

  /// Brighter than a normal screen can show. Changed to normal light when it is made smaller.
  final bool hdr;

  bool get hasPicture => w > 0 && h > 0;
  bool get hasSound => soundCodec.isNotEmpty || soundBits > 0;

  /// The shorter side: what people call 1080p.
  int get lines => min(w, h);
}

/// One change of a video, while it goes on.
class VideoWork {
  VideoWork._();
  final _steps = StreamController<double>.broadcast();
  final _done = Completer<String?>();
  final _stop = Completer<void>();
  double _part = 0;

  /// How much is done, 0 to 1. It never goes back.
  Stream<double> get steps => _steps.stream;
  double get part => _part;

  /// The path of the new file, or null when it was stopped. Throws `AppFailure`.
  Future<String?> get done => _done.future;

  /// Stops it. When this is over, nothing of it is left.
  Future<void> stop() async {
    if (!_stop.isCompleted) _stop.complete();
    try {
      await done;
    } on AppFailure {
      // It failed before it could be stopped.
    }
  }

  bool get stopped => _stop.isCompleted;

  /// Over as soon as somebody wants it to stop.
  Future<void> get whenStopped => _stop.future;

  void step(double part) {
    final x = part.isNaN ? 0.0 : part.clamp(0.0, 1.0);
    if (x <= _part || _steps.isClosed) return;
    _part = x;
    _steps.add(x);
  }
}

enum FilmKind { trim, shrink, gif, sound }

/// What is wanted of a system that changes videos.
@immutable
class FilmJob {
  const FilmJob({
    required this.kind,
    required this.from,
    required this.info,
    required this.start,
    required this.length,
    required this.folder,
    required this.name,
    this.w = 0,
    this.h = 0,
    this.bits = 0,
    this.fps = 0,
    this.cut,
    this.over,
  });
  final FilmKind kind;
  final String from;
  final VideoInfo info;
  final Duration start;
  final Duration length;

  /// Where the new file goes, and its name without the ending.
  final String folder;
  final String name;

  /// How large it becomes, and how many bits a second its picture may have.
  final int w;
  final int h;
  final int bits;

  /// Pictures a second, for a GIF.
  final int fps;

  /// Only this part of the picture, in pixels as it is seen. For [FilmKind.shrink].
  final (int x, int y, int w, int h)? cut;

  /// The path of a see-through PNG that lies over all of the new picture. For [FilmKind.shrink].
  final String? over;

  bool get whole => start == Duration.zero && length >= info.length;
}

/// The part that is different on each system.
abstract interface class Films {
  Future<VideoInfo> probe(String from);

  /// Writes the picture at [at] as a JPEG. False when there is none at that time.
  Future<bool> picture(String from, Duration at, String to, {required int widest});

  /// Does it and gives the path of the new file. Gives null, or throws anything, when [work] was stopped.
  Future<String?> run(FilmJob job, VideoWork work);
  Future<void> dispose();
}

/// Trims, shrinks and reads videos. The original is never changed: each result is a new file, in a folder of its own
/// under [folder], for `KeepEdit`, `Attach` or `Frames` to take.
///
/// A path here is a file on this device, or the address that `CoreApi.file` gives.
class VideoTools {
  VideoTools({required this.folder, required this._films});

  /// Android, iOS and macOS change videos themselves. Windows and Linux use the ffmpeg beside the app.
  factory VideoTools.system({required String folder}) => VideoTools(
    folder: folder,
    films: Platform.isWindows || Platform.isLinux ? FfmpegFilms(findFfmpeg()) : SystemFilms(),
  );

  final String folder;
  final Films _films;
  final _going = <VideoWork>{};
  static int _count = 0;

  /// How long and how large it is. Throws `damaged` when it is no video and no sound.
  Future<VideoInfo> probe(String path) => _plain(() => _films.probe(path));

  /// The part from [from] to [to]. It is not made worse when [from] is on a key picture.
  VideoWork trim(String path, {required Duration from, required Duration to}) =>
      _start(FilmKind.trim, path, from, to);

  /// A smaller file of the same video, with at most [lines] lines: 1080, 720, 480 or 360. With [part], from 0 to 1, only
  /// that part of the picture. [over] is a see-through PNG that is laid over the result.
  VideoWork shrink(
    String path, {
    required int lines,
    Duration? from,
    Duration? to,
    Rect? part,
    String? over,
  }) => _start(FilmKind.shrink, path, from, to, lines: lines, part: part, over: over);

  /// A GIF without sound, at most [widest] wide.
  VideoWork gif(String path, {Duration? from, Duration? to, int widest = 480, int fps = 12}) =>
      _start(FilmKind.gif, path, from, to, lines: widest, fps: fps);

  /// Only the sound, as it is where that plays everywhere. Throws `not_supported` when there is none.
  VideoWork sound(String path, {Duration? from, Duration? to}) =>
      _start(FilmKind.sound, path, from, to);

  /// How large [shrink] makes it, to show before it is done. Worked out from the bits a second.
  static int shrunkSize(VideoInfo i, {required int lines, Duration? length, Rect? part}) {
    final (_, _, bits) = made(i, lines: lines, part: part);
    return _sum(bits + (i.hasSound ? soundBitsMade : 0), length ?? i.length);
  }

  /// How large a part of it is after [trim].
  static int trimmedSize(VideoInfo i, Duration length) => i.length == Duration.zero
      ? i.bytes
      : (i.bytes * min(1, length.inMicroseconds / i.length.inMicroseconds)).round();

  /// How large only the sound is.
  static int soundSize(VideoInfo i, {Duration? length}) => i.hasSound
      ? _sum(keepsSound(i) && i.soundBits > 0 ? i.soundBits : soundBitsMade, length ?? i.length)
      : 0;

  /// Sound that is encoded again gets this many bits a second.
  static const soundBitsMade = 128000;

  /// AAC and MP3 play everywhere and are taken as they are.
  static bool keepsSound(VideoInfo i) => const {'aac', 'mp3'}.contains(i.soundCodec);

  /// The new width and height: never larger than it was, and even, as encoders want it.
  static (int, int) fit(VideoInfo i, int lines) {
    final by = i.lines <= lines || i.lines == 0 ? 1.0 : lines / i.lines;
    int even(int n) => max(2, min((n * by / 2).round() * 2, n - n % 2));
    return (even(i.w), even(i.h));
  }

  /// The pixels of [part], even and inside of the picture. Null for all of it.
  static (int, int, int, int)? cutOf(VideoInfo i, Rect? part) {
    if (part == null || !i.hasPicture) return null;
    int even(double x, int most) => (x.clamp(0, 1) * most / 2).round() * 2;
    final (x, y) = (min(even(part.left, i.w), i.w - 16), min(even(part.top, i.h), i.h - 16));
    final w = max(16, min(even(part.width, i.w), (i.w - x) ~/ 2 * 2));
    final h = max(16, min(even(part.height, i.h), (i.h - y) ~/ 2 * 2));
    return w >= i.w - 1 && h >= i.h - 1 ? null : (max(0, x), max(0, y), w, h);
  }

  /// The size and the bits of a video that is cut, made smaller, or drawn on.
  static (int w, int h, int bits) made(VideoInfo i, {required int lines, Rect? part}) {
    final cut = cutOf(i, part);
    final now = VideoInfo(length: i.length, w: cut?.$3 ?? i.w, h: cut?.$4 ?? i.h);
    final (w, h) = fit(now, lines);
    if (lines < now.lines || i.videoBits <= 0) return (w, h, bitsFor(i, w, h));
    // Not made smaller, so it is to look as good as before.
    final share = i.w * i.h == 0 ? 1 : w * h / (i.w * i.h);
    return (w, h, (i.videoBits * share).round().clamp(150000, 50000000));
  }

  /// Bits a second for a picture of this size: enough to look good, and always less than it had.
  static int bitsFor(VideoInfo i, int w, int h) {
    final lines = min(w, h);
    var good = lines >= 1000
        ? 5000000
        : lines >= 700
        ? 2500000
        : lines >= 460
        ? 1200000
        : 700000;
    if (i.fps > 40) good = good * 14 ~/ 10;
    if (i.videoBits <= 0 || !i.hasPicture) return good;
    final part = pow(w * h / (i.w * i.h), 0.75).toDouble();
    return max(150000, min(good, (i.videoBits * min(part, 0.7)).round()));
  }

  static int _sum(int bits, Duration length) =>
      (bits / 8 * length.inMilliseconds / 1000 * 1.01).round();

  /// One picture out of it, as a JPEG. Throws `not_supported` for a sound.
  Future<String> frame(String path, Duration at, {int widest = 640}) => _plain(() async {
    final to = await _new();
    try {
      final file = p.join(to, 'frame.jpg');
      for (final t in {at.isNegative ? Duration.zero : at, Duration.zero}) {
        if (await _films.picture(path, t, file, widest: widest)) return file;
      }
      throw const AppFailure('not_supported');
    } on Object {
      await _delete(to);
      rethrow;
    }
  });

  /// Pictures spread over it: one for [every] so long, but never more than [most].
  Future<List<String>> frames(String path, Duration every, int most, {int widest = 512}) =>
      _plain(() async {
        final length = (await _films.probe(path)).length;
        final to = await _new();
        final out = <String>[];
        try {
          for (final at in moments(length, every, most)) {
            final file = p.join(to, 'frame${out.length}.jpg');
            if (await _films.picture(path, at, file, widest: widest)) out.add(file);
          }
          if (out.isEmpty) throw const AppFailure('not_supported');
          return out;
        } on Object {
          await _delete(to);
          rethrow;
        }
      });

  /// The middles of equal parts: the very first and last picture are often black.
  static List<Duration> moments(Duration length, Duration every, int most) {
    final n = every <= Duration.zero
        ? most
        : (length.inMicroseconds / every.inMicroseconds).ceil().clamp(1, max(1, most));
    return [for (var i = 0; i < n; i++) length * ((i + 0.5) / n)];
  }

  /// Size, length and a picture of a file, for what the saver could not learn from the site. Give it to `Saver.app`.
  Future<Inside> inside(String path) async {
    final i = await probe(path);
    return (
      w: i.hasPicture ? i.w : null,
      h: i.hasPicture ? i.h : null,
      ms: i.length.inMilliseconds,
      picture: i.hasPicture ? await frame(path, lead(i.length)) : null,
    );
  }

  /// A good moment for the small picture: a little after the start.
  static Duration lead(Duration length) =>
      length < const Duration(seconds: 10) ? length * 0.1 : const Duration(seconds: 1);

  VideoWork _start(
    FilmKind kind,
    String path,
    Duration? from,
    Duration? to, {
    int lines = 0,
    int fps = 0,
    Rect? part,
    String? over,
  }) {
    final work = VideoWork._();
    _going.add(work);
    unawaited(_run(work, kind, path, from ?? Duration.zero, to, lines, fps, part, over));
    // Whoever only watches the steps does not have to catch it.
    work.done.ignore();
    return work;
  }

  Future<void> _run(
    VideoWork work,
    FilmKind kind,
    String path,
    Duration from,
    Duration? to,
    int lines,
    int fps,
    Rect? part,
    String? over,
  ) async {
    String? at;
    String? made;
    AppFailure? failure;
    try {
      final info = await _plain(() => _films.probe(path));
      final start = from.isNegative ? Duration.zero : from;
      final end = to == null || to > info.length ? info.length : to;
      if (end <= start) throw const AppFailure('refused');
      final fits = switch (kind) {
        FilmKind.sound => info.hasSound,
        FilmKind.trim => info.hasPicture || info.hasSound,
        _ => info.hasPicture,
      };
      if (!fits) throw const AppFailure('not_supported');
      final (w, h) = switch (kind) {
        // Not wider than that: a GIF that stands upright gets small enough by itself.
        FilmKind.gif => fit(info, info.w <= info.h ? lines : lines * info.h ~/ info.w),
        FilmKind.shrink => _sizeOf(info, lines, part),
        _ => fit(info, info.lines),
      };
      at = await _new();
      if (!work.stopped) {
        made = await _plain(
          () => _films.run(
            FilmJob(
              kind: kind,
              from: path,
              info: info,
              start: start,
              length: end - start,
              folder: at!,
              name: nameOf(path),
              w: w,
              h: h,
              bits: kind == FilmKind.trim
                  ? (info.videoBits <= 0 ? 8000000 : info.videoBits.clamp(500000, 50000000))
                  : kind == FilmKind.shrink
                  ? VideoTools.made(info, lines: lines, part: part).$3
                  : bitsFor(info, w, h),
              fps: fps,
              cut: kind == FilmKind.shrink ? cutOf(info, part) : null,
              over: kind == FilmKind.shrink ? over : null,
            ),
            work,
          ),
        );
        if (!work.stopped && (made == null || File(made).lengthSync() == 0)) {
          throw const AppFailure('unknown');
        }
      }
    } on AppFailure catch (e) {
      failure = e;
    } on FileSystemException catch (e) {
      failure = AppFailure(_full(e) ? 'disk_full' : 'unknown');
    }
    _going.remove(work);
    final good = made != null && failure == null && !work.stopped;
    if (!good && at != null) await _delete(at);
    if (good) work.step(1);
    unawaited(work._steps.close());
    if (good || work.stopped) {
      work._done.complete(good ? made : null);
    } else {
      Log.info('video: ${kind.name} did not work: ${failure!.code}');
      work._done.completeError(failure);
    }
  }

  static (int, int) _sizeOf(VideoInfo i, int lines, Rect? part) {
    final (w, h, _) = VideoTools.made(i, lines: lines, part: part);
    return (w, h);
  }

  /// Turns everything that is thrown into an [AppFailure].
  static Future<T> _plain<T>(Future<T> Function() what) async {
    try {
      return await what();
    } on AppFailure {
      rethrow;
    } on FileSystemException catch (e) {
      throw AppFailure(_full(e) ? 'disk_full' : 'not_found');
    } on Object catch (e) {
      Log.error('video: it did not work', e);
      throw const AppFailure('unknown');
    }
  }

  static bool _full(FileSystemException e) =>
      const {28, 122, 112, 39}.contains(e.osError?.errorCode ?? 0);

  /// The name of the original without its ending, as every system takes it.
  static String nameOf(String path) {
    final web = path.startsWith('http://');
    final last = web ? Uri.parse(path).pathSegments.last : p.basename(path);
    var s = p
        .basenameWithoutExtension(last)
        .replaceAll(RegExp(r'[/\\:*?"<>|%\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.runes.length > 60) s = String.fromCharCodes(s.runes.take(60)).trimRight();
    s = s.replaceAll(RegExp(r'^[.\-]+|[. ]+$'), '');
    return s.isEmpty ? 'video' : s;
  }

  Future<String> _new() async {
    final d = Directory(p.join(folder, '${DateTime.now().microsecondsSinceEpoch}-${_count++}'));
    await d.create(recursive: true);
    return d.path;
  }

  static Future<void> _delete(String folder) async {
    try {
      await Directory(folder).delete(recursive: true);
    } on FileSystemException catch (e) {
      Log.error('video: could not tidy up', e);
    }
  }

  /// Takes away what nobody took over, as after a crash. For the start of yfme, before anything else is done here.
  Future<void> clear() async {
    if (_going.isEmpty && Directory(folder).existsSync()) await _delete(folder);
  }

  /// Stops everything that goes on.
  Future<void> dispose() async {
    await Future.wait([for (final w in _going.toList()) w.stop()]);
    await _films.dispose();
  }
}
