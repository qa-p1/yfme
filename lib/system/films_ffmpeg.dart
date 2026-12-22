import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/log.dart';
import 'video_tools.dart';

/// Windows and Linux: ffmpeg as a program of its own. It gets a list of words, never a line for a shell.
class FfmpegFilms implements Films {
  FfmpegFilms(this.program);

  /// Null when there is none beside the app. Then everything says `not_supported`.
  final String? program;
  final _running = <Process>{};

  /// How far from a key picture a cut may be and still count as on it: less than one picture.
  static const _near = Duration(milliseconds: 20);

  /// Only files that hold a video or a sound themselves. A list of addresses, which ffmpeg would follow, is refused.
  static const _kinds =
      'mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,mpegts,mpeg,avi,flv,asf,ogg,mp3,wav,flac,aac,aiff,amr,caf,gif';

  List<String> _from(String from, {Duration? at}) {
    // The core's own address, for a file that is not all here yet. Nothing else on the web.
    final here = from.startsWith('http://127.0.0.1:');
    return [
      '-protocol_whitelist',
      here ? 'http,tcp' : 'file',
      '-format_whitelist',
      _kinds,
      if (at != null) ...['-ss', _time(at)],
      '-i',
      here ? from : 'file:$from',
    ];
  }

  static String _time(Duration d) => (d.inMicroseconds / 1000000).toStringAsFixed(6);

