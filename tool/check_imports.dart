import 'dart:io';

/// Checks "Who may import whom" from docs/architecture.md, and that only log.dart prints.
/// `dart run tool/check_imports.dart [folder]`: exit code 1 with file and line for every break.
void main(List<String> args) {
  final root = args.isEmpty ? '.' : args.first;
  final breaks = check(Directory('$root/lib'));
  for (final b in breaks) {
    stdout.writeln(b);
  }
  exitCode = breaks.isEmpty ? 0 : 1;
}

const _screens = {'chat', 'thing', 'find', 'more', 'desk'};

/// What each part of lib/ may use, beside itself.
const _may = <String, Set<String>>{
  'chat': {'ui', 'core', 'saver', 'system'},
  'thing': {'ui', 'core', 'saver', 'system'},
  'find': {'ui', 'core', 'saver', 'system'},
  'more': {'ui', 'core', 'saver', 'system'},
  'desk': {'ui', 'core', 'saver', 'system'},
  'ui': {'core/models.dart'},
  'core': {'src'},
  'saver': {'core', 'src'},
  'system': {'core', 'saver'},
  'app': {..._screens, 'ui', 'core', 'saver', 'system', 'src'},
  'main.dart': {'app', 'core'},
};

final _import = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');
final _print = RegExp(r'(?<![\w.])(?:debugPrint|print)\s*\(');

List<String> check(Directory lib) {
  final out = <String>[];
  final root = Uri.directory(lib.absolute.path);
  final files =
      lib
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final here = Uri.file(f.absolute.path).path.substring(root.path.length);
    final part = here.split('/').first;
    if (part == 'src') continue;
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_print.hasMatch(line.split('//').first) && here != 'core/log.dart') {
        out.add('lib/$here:${i + 1}: print. Use Log from lib/core/log.dart');
      }
      final uri = _import.firstMatch(line)?.group(1);
      if (uri == null) continue;
      String target;
      if (uri.startsWith('package:yfme/')) {
        target = uri.substring('package:yfme/'.length);
      } else if (uri.contains(':')) {
        continue;
      } else {
        target = Uri.file(f.absolute.path).resolve(uri).path;
        if (!target.startsWith(root.path)) continue;
        target = target.substring(root.path.length);
      }
      final to = target.split('/').first;
      final may = _may[part] ?? const {};
      if (to != part && !may.contains(to) && !may.contains(target)) {
        out.add('lib/$here:${i + 1}: $part may not import $target');
      }
    }
  }
  return out;
}
