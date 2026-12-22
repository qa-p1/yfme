import 'package:flutter/foundation.dart';

/// Where every line of the log goes. Never give it a key, a code, a link, a file name or anything a
/// person kept: say what happened and give numbers and codes only.
abstract final class Log {
  static final List<String> _last = [];

  /// The newest lines, for "Copy the log" in About.
  static List<String> get last => List.unmodifiable(_last);

  static void info(String what) => _write('i', what);
  static void warn(String what) => _write('w', what);

  /// Only the kind of an error is written. Its text can hold paths and links.
  static void error(String what, Object error) => _write('e', '$what: ${error.runtimeType}');

  static void _write(String level, String what) {
    final line = '${DateTime.now().toIso8601String()} $level $what';
    _last.add(line);
    if (_last.length > 500) _last.removeRange(0, _last.length - 500);
    if (kDebugMode) debugPrint(line);
  }
}
