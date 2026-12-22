import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import '../saver/ffmpeg.dart';
import 'pick.dart';

/// A picture of the screen.
@immutable
class Shot {
  const Shot(this.path, {this.cut = false});
  final String path;

  /// The system let the person choose the area already.
  final bool cut;
}

abstract interface class Screenshots {
  /// Takes [area] of the screen, in its real pixels, or lets the system ask for one. Null when the person let it be.
  Future<Shot?> take(ui.Rect area);

  /// Only [part] of a picture, in its pixels, as a file of its own.
  Future<String> cut(String picture, ui.Rect part);
}

final screenshotsProvider = Provider<Screenshots>((ref) => SystemScreenshots());

/// How the chat calls it: `Screenshot 2026-12-22 14.05.09`.
String shotName(DateTime t) {
  String two(int n) => '$n'.padLeft(2, '0');
  return 'Screenshot ${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
}

typedef RunProgram = Future<ProcessResult> Function(String program, List<String> args);

/// Windows and X11 with the ffmpeg beside the app. macOS and the desktops with Wayland let only their own programs look,
/// and those let the person choose the area themselves.
class SystemScreenshots implements Screenshots {
  SystemScreenshots({
    String? system,
    Map<String, String>? env,
    this.run = Process.run,
    String? Function()? ffmpeg,
    this._folder = passing,
  }) : _system = system ?? Platform.operatingSystem,
       _env = env ?? Platform.environment,
       _ffmpeg = ffmpeg ?? findFfmpeg;

  final String _system;
  final Map<String, String> _env;
  final RunProgram run;
  final String? Function() _ffmpeg;
  final Future<Directory> Function() _folder;

  bool get _wayland => _system == 'linux' && (_env['WAYLAND_DISPLAY'] ?? '').isNotEmpty;

  @override
  Future<Shot?> take(ui.Rect area) async {
    final to = path.join((await _folder()).path, '${shotName(Clock.now())}.png');
    if (_wayland) return _onWayland(to);
    if (_system == 'macos') {
      // -i lets choose an area or a window, -x makes no sound. Esc leaves no file.
      await _try('screencapture', ['-i', '-x', to]);
      return _made(to) ? Shot(to, cut: true) : null;
    }
    final program = _ffmpeg();
    if (program == null) throw const AppFailure('not_supported', why: 'ffmpeg');
    final args = grabArguments(
      to,
      area,
      windows: _system == 'windows',
      display: _env['DISPLAY'] ?? ':0',
    );
    if (await _try(program, args) != 0 || !_made(to)) {
      throw const AppFailure('not_supported', why: 'screen');
    }
    return Shot(to);
  }

  static bool _made(String file) {
    final f = File(file);
    return f.existsSync() && f.lengthSync() > 0;
  }

  /// The exit code, or null when there is no such program.
  Future<int?> _try(String program, List<String> args) async {
    try {
      final r = await run(program, args);
      if (r.exitCode != 0) {
        Log.warn('screenshot: ${path.basename(program)} ended with ${r.exitCode}');
      }
      return r.exitCode;
    } on ProcessException {
      return null;
    }
  }

  /// Each desktop has its own program. Esc in it ends without a file.
  Future<Shot?> _onWayland(String to) async {
    final ProcessResult chosen;
    try {
      chosen = await run('slurp', const []);
      if (chosen.exitCode != 0) return null;
      if (await _try('grim', ['-g', '${chosen.stdout}'.trim(), to]) != null && _made(to)) {
        return Shot(to, cut: true);
      }
    } on ProcessException {
      // Not one of the small desktops. GNOME and KDE follow.
    }
    for (final (program, args) in [
      ('spectacle', ['-b', '-n', '-r', '-o', to]),
      ('gnome-screenshot', ['-a', '-f', to]),
    ]) {
      if (await _try(program, args) != null) return _made(to) ? Shot(to, cut: true) : null;
    }
    throw const AppFailure('not_supported', why: 'screen');
  }

  @override
  Future<String> cut(String picture, ui.Rect part) async {
    final codec = await ui.instantiateImageCodec(await File(picture).readAsBytes());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final all = ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final from = ui.Rect.fromLTRB(
      part.left.floorToDouble(),
      part.top.floorToDouble(),
      part.right.ceilToDouble(),
      part.bottom.ceilToDouble(),
    ).intersect(all);
    if (from.width < 1 || from.height < 1) throw const AppFailure('unknown', why: 'area');
    final drawn = ui.PictureRecorder();
    ui.Canvas(drawn).drawImageRect(image, from, ui.Offset.zero & from.size, ui.Paint());
    final done = drawn.endRecording();
    final small = await done.toImage(from.width.toInt(), from.height.toInt());
    done.dispose();
    image.dispose();
    final data = await small.toByteData(format: ui.ImageByteFormat.png);
    small.dispose();
    final to = path.join((await _folder()).path, '${shotName(Clock.now())} part.png');
    await File(to).writeAsBytes(data!.buffer.asUint8List(), flush: true);
    return to;
  }
}

/// What ffmpeg is told to take one picture of a part of the screen.
@visibleForTesting
List<String> grabArguments(
  String to,
  ui.Rect area, {
  required bool windows,
  String display = ':0',
}) {
  final (x, y) = (area.left.round(), area.top.round());
  final size = '${area.width.round()}x${area.height.round()}';
  return [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', windows ? 'gdigrab' : 'x11grab',
    '-draw_mouse', '0',
    if (windows) ...['-offset_x', '$x', '-offset_y', '$y'],
    '-video_size', size,
    '-i', windows ? 'desktop' : '$display+$x,$y',
    '-frames:v', '1',
    to,
  ];
}
