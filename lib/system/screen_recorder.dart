import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import '../saver/ffmpeg.dart';
import 'pick.dart';

/// How this device records its screen.
enum ScreenWay {
  /// yfme does it, with Stop.
  itself,

  /// Only the system's own recorder may: iPhones, and GNOME and KDE with Wayland.
  system,

  /// Not at all.
  none,
}

abstract interface class ScreenRecorder {
  Future<ScreenWay> way();

  /// Begins. With [ScreenWay.system] it opens the system's recorder where that is possible.
  Future<void> start();

  /// Ends it and gives the film.
  Future<String?> stop();

  /// The system ended it: the notification, the button in Android's status bar, a full disk.
  set onEnded(void Function()? ended);
}

final screenRecorderProvider = Provider<ScreenRecorder>((ref) => SystemScreenRecorder());

/// Since when the screen is recorded, or null. It outlives the page that began it.
final screenRecordingProvider = NotifierProvider<ScreenRecording, DateTime?>(ScreenRecording.new);

class ScreenRecording extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// How the recording goes into the chat: where to, hidden, for how long.
  Drop _into = const Drop();

  Future<void> start([Drop into = const Drop()]) async {
    if (state != null) return;
    _into = into;
    final recorder = ref.read(screenRecorderProvider)..onEnded = () => stop().ignore();
    await recorder.start();
    state = Clock.now();
  }

  /// Ends it and drops the film.
  Future<void> stop() async {
    final at = state;
    if (at == null) return;
    state = null;
    final film = await ref.read(screenRecorderProvider).stop();
    if (film == null) throw const AppFailure('unknown', why: 'no film');
    await ref
        .read(coreProvider)
        .drop(
          _into.copyWith(
            kind: 'video',
            title: 'Screen recording',
            files: [DropFile(path: film, take: true)],
          ),
        );
  }
}

/// Windows and X11 with the ffmpeg beside the app, Hyprland and Sway with the recorder that is installed there, macOS with its own `screencapture`, Android with the part in Kotlin.
class SystemScreenRecorder implements ScreenRecorder {
  static const _android = MethodChannel('io.github.qap1.yfme/screen');

  Process? _run;
  String? _film;

  @override
  set onEnded(void Function()? ended) {
    if (!Platform.isAndroid) return;
    _android.setMethodCallHandler((c) async {
      if (c.method == 'ended') ended?.call();
    });
  }

