import 'dart:io';

import 'package:path/path.dart' as p;

/// The ffmpeg that `tool/fetch_tools.dart` put into `bin` beside the app on Windows and Linux, or one on the PATH while yfme
/// is being built. Null on systems that edit videos themselves, and when there is none.
String? findFfmpeg({String? beside, Map<String, String>? surroundings, bool? needed}) {
  if (!(needed ?? (Platform.isWindows || Platform.isLinux))) return null;
  final env = surroundings ?? Platform.environment;
  final name = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  final own = beside ?? p.dirname(Platform.resolvedExecutable);
  final path = env[Platform.isWindows ? 'Path' : 'PATH'] ?? env['PATH'] ?? '';
  final set = env['YFME_FFMPEG'] ?? '';
  for (final file in [
    if (set.isNotEmpty) set,
    p.join(own, 'bin', name),
    p.join(own, name),
    for (final d in path.split(Platform.isWindows ? ';' : ':'))
      if (d.isNotEmpty) p.join(d, name),
  ]) {
    if (FileSystemEntity.isFileSync(file)) return file;
  }
  return null;
}
