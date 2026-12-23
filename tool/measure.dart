// Measures the Speed table of docs/spec.md, as far as that needs no phone, and says what is over its target.
//
//   dart run tool/measure.dart [things] [megabytes] [--app]
//
// The core's rows come from rust/core/examples/measure.rs: two devices on this machine. With --app the real app is
// built too and scrolled through the chat (integration_test/scroll_test.dart); that needs a screen, or xvfb-run.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final numbers = args.where((a) => !a.startsWith('--')).toList();
  final things = numbers.isEmpty ? '100000' : numbers.first;
  final megabytes = numbers.length < 2 ? '1024' : numbers[1];
  final m = await _core(things, megabytes);
  stdout.writeln(jsonEncode(m)); // they are there even when the app does not run here
  var app = const <String, Object?>{};
  var broken = false;
  if (args.contains('--app')) {
    try {
      app = await _app(things);
    } on StateError catch (e) {
      // The rows of the core count without it.
      stderr.writeln('The app was not measured. $e');
      broken = true;
    }
  }

  double at(String name, [String what = 'p95']) => switch (m[name] ?? app[name]) {
    final Map<String, Object?> s => (s[what]! as num).toDouble(),
    final num n => n.toDouble(),
    _ => double.nan,
  };
  final plain = at('plain_mb_s');
  final file = at('file_mb_s');
  final rows = [
    // What the window itself needs on top is measured with --app.
    (
      'Open the core to the first page',
      '${at('open_core_ms')} ms',
      '300 ms',
      at('open_core_ms') <= 300,
    ),
    (
      'Text dropped here is on another device',
      '${at('text_ms')} ms',
      '1000 ms',
      at('text_ms') <= 1000,
    ),
    ('Copy here, paste there', '${at('copy_ms')} ms', '1000 ms', at('copy_ms') <= 1000),
    ('Search through $things things', '${at('find_ms')} ms', '100 ms', at('find_ms') <= 100),
    ('One page of the chat', '${at('page_ms')} ms', '10 ms', at('page_ms') <= 10),
    // Wi-Fi gives at most about 120 MB/s, so a link that is faster than that is never what slows it.
    ('Files between two devices', '$file MB/s, a plain copy $plain MB/s', '120 MB/s', file >= 120),
    if (m.containsKey('idle_percent'))
      ('With nothing to do', '${at('idle_percent')} % of a core', '1 %', at('idle_percent') < 1),
    if (app.isNotEmpty) ...[
      ('Open the app to the chat', '${at('open_app_ms')} ms', '1000 ms', at('open_app_ms') <= 1000),
      ('One frame while scrolling', '${at('frame_ms')} ms', '16 ms', at('frame_ms') <= 16),
    ],
  ];
  stdout
    ..writeln('95 of 100 tries were at least this fast.\n')
    ..writeln('| What | Measured | Target | |')
    ..writeln('|---|---|---|---|');
  for (final (what, got, target, ok) in rows) {
    stdout.writeln('| $what | $got | $target | ${ok ? 'ok' : 'over'} |');
  }
  stdout.writeln('\n${const JsonEncoder.withIndent('  ').convert({...m, ...app})}');
  if (broken || rows.any((r) => !r.$4)) exitCode = 1;
}

Future<Map<String, Object?>> _core(String things, String megabytes) async {
  final r = await _example([things, megabytes]);
  return _last('${r.stdout}', r, (l) => l);
}

/// In profile mode, because debug mode is many times slower than what people get.
Future<Map<String, Object?>> _app(String things) async {
  final chat = Directory.systemTemp.createTempSync('yfme measure');
  try {
    final made = await _example(['fill', chat.path, things]);
    if (made.exitCode != 0) return _last('', made, (l) => l);
    return await _scroll(chat.path);
  } finally {
    chat.deleteSync(recursive: true);
  }
}

Future<ProcessResult> _example(List<String> words) => Process.run(
  'cargo',
  [
    ...['run', '--release', '--quiet', '--manifest-path', 'rust/Cargo.toml', '-p', 'yfme_core'],
    ...['--example', 'measure', '--', ...words],
  ],
  environment: {'YFME_OFFLINE': '1'},
);

Future<Map<String, Object?>> _scroll(String chat) async {
  final r = await Process.run('flutter', [
    ...['drive', '--profile', '-d', Platform.operatingSystem],
    ...[
      '--driver',
      'test_driver/integration_test.dart',
      '--target',
      'integration_test/scroll_test.dart',
    ],
    '--dart-define=CHAT=$chat',
  ], runInShell: Platform.isWindows);
  const mark = 'MEASURED ';
  return _last(
    '${r.stdout}',
    r,
    (l) => l.contains(mark) ? l.substring(l.indexOf(mark) + mark.length) : '',
  );
}

Map<String, Object?> _last(String out, ProcessResult r, String Function(String) json) {
  for (final l in const LineSplitter().convert(out).reversed.map(json)) {
    if (l.startsWith('{')) return jsonDecode(l) as Map<String, Object?>;
  }
  throw StateError('It gave no numbers (exit code ${r.exitCode}).\n${r.stdout}\n${r.stderr}');
}
