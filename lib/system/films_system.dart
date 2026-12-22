import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pro_video_editor/pro_video_editor.dart';

import '../core/failure.dart';
import '../core/log.dart';
import 'gif.dart';
import 'video_tools.dart';

/// Android, iOS and macOS: the system's own way, through `pro_video_editor`.
class SystemFilms implements Films {
  SystemFilms({this._editor});
  final ProVideoEditor? _editor;
  ProVideoEditor get _ed => _editor ?? ProVideoEditor.instance;

  /// Gives the file to [what]. One that comes from the core's address is copied first, and the copy goes afterwards.
  Future<T> _with<T>(String from, Future<T> Function(EditorVideo v) what) async {
    final here = from.startsWith('http://127.0.0.1:');
    final v = here ? EditorVideo.network(from) : EditorVideo.file(File(from));
    try {
      if (!here && !File(from).existsSync()) throw const AppFailure('not_found');
      return await what(v);
    } on AudioNoTrackException {
      throw const AppFailure('not_supported');
    } on RenderEncoderException catch (e) {
      Log.error('video: the encoder did not take it', e);
      throw const AppFailure('not_supported');
    } on PlatformException catch (e) {
      Log.warn('video: the system said ${e.code}');
      final said = '${e.message}'.toLowerCase();
      throw AppFailure(
        said.contains('enospc') || said.contains('no space') || said.contains('disk full')
            ? 'disk_full'
            : 'unknown',
      );
    } finally {
      if (here && v.file != null) {
        try {
          await File(v.file!.path).delete();
        } on FileSystemException {
          // It is in the system's own folder for such files, which is emptied by the system.
        }
      }
    }
  }

  @override
  Future<VideoInfo> probe(String from) => _with(from, _probe);

  Future<VideoInfo> _probe(EditorVideo v) async {
    final m = await _ed.getMetadata(v);
    final sound = m.audioDuration != null || await _ed.hasAudioTrack(v);
    final picture = m.resolution.width > 0 && m.resolution.height > 0;
    if (m.duration == Duration.zero || !picture && !sound) throw const AppFailure('damaged');
    final all = m.bitrate > 0 ? m.bitrate : (m.fileSize * 8000 / m.duration.inMilliseconds).round();
    // The systems do not say how many bits the sound has.
    final soundBits = !sound
        ? 0
        : !picture
        ? all
        : min(VideoTools.soundBitsMade, all ~/ 4);
    return VideoInfo(
      length: m.duration,
      w: m.resolution.width.round(),
      h: m.resolution.height.round(),
      bytes: m.fileSize,
      fps: m.frameRate ?? 0,
      videoBits: picture ? all - soundBits : 0,
      soundBits: soundBits,
    );
  }

  @override
  Future<bool> picture(String from, Duration at, String to, {required int widest}) =>
      _with(from, (v) async {
        final m = await _ed.getMetadata(v);
        if (m.resolution.width <= 0 || at > m.duration) return false;
        final list = await _ed.getThumbnails(
          ThumbnailConfigs(
            video: v,
            outputSize: _size(m.resolution, widest),
            timestamps: [at],
            jpegQuality: 85,
          ),
        );
        if (list.isEmpty || list.first.isEmpty) return false;
        await File(to).writeAsBytes(list.first, flush: true);
        return true;
      });

  static ui.Size _size(ui.Size s, int widest) {
    final by = min(1.0, widest / s.width);
    return ui.Size(max(2, (s.width * by).roundToDouble()), max(2, (s.height * by).roundToDouble()));
  }

  @override
  Future<String?> run(FilmJob job, VideoWork work) async {
    try {
      return await _with(job.from, (v) {
        if (work.stopped) throw const RenderCanceledException();
        return switch (job.kind) {
          FilmKind.gif => _gif(job, work, v),
          FilmKind.sound => _sound(job, work, v),
          _ when !job.info.hasPicture => _sound(job, work, v),
          _ => _render(job, work, v),
        };
      });
    } on RenderCanceledException {
      if (work.stopped) return null;
      throw const AppFailure('unknown');
    }
  }