  /// Runs it to the end. [work] can stop it, and [length] of output is everything.
  Future<({int code, String said})> _go(
    List<String> words, {
    VideoWork? work,
    Duration length = Duration.zero,
    void Function(double)? step,
  }) async {
    final exe = program;
    if (exe == null) throw const AppFailure('not_supported');
    if (work?.stopped ?? false) return (code: -1, said: '');
    final Process run;
    try {
      run = await Process.start(exe, ['-hide_banner', '-nostdin', '-nostats', ...words]);
    } on ProcessException catch (e) {
      Log.error('video: ffmpeg does not start', e);
      throw const AppFailure('not_supported');
    }
    _running.add(run);
    // Killed at once, not asked: a half file is thrown away anyway.
    if (work != null) {
      unawaited(work.whenStopped.then((_) => run.kill(ProcessSignal.sigkill)));
    }
    final said = StringBuffer();
    final errors = run.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
      if (said.length < 200000) said.write(s);
    }).asFuture<void>();
    final steps = run.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) {
          final us = l.startsWith('out_time_us=') ? int.tryParse(l.substring(12)) : null;
          if (us != null && length > Duration.zero) step?.call(us / length.inMicroseconds);
        })
        .asFuture<void>();
    try {
      final code = await run.exitCode;
      await Future.wait([errors, steps]);
      return (code: code, said: said.toString());
    } finally {
      _running.remove(run);
    }
  }

  static AppFailure _why(String said) {
    if (said.contains('No space left')) return const AppFailure('disk_full');
    if (said.contains('No such file')) return const AppFailure('not_found');
    if (said.contains('Invalid data found') || said.contains('moov atom not found')) {
      return const AppFailure('damaged');
    }
    return const AppFailure('unknown');
  }

  // ---- looking ----

  @override
  Future<VideoInfo> probe(String from) async {
    final here = from.startsWith('http://');
    final bytes = here ? 0 : await File(from).length();
    // It ends with an error, because nothing is asked to be made. What it says about the file is what counts.
    final r = await _go(_from(from));
    final i = read(r.said, bytes);
    if (i == null) throw _why(r.said);
    return i;
  }

  static final _line = RegExp(r'^\s+Stream #0:\d+.*?: (Video|Audio): (\w+)(.*)$');

  /// Reads what ffmpeg says about a file. Null when there is neither picture nor sound in it.
  static VideoInfo? read(String said, int bytes) {
    Duration? length;
    var start = Duration.zero;
    var all = 0;
    var (w, h, fps, videoBits, soundBits) = (0, 0, 0.0, 0, 0);
    var (codec, sound, hdr, picture) = ('', '', false, false);
    int kbits(String s) =>
        (int.tryParse(RegExp(r'(\d+) kb/s').firstMatch(s)?[1] ?? '') ?? 0) * 1000;
    for (final l in const LineSplitter().convert(said)) {
      final d = RegExp(r'^\s+Duration: (?:(\d+):(\d+):(\d+)\.(\d+)|N/A)').firstMatch(l);
      if (d != null && length == null) {
        if (d[1] != null) {
          length = Duration(
            hours: int.parse(d[1]!),
            minutes: int.parse(d[2]!),
            seconds: int.parse(d[3]!),
            microseconds: int.parse(d[4]!.padRight(6, '0').substring(0, 6)),
          );
        }
        final s = double.tryParse(RegExp(r'start: (-?[\d.]+)').firstMatch(l)?[1] ?? '');
        if (s != null) start = Duration(microseconds: (s * 1e6).round());
        all = kbits(l);
        continue;
      }
      final m = _line.firstMatch(l);
      if (m != null) {
        final rest = m[3]!;
        picture = false;
        if (m[1] == 'Video' && codec.isEmpty && !rest.contains('(attached pic)')) {
          final size = RegExp(r', (\d{1,5})x(\d{1,5})\b').firstMatch(rest);
          if (size == null) continue;
          picture = true;
          codec = m[2]!;
          (w, h) = (int.parse(size[1]!), int.parse(size[2]!));
          videoBits = kbits(rest);
          fps = double.tryParse(RegExp(r'([\d.]+) fps').firstMatch(rest)?[1] ?? '') ?? 0;
          hdr = rest.contains('smpte2084') || rest.contains('arib-std-b67');
        } else if (m[1] == 'Audio' && sound.isEmpty) {
          sound = m[2]!;
          soundBits = kbits(rest);
        }
        continue;
      }
      final turn = RegExp(r'rotation of (-?[\d.]+) degrees').firstMatch(l);
      if (turn != null && picture) {
        if ((double.tryParse(turn[1]!) ?? 0).abs().round() % 180 == 90) (w, h) = (h, w);
        picture = false;
      }
    }
    if (codec.isEmpty && sound.isEmpty) return null;
    final ms = length?.inMilliseconds ?? 0;
    if (all == 0 && ms > 0) all = (bytes * 8000 / ms).round();
    if (soundBits == 0 && sound.isNotEmpty) {
      soundBits = codec.isEmpty ? all : (all > 256000 ? 128000 : all ~/ 4);
    }
    if (videoBits == 0 && codec.isNotEmpty && all > soundBits) videoBits = all - soundBits;
    return VideoInfo(
      length: length ?? Duration.zero,
      w: w,
      h: h,
      bytes: bytes,
      fps: fps,
      videoBits: videoBits,
      soundBits: soundBits,
      codec: codec,
      soundCodec: sound,
      start: start,
      hdr: hdr,
    );
  }

  @override
  Future<bool> picture(String from, Duration at, String to, {required int widest}) async {
    final can = await _abilities();
    final r = await _go([
      ..._from(from, at: at),
      '-map', '0:v:0', //
      '-frames:v', '1',
      '-vf',
      [if ((await _hdrOf(from)) && can.light) _light, "scale='min($widest,iw)':-2"].join(','),
      '-pix_fmt', 'yuvj420p', '-q:v', '3', '-f', 'image2', '-update', '1', '-y',
      'file:$to',
    ]);
    final f = File(to);
    if (f.existsSync() && f.lengthSync() > 0) return true;
    // After the end there is no picture. Anything else is a real reason.
    if (r.code != 0 && !r.said.contains('matches no streams')) {
      final why = _why(r.said);
      if (why.code != 'unknown') throw why;
    }
    return false;
  }

  String? _hdrFile;
  bool _hdr = false;

  /// Several pictures out of one file ask once.
  Future<bool> _hdrOf(String from) async {
    if (_hdrFile != from) {
      _hdr = (await probe(from)).hdr;
      _hdrFile = from;
    }
    return _hdr;
  }

  // ---- changing ----

  static const _light =
      'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,'
      'format=yuv420p';

  Future<({List<String> encoders, bool light})>? _can;
  Future<({List<String> encoders, bool light})> _abilities() => _can ??= () async {
    // The ones in the graphics card first. Each may be built in and still not work on this computer.
    final want = [
      if (Platform.isWindows) ...['h264_nvenc', 'h264_amf', 'h264_qsv', 'h264_mf'],
      'libopenh264',
      'libx264',
    ];
    final said = await _list('-encoders');
    final filters = await _list('-filters');
    final out = <String>[];
    for (final e in want) {
      if (!RegExp('\\s$e\\s').hasMatch(said)) continue;
      final r = await _go([
        '-v', 'error', '-f', 'lavfi', '-i', 'color=s=320x240:r=30:d=0.2', //
        '-pix_fmt', 'yuv420p', '-c:v', e, '-b:v', '500k', '-f', 'null', '-',
      ]);
      if (r.code == 0) out.add(e);
    }
    // MPEG-4 is in every build of ffmpeg, so there is always one that works.
    out.add('mpeg4');
    return (
      encoders: out,
      light: RegExp(r'\szscale\s').hasMatch(filters) && RegExp(r'\stonemap\s').hasMatch(filters),
    );
  }();

  Future<String> _list(String what) async {
    final exe = program;
    if (exe == null) throw const AppFailure('not_supported');
    try {
      final r = await Process.run(exe, ['-hide_banner', what]);
      return '${r.stdout}';
    } on ProcessException catch (e) {
      Log.error('video: ffmpeg does not start', e);
      throw const AppFailure('not_supported');
    }
  }

  @override
  Future<String?> run(FilmJob job, VideoWork work) => switch (job.kind) {
    FilmKind.trim => _trim(job, work),
    FilmKind.shrink => _encode(job, work),
    FilmKind.gif => _gif(job, work),
    FilmKind.sound => _sound(job, work),
  };

  static const _tell = ['-v', 'error', '-progress', 'pipe:1', '-y'];

  Future<String> _make(
    FilmJob job,
    VideoWork work,
    String ext,
    List<String> words, {
    List<String> also = const [],
    Duration? at,
    double from = 0,
    double to = 1,
  }) async {
    final path = p.join(job.folder, '${job.name}.$ext');
    final r = await _go(
      [
        ..._tell,
        ..._from(job.from, at: at ?? job.start),
        ...also,
        '-t', _time(job.length), //
        ...words,
        'file:$path',
      ],
      work: work,
      length: job.length,
      step: (x) => work.step(from + x.clamp(0, 1) * (to - from) * 0.99),
    );
    if (r.code != 0 && !work.stopped) throw _why(r.said);
    return path;
  }

  Future<String?> _trim(FilmJob job, VideoWork work) async {
    if (!job.info.hasPicture) return _sound(job, work);
    final web = job.from.startsWith('http://');
    final ext = p.extension(web ? Uri.parse(job.from).path : job.from).toLowerCase();
    final same = const {
      '.mp4': 'mp4',
      '.m4v': 'mp4',
      '.mov': 'mov',
      '.mkv': 'mkv',
      '.webm': 'webm',
    }[ext];
    if (same != null) {
      final at = await _key(job, work);
      if (work.stopped) return null;
      if (at != null) {
        try {
          return await _make(job, work, same, [
            '-map', '0:v:0', '-map', '0:a:0?', '-c', 'copy', '-map_chapters', '-1', //
            '-avoid_negative_ts', 'make_zero',
            if (same == 'mp4' || same == 'mov') ...['-movflags', '+faststart'],
            // A moment after it, so that rounding does not take the key picture before.
          ], at: at == Duration.zero ? at : at + const Duration(milliseconds: 1));
        } on AppFailure catch (e) {
          if (e.code == 'disk_full') rethrow;
          // Some streams do not fit into a new file as they are. Encoding them again always works.
          Log.info('video: could not be cut as it is');
        }
      }
    }
    return _encode(job, work);
  }

  /// The time of the key picture that the cut is on, or null when it is between two.
  Future<Duration?> _key(FilmJob job, VideoWork work) async {
    if (job.start == Duration.zero) return Duration.zero;
    final near = job.start - _near;
    final r = await _go([
      '-skip_frame', 'nokey', '-copyts', //
      ..._from(job.from, at: near.isNegative ? Duration.zero : near),
      '-map', '0:v:0', '-frames:v', '1', '-vf', 'showinfo', '-f', 'null', '-',
    ], work: work);
    final s = double.tryParse(RegExp(r'pts_time:\s*(-?[\d.]+)').firstMatch(r.said)?[1] ?? '');
    if (s == null) return null;
    final at = Duration(microseconds: (s * 1e6).round()) - job.info.start;
    return (at - job.start).abs() <= _near ? at : null;
  }

  Future<String?> _encode(FilmJob job, VideoWork work) async {
    final can = await _abilities();
    final list = [...can.encoders];
    for (final (n, e) in list.indexed) {
      if (work.stopped) return null;
      try {
        final small = [
          if (job.info.hdr && can.light) _light,
          if (job.cut case (final x, final y, final w, final h)) 'crop=$w:$h:$x:$y',
          'scale=${job.w}:${job.h}:flags=bicubic,setsar=1',
        ].join(',');
        final over = job.over;
        return await _make(
          job,
          work,
          'mp4',
          also: [
            if (over != null) ...[
              '-protocol_whitelist', 'file', '-f', 'png_pipe', '-i', 'file:$over', //
            ],
          ],
          [
            if (over == null) ...[
              '-map',
              '0:v:0',
              '-vf',
              small,
            ] else ...[
              '-filter_complex',
              '[0:v:0]$small[a];[1:v]scale=${job.w}:${job.h}[b];[a][b]overlay=0:0[c]',
              '-map', '[c]', //
            ],
            '-map', '0:a:0?', '-map_chapters', '-1', //
            '-c:v', e, ..._how(e, job), '-pix_fmt', 'yuv420p',
            '-c:a', 'aac', '-b:a', '${VideoTools.soundBitsMade}', '-ac', '2',
            '-movflags', '+faststart',
          ],
        );
      } on AppFailure catch (x) {
        // An encoder in the graphics card can refuse this very video. The next one may take it.
        if (n == list.length - 1 || x.code != 'unknown') rethrow;
        Log.info('video: $e did not work, trying ${list[n + 1]}');
      }
    }
    return null;
  }

  static List<String> _how(String encoder, FilmJob job) {
    final fps = job.info.fps <= 0 ? 30 : job.info.fps;
    return [
      '-b:v', '${job.bits}', //
      // A key picture every two seconds, so that the next cut can be made without encoding again.
      '-g', '${(fps * 2).round()}',
      ...switch (encoder) {
        'libopenh264' => ['-rc_mode', 'bitrate', '-allow_skip_frames', '0'],
        'h264_nvenc' => [
          '-rc',
          'vbr',
          '-maxrate',
          '${job.bits * 3 ~/ 2}',
          '-bufsize',
          '${job.bits * 2}',
        ],
        'h264_amf' => [
          '-rc',
          'vbr_peak',
          '-maxrate',
          '${job.bits * 3 ~/ 2}',
          '-bufsize',
          '${job.bits * 2}',
        ],
        'h264_mf' => ['-rate_control', 'u_vbr'],
        'mpeg4' => ['-maxrate', '${job.bits * 3 ~/ 2}', '-bufsize', '${job.bits * 2}'],
        _ => ['-maxrate', '${job.bits * 3 ~/ 2}', '-bufsize', '${job.bits * 2}'],
      },
    ];
  }

  /// First the 256 colours that fit it best, then the pictures. Two runs, so that no long video has to be in memory.
  Future<String?> _gif(FilmJob job, VideoWork work) async {
    final can = await _abilities();
    final small = [
      if (job.info.hdr && can.light) _light,
      'fps=${job.fps},scale=${job.w}:${job.h}:flags=lanczos',
    ].join(',');
    final colours = await _make(job, work, 'png', [
      '-map',
      '0:v:0',
      '-vf',
      '$small,palettegen=stats_mode=diff',
      '-frames:v',
      '1',
      '-update',
      '1',
    ], to: 0.4);
    if (work.stopped) return null;
    final gif = p.join(job.folder, '${job.name}.gif');
    final r = await _go(
      [
        ..._tell,
        ..._from(job.from, at: job.start),
        '-t', _time(job.length), //
        // Not as the first of numbered pictures: there may be a % in the folder's name.
        '-protocol_whitelist', 'file', '-f', 'png_pipe', '-i', 'file:$colours',
        '-lavfi',
        '[0:v:0]$small[a];[a][1:v]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle',
        '-t', _time(job.length), '-loop', '0',
        'file:$gif',
      ],
      work: work,
      length: job.length,
      step: (x) => work.step(0.4 + x.clamp(0, 1) * 0.59),
    );
    if (work.stopped) return null;
    if (r.code != 0) throw _why(r.said);
    await File(colours).delete();
    return gif;
  }

  Future<String?> _sound(FilmJob job, VideoWork work) async {
    final keep = VideoTools.keepsSound(job.info);
    try {
      return await _make(job, work, keep && job.info.soundCodec == 'mp3' ? 'mp3' : 'm4a', [
        '-map', '0:a:0', '-vn', '-map_chapters', '-1', //
        if (keep) ...[
          '-c:a',
          'copy',
          '-avoid_negative_ts',
          'make_zero',
        ] else ...[
          '-c:a',
          'aac',
          '-b:a',
          '${VideoTools.soundBitsMade}',
        ],
      ]);
    } on AppFailure catch (e) {
      if (!keep || e.code != 'unknown') rethrow;
      return _make(job, work, 'm4a', [
        '-map', '0:a:0', '-vn', '-c:a', 'aac', '-b:a', '${VideoTools.soundBitsMade}', //
      ]);
    }
  }

  @override
  Future<void> dispose() async {
    for (final r in _running.toList()) {
      r.kill(ProcessSignal.sigkill);
    }
  }
}
