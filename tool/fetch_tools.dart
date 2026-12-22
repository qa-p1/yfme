import 'dart:io';

/// Puts the LGPL build of ffmpeg next to the app on Windows and Linux: the same file every time, checked
/// against its SHA-256. Run by the builds: `dart run tool/fetch_tools.dart <folder>`.
const _tag = 'autobuild-2026-11-30-12-45';
const _from = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/$_tag';

class Tool {
  const Tool(this.file, this.sha256);
  final String file, sha256;
}

const _tools = <String, Tool>{
  'windows': Tool(
    'ffmpeg-n8.1.3-1018-g945159fc5b-win64-lgpl-8.1.zip',
    'a38f0e8a61686838186ac51e7b81afe3e23a5950b5e9346b38114689da8e02bc',
  ),
  'linux': Tool(
    'ffmpeg-n8.1.3-1018-g945159fc5b-linux64-lgpl-8.1.tar.xz',
    '254dbd9798cfd2248168239121a3385f06c6d41919051ebe11a5317c2ac2af5e',
  ),
};

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run tool/fetch_tools.dart <folder>');
    exitCode = 64;
    return;
  }
  final tool = _tools[Platform.operatingSystem];
  if (tool == null) {
    stdout.writeln('Nothing to fetch here: this system edits videos itself.');
    return;
  }
  final to = Directory(args.first)..createSync(recursive: true);
  final cache = File('tool/cache/${tool.file}');
  if (!cache.existsSync() || await _sum(cache) != tool.sha256) {
    cache.parent.createSync(recursive: true);
    await _download(Uri.parse('$_from/${tool.file}'), cache);
  }
  final sum = await _sum(cache);
  if (sum != tool.sha256) {
    cache.deleteSync();
    stderr.writeln('${tool.file} is not the file that was checked: $sum');
    exitCode = 1;
    return;
  }
  final out = Directory('tool/cache/out');
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  // Both systems have a tar that opens this kind of archive.
  final tar = await Process.run('tar', ['-xf', cache.absolute.path, '-C', out.absolute.path]);
  if (tar.exitCode != 0) {
    stderr.writeln(tar.stderr);
    exitCode = 1;
    return;
  }
  final names = Platform.isWindows ? {'ffmpeg.exe'} : {'ffmpeg'};
  for (final f in out.listSync(recursive: true).whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (names.contains(name)) f.copySync('${to.path}/$name');
    if (name == 'LICENSE.txt') f.copySync('${to.path}/ffmpeg-LICENSE.txt');
  }
  stdout.writeln('ffmpeg is in ${to.path}');
}

Future<void> _download(Uri from, File to) async {
  final client = HttpClient();
  try {
    final answer = await (await client.getUrl(from)).close();
    if (answer.statusCode != 200) throw HttpException('HTTP ${answer.statusCode}', uri: from);
    await answer.pipe(to.openWrite());
  } finally {
    client.close();
  }
}

/// The SHA-256 of a file, from the system's own tool.
Future<String> _sum(File f) async {
  final r = Platform.isWindows
      ? await Process.run('certutil', ['-hashfile', f.absolute.path, 'SHA256'])
      : await Process.run('sha256sum', [f.absolute.path]);
  return RegExp(r'\b[0-9a-f]{64}\b').firstMatch('${r.stdout}'.toLowerCase())?.group(0) ?? '';
}