  /// Follows a task of the system by its [id], and stops it when that is wanted.
  Future<T> _watched<T>(String id, VideoWork work, Future<T> Function() what) async {
    final steps = _ed.progressStreamById(id).listen((s) => work.step(s.progress * 0.99));
    unawaited(
      work.whenStopped.then((_) async {
        try {
          await _ed.cancel(id);
        } on Object catch (e) {
          // It was over already.
          Log.error('video: nothing to stop', e);
        }
      }),
    );
    try {
      return await what();
    } finally {
      await steps.cancel();
    }
  }

  Future<String> _render(FilmJob job, VideoWork work, EditorVideo v) {
    final smaller = job.kind == FilmKind.shrink;
    final cut = job.cut;
    final scale = job.w / (cut?.$3 ?? job.info.w);
    final data = VideoRenderData(
      videoSegments: [
        VideoSegment(
          video: v,
          startTime: job.start == Duration.zero ? null : job.start,
          endTime: job.whole ? null : job.start + job.length,
        ),
      ],
      // Without a number the system copies what it can and encodes only what it has to.
      bitrate: smaller ? job.bits : null,
      transform: cut != null
          ? ExportTransform(
              x: cut.$1,
              y: cut.$2,
              width: cut.$3,
              height: cut.$4,
              scaleX: scale < 1 ? scale : null,
              scaleY: scale < 1 ? scale : null,
            )
          : smaller && scale < 1
          ? ExportTransform(scaleX: scale, scaleY: scale)
          : null,
      // Without a place it fills the picture, after that was cut.
      imageLayers: [
        if (job.over != null) ImageLayer(image: EditorLayerImage.file(File(job.over!))),
      ],
      shouldOptimizeForNetworkUse: true,
    );
    return _watched(
      data.id,
      work,
      () => _ed.renderVideoToFile(p.join(job.folder, '${job.name}.mp4'), data),
    );
  }

  Future<String> _sound(FilmJob job, VideoWork work, EditorVideo v) {
    final data = AudioExtractConfigs(
      video: v,
      format: AudioFormat.m4a,
      startTime: job.start == Duration.zero ? null : job.start,
      endTime: job.whole ? null : job.start + job.length,
    );
    return _watched(
      data.id,
      work,
      () => _ed.extractAudioToFile(p.join(job.folder, '${job.name}.m4a'), data),
    );
  }

  /// No system makes a GIF, so its pictures are taken out a few at a time and written one after the other.
  Future<String> _gif(FilmJob job, VideoWork work, EditorVideo v) async {
    final path = p.join(job.folder, '${job.name}.gif');
    final count = max(1, (job.length.inMicroseconds * job.fps / 1000000).round());
    final gif = GifWriter(await File(path).open(mode: FileMode.write), job.w, job.h, fps: job.fps);
    try {
      for (var i = 0; i < count; i += 8) {
        if (work.stopped) throw const RenderCanceledException();
        final list = await _ed.getThumbnails(
          ThumbnailConfigs(
            video: v,
            outputSize: ui.Size(job.w.toDouble(), job.h.toDouble()),
            timestamps: [
              for (var k = i; k < min(i + 8, count); k++) job.start + job.length * (k / count),
            ],
          ),
        );
        for (final (n, jpeg) in list.indexed) {
          if (work.stopped) throw const RenderCanceledException();
          if (jpeg.isEmpty) continue;
          final dots = await _dots(jpeg, job.w, job.h);
          final (w, h, wait) = (job.w, job.h, gif.wait);
          gif.add(await Isolate.run(() => gifPicture(dots, w, h, wait)));
          work.step((i + n + 1) / count * 0.99);
        }
      }
    } finally {
      gif.close();
    }
    return path;
  }

  static Future<Uint8List> _dots(Uint8List jpeg, int w, int h) async {
    final codec = await ui.instantiateImageCodec(jpeg, targetWidth: w, targetHeight: h);
    try {
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData();
      image.dispose();
      if (data == null) throw const AppFailure('unknown');
      return data.buffer.asUint8List();
    } finally {
      codec.dispose();
    }
  }

  @override
  Future<void> dispose() async {}
}