  static bool get _wayland =>
      Platform.isLinux && (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty;

  @override
  Future<ScreenWay> way() async {
    if (Platform.isIOS) return ScreenWay.system;
    if (_wayland) {
      return waylandRecorder(Platform.environment) == null ? ScreenWay.system : ScreenWay.itself;
    }
    if (Platform.isMacOS) return ScreenWay.itself;
    if (Platform.isAndroid) {
      try {
        return await _android.invokeMethod<bool>('can') ?? false
            ? ScreenWay.itself
            : ScreenWay.none;
      } on MissingPluginException {
        return ScreenWay.none;
      }
    }
    return findFfmpeg() == null ? ScreenWay.none : ScreenWay.itself;
  }

  @override
  Future<void> start() async {
    final t = Clock.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final name =
        'Screen ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
    final own = _wayland ? waylandRecorder(Platform.environment) : null;
    if (_wayland && own == null) return _openRecorder();
    if (Platform.isIOS) throw const AppFailure('not_supported', why: 'screen');
    final ext = Platform.isMacOS ? 'mov' : 'mp4';
    final film = path.join((await passing()).path, '$name.$ext');
    if (Platform.isAndroid) {
      final ok = await _android.invokeMethod<bool>('start', {'path': film}) ?? false;
      if (!ok) throw const AppFailure('no_permission', why: 'screen');
      _film = film;
      return;
    }
    final (program, args) = Platform.isMacOS
        // -v a film, -k shows clicks.
        ? ('screencapture', ['-v', '-k', film])
        : own != null
        ? (own, [...waylandArguments(own), '-f', film])
        : (findFfmpeg() ?? '', filmArguments(film));
    if (program.isEmpty) throw const AppFailure('not_supported', why: 'ffmpeg');
    try {
      final run = _run = await Process.start(program, args);
      // With several screens it asks which one. The first is the one people mean mostly, and it says nothing with one.
      if (own != null) run.stdin.writeln('1');
      unawaited(run.stdout.drain<void>());
      unawaited(run.stderr.drain<void>());
      // It ends at once when it may not see the screen.
      final early = await run.exitCode
          .then<int?>((x) => x)
          .timeout(const Duration(milliseconds: 900), onTimeout: () => null);
      if (early != null) {
        _run = null;
        Log.warn('the screen recorder ended at once: $early');
        throw AppFailure(Platform.isMacOS ? 'no_permission' : 'not_supported', why: 'screen');
      }
      _film = film;
    } on ProcessException catch (e) {
      Log.error('no screen recorder', e);
      throw const AppFailure('not_supported', why: 'screen');
    }
  }

  @override
  Future<String?> stop() async {
    final film = _film;
    _film = null;
    if (film == null) return null;
    if (Platform.isAndroid) {
      await _android.invokeMethod<void>('stop');
    } else {
      final run = _run;
      _run = null;
      if (run != null) {
        // Both write the end of the film when they are asked to stop, and lose it when they are killed.
        if (Platform.isMacOS || _wayland) {
          run.kill(ProcessSignal.sigint);
        } else {
          run.stdin.write('q');
          await run.stdin.flush();
        }
        await run.exitCode.timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            run.kill();
            return -1;
          },
        );
      }
    }
    final file = File(film);
    return file.existsSync() && file.lengthSync() > 0 ? film : null;
  }

  /// Wayland lets no app film the screen by itself. GNOME and KDE have a recorder.
  Future<void> _openRecorder() async {
    for (final (program, args) in const [
      ('gnome-screenshot', ['--interactive']),
      ('spectacle', ['--launchonly']),
      ('kooha', <String>[]),
      ('obs', <String>[]),
    ]) {
      try {
        await Process.start(program, args, mode: ProcessStartMode.detached);
        return;
      } on ProcessException {
        continue;
      }
    }
    throw const AppFailure('not_supported', why: 'screen');
  }
}

/// A recorder that yfme can start and stop itself on Wayland: Hyprland, Sway and others like them let one see the screen.
/// GNOME and KDE let only their own, so there it is null, as where none is installed.
@visibleForTesting
String? waylandRecorder(Map<String, String> env, {bool Function(String file)? isThere}) {
  final desktop = (env['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase();
  if (desktop.isEmpty || desktop.contains('gnome') || desktop.contains('kde')) return null;
  final there = isThere ?? FileSystemEntity.isFileSync;
  for (final name in const ['wf-recorder', 'wl-screenrec']) {
    for (final folder in (env['PATH'] ?? '').split(':')) {
      if (folder.isNotEmpty && there(path.join(folder, name))) return path.join(folder, name);
    }
  }
  return null;
}

/// Phones play only this order of colours. The other one takes it by itself.
@visibleForTesting
List<String> waylandArguments(String recorder) =>
    recorder.endsWith('wf-recorder') ? const ['-x', 'yuv420p'] : const [];

/// What ffmpeg is told to film the whole screen, on Windows and X11.
@visibleForTesting
List<String> filmArguments(String film, {bool? windows, String? display}) {
  final win = windows ?? Platform.isWindows;
  return [
    '-hide_banner', '-loglevel', 'error', '-y', //
    '-f', win ? 'gdigrab' : 'x11grab',
    '-framerate', '30',
    '-i', win ? 'desktop' : (display ?? Platform.environment['DISPLAY'] ?? ':0'),
    // Players want even sides and this order of colours.
    '-vf', 'crop=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p',
    // It is in both builds that come with yfme.
    '-c:v', 'libopenh264', '-b:v', '8M',
    // Can be opened up to the last second, also when the computer goes out in the middle.
    '-movflags', '+frag_keyframe+empty_moov',
    film,
  ];
}
