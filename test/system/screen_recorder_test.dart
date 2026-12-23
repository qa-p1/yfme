import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/saver/ffmpeg.dart';
import 'package:yfme/system/screen_recorder.dart';

/// The own build of ffmpeg, which knows the encoder that is used, if it was fetched.
String? _ours() {
  final out = Directory('tool/cache/out');
  if (!out.existsSync()) return findFfmpeg();
  return out
          .listSync()
          .whereType<Directory>()
          .map((d) => '${d.path}/bin/ffmpeg')
          .where((f) => File(f).existsSync())
          .firstOrNull ??
      findFfmpeg();
}

void main() {
  test('Windows and X11 are asked in their own way', () {
    expect(filmArguments('a.mp4', windows: true), containsAllInOrder(['gdigrab', '-i', 'desktop']));
    expect(
      filmArguments('a.mp4', windows: false, display: ':7'),
      containsAllInOrder(['x11grab', '-i', ':7']),
    );
  });

  test(
    'Hyprland and Sway are filmed by the recorder that is there, GNOME and KDE by their own',
    () {
      String? on(String desktop, Set<String> there) => waylandRecorder({
        'XDG_CURRENT_DESKTOP': desktop,
        'PATH': '/usr/local/bin:/usr/bin',
      }, isThere: there.contains);
      const both = {'/usr/bin/wf-recorder', '/usr/local/bin/wl-screenrec'};
      expect(on('Hyprland', both), '/usr/bin/wf-recorder');
      expect(on('sway', {'/usr/local/bin/wl-screenrec'}), '/usr/local/bin/wl-screenrec');
      expect(on('Hyprland', {}), isNull);
      expect(on('ubuntu:GNOME', both), isNull);
      expect(on('KDE', both), isNull);
      expect(waylandArguments('/usr/bin/wf-recorder'), ['-x', 'yuv420p']);
      expect(waylandArguments('/usr/bin/wl-screenrec'), isEmpty);
    },
  );

  test('a real screen is filmed, and stopping keeps the film', () async {
    final ffmpeg = _ours();
    final screen = Platform.isLinux && File('/usr/bin/Xvfb').existsSync();
    if (ffmpeg == null || !screen) return markTestSkipped('needs Xvfb and ffmpeg');
    final dir = Directory.systemTemp.createTempSync('yfme-screen');
    addTearDown(() => dir.deleteSync(recursive: true));
    final x = await Process.start('Xvfb', [':97', '-screen', '0', '641x361x24']);
    addTearDown(x.kill);
    await Future<void>.delayed(const Duration(seconds: 1));
    final film = '${dir.path}/film.mp4';
    final run = await Process.start(ffmpeg, filmArguments(film, windows: false, display: ':97'));
    final said = StringBuffer();
    run.stderr.listen((b) => said.write(String.fromCharCodes(b)));
    await Future<void>.delayed(const Duration(seconds: 3));
    run.stdin.write('q');
    await run.stdin.flush();
    expect(await run.exitCode.timeout(const Duration(seconds: 20)), 0, reason: '$said');
    final about = await Process.run(ffmpeg, ['-hide_banner', '-i', film]);
    // Even sides, though the screen has odd ones.
    expect(about.stderr, contains('640x360'));
  });
}
