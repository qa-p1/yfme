import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/log.dart';

/// What only a computer has: starting with it, and "Send to yfme" on right-click in the file manager.
abstract interface class ComputerWays {
  /// Windows, macOS and Linux.
  bool get can;

  /// Whether yfme starts with the computer, as the system has it. The person may change that outside of yfme too.
  bool get startsUp;

  /// Throws `not_supported` when the system refuses.
  void startUp({required bool on});

  /// Why there can be no "Send to yfme", or null.
  String? get noRightClick;
  Future<bool> get rightClick;
  Future<void> setRightClick({required bool on});

  /// What to write in a terminal that does not know `yfme`. Null where every terminal knows it, and on phones.
  String? get commandLine;
}

final computerProvider = Provider<ComputerWays>((ref) => SystemComputer());

class SystemComputer implements ComputerWays {
  SystemComputer({
    String? system,
    Map<String, String>? env,
    String? app,
    Future<ProcessResult> Function(String program, List<String> args)? run,
  }) : _system = system ?? Platform.operatingSystem,
       _env = env ?? Platform.environment,
       _app = app ?? Platform.resolvedExecutable,
       _run = run ?? Process.run;

  final String _system;
  final Map<String, String> _env;
  final String _app;
  final Future<ProcessResult> Function(String program, List<String> args) _run;

  @override
  bool get can => const {'windows', 'macos', 'linux'}.contains(_system);

  // ---- starting with the computer ----

  /// The same name and words as the installer writes on Windows, so that both mean the same entry.
  T? _login<T>(T Function(LaunchAtLogin l) use) {
    final l = LaunchAtLogin.createWithIdAndDisplayName('yfme', 'yfme');
    if (l == null) return null;
    try {
      // An AppImage lies somewhere else each time it runs; only its own file stays.
      l.setProgram(_env['APPIMAGE'] ?? _app, const ['--hidden']);
      return use(l);
    } finally {
      l.dispose();
    }
  }

  @override
  bool get startsUp {
    try {
      return _login((l) => l.isEnabled) ?? false;
    } on Object catch (e) {
      Log.error('computer: starting with it cannot be read', e);
      return false;
    }
  }

  @override
  void startUp({required bool on}) {
    bool? done;
    try {
      done = _login((l) => on ? l.enable() : l.disable());
    } on Object catch (e) {
      Log.error('computer: starting with it cannot be changed', e);
    }
    if (done != true) throw const AppFailure('not_supported', why: 'login item');
  }

  // ---- right-click ----

  static const _name = 'Send to yfme';

  p.Context get _path => _system == 'windows' ? p.windows : p.posix;

  /// The command line that lies beside the app.
  String get cli => _path.normalize(
    _path.joinAll([
      _path.dirname(_app),
      if (_system == 'macos') ...['..', 'Resources'],
      'bin',
      _system == 'windows' ? 'yfme.exe' : 'yfme',
    ]),
  );

  @override
  String? get commandLine {
    if (!can || _system == 'linux' && _app.startsWith('/usr/')) return null;
    final at = _env['APPIMAGE'] ?? cli;
    return at.contains(' ') ? '"$at"' : at;
  }

  @override
  String? get noRightClick => !can
      ? 'Phones share to yfme instead.'
      : _env['APPIMAGE'] != null
      ? 'This works with the installed yfme, not with the AppImage.'
      : null;

  String get _home => _env['HOME'] ?? '';
  String get _data => _env['XDG_DATA_HOME'] ?? _path.join(_home, '.local', 'share');

  /// The files that make the entry, with what is in them. Nautilus and Nemo, then KDE; or a Quick Action on macOS.
  Map<String, String> files() => switch (_system) {
    'linux' => {
      _path.join(_data, 'nautilus', 'scripts', _name): _script,
      _path.join(_data, 'nemo', 'actions', 'yfme.nemo_action'):
          '[Nemo Action]\nName=$_name\nExec="${_quoted(cli)}" send %F\nIcon-Name=yfme\n'
          'Selection=notnone\nExtensions=any;dir;\n',
      _path.join(_data, 'kio', 'servicemenus', 'yfme.desktop'):
          '[Desktop Entry]\nType=Service\nMimeType=all/all;\nActions=send\n\n'
          '[Desktop Action send]\nName=$_name\nIcon=yfme\nExec="${_quoted(cli)}" send %F\n',
    },
    'macos' => {
      _path.join(_service, 'Info.plist'): _servicePlist,
      _path.join(_service, 'document.wflow'): _workflow,
    },
    _ => const {},
  };

  static String _quoted(String s) => s.replaceAllMapped(RegExp(r'["\\$`]'), (m) => '\\${m[0]}');
  static String _shell(String s) => "'${s.replaceAll("'", r"'\''")}'";
  static String _xml(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

  /// Nautilus gives the files one in a line. Names with spaces stay whole.
  String get _script =>
      '#!/bin/sh\n'
      'printf "%s" "\$NAUTILUS_SCRIPT_SELECTED_FILE_PATHS" | while IFS= read -r f || [ -n "\$f" ]; do\n'
      '  [ -n "\$f" ] && ${_shell(cli)} send "\$f"\n'
      'done\n';

  String get _service => _path.join(_home, 'Library', 'Services', '$_name.workflow', 'Contents');

  static const _head =
      '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
      '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n';

  static const _servicePlist =
      '$_head<dict><key>NSServices</key><array><dict>'
      '<key>NSMenuItem</key><dict><key>default</key><string>$_name</string></dict>'
      '<key>NSMessage</key><string>runWorkflowAsService</string>'
      '<key>NSSendFileTypes</key><array><string>public.item</string></array>'
      '</dict></array></dict></plist>\n';

  String get _workflow =>
      '$_head<dict><key>AMApplicationVersion</key><string>2.10</string>'
      '<key>AMDocumentVersion</key><string>2</string><key>actions</key><array><dict><key>action</key><dict>'
      '<key>AMAccepts</key><dict><key>Container</key><string>List</string><key>Optional</key><true/>'
      '<key>Types</key><array><string>com.apple.cocoa.path</string></array></dict>'
      '<key>AMActionVersion</key><string>2.0.3</string>'
      '<key>AMProvides</key><dict><key>Container</key><string>List</string>'
      '<key>Types</key><array><string>com.apple.cocoa.string</string></array></dict>'
      '<key>ActionBundlePath</key><string>/System/Library/Automator/Run Shell Script.action</string>'
      '<key>ActionName</key><string>Run Shell Script</string>'
      '<key>ActionParameters</key><dict>'
      '<key>COMMAND_STRING</key><string>${_xml('${_shell(cli)} send "\$@"')}</string>'
      '<key>CheckedForUserDefaultShell</key><true/><key>inputMethod</key><integer>1</integer>'
      '<key>shell</key><string>/bin/sh</string><key>source</key><string></string></dict>'
      '<key>BundleIdentifier</key><string>com.apple.RunShellScript</string>'
      '<key>Class Name</key><string>RunShellScriptAction</string>'
      '</dict></dict></array><key>connectors</key><dict/>'
      '<key>workflowMetaData</key><dict>'
      '<key>serviceInputTypeIdentifier</key><string>com.apple.Automator.fileSystemObject</string>'
      '<key>serviceOutputTypeIdentifier</key><string>com.apple.Automator.nothing</string>'
      '<key>workflowTypeIdentifier</key><string>com.apple.Automator.servicesMenu</string>'
      '</dict></dict></plist>\n';

  // ---- links that begin with `yfme:` ----

  static const _scheme = r'HKCU\Software\Classes\yfme';

  /// What Linux calls the app, as in `linux/runner`.
  static const _id = 'io.github.qap1.yfme';

  /// Makes this yfme the one that opens `yfme:` links, for this person only. macOS reads it from the app itself, and installers have
  /// done it already; this is for a yfme that was only unpacked. It changes nothing that is right.
  Future<void> openLinks() async {
    try {
      if (_system == 'windows') return await _linksOnWindows();
      if (_system == 'linux') return await _linksOnLinux();
    } on Object catch (e) {
      // Pairing by the camera inside yfme works without it.
      Log.error('computer: yfme: links', e);
    }
  }

  Future<void> _linksOnWindows() async {
    final now = '"$_app" "%1"';
    final had = await _run('reg', ['query', '$_scheme\\shell\\open\\command', '/ve']);
    if (had.exitCode == 0 && '${had.stdout}'.contains(now)) return;
    for (final args in [
      [_scheme, '/ve', '/d', 'URL:yfme'],
      [_scheme, '/v', 'URL Protocol', '/d', ''],
      ['$_scheme\\shell\\open\\command', '/ve', '/d', now],
    ]) {
      if ((await _run('reg', ['add', ...args, '/f'])).exitCode != 0) {
        throw const AppFailure('no_permission', why: 'registry');
      }
    }
  }

  Future<void> _linksOnLinux() async {
    // A package put its own there for everybody.
    final all = (_env['XDG_DATA_DIRS'] ?? '').split(':').where((d) => d.isNotEmpty);
    final dirs = [...all, '/usr/local/share', '/usr/share'];
    if (dirs.any((d) => File(_path.join(d, 'applications', '$_id.desktop')).existsSync())) return;
    final apps = _path.join(_data, 'applications');
    final entry = File(_path.join(apps, '$_id.desktop'));
    final program = _env['APPIMAGE'] ?? _app;
    // In these files `%` begins a field, and a program with spaces stands in quotes.
    final exec = '"${_quoted(program).replaceAll(r'\', r'\\').replaceAll('%', '%%')}"';
    final icon = _path.join(_path.dirname(_app), 'yfme.png');
    final text =
        '[Desktop Entry]\nType=Application\nName=yfme\nComment=One chat with yourself, on every device\n'
        'Exec=$exec %u\nIcon=${File(icon).existsSync() && _env['APPIMAGE'] == null ? icon : _id}\n'
        'Categories=Utility;Network;\nTerminal=false\nMimeType=x-scheme-handler/yfme;\nStartupWMClass=$_id\n';
    if (entry.existsSync() && entry.readAsStringSync() == text) return;
    await entry.parent.create(recursive: true);
    await entry.writeAsString(text);
    // Not every desktop has these. Most read the folder by themselves.
    for (final (program, args) in [
      ('update-desktop-database', [apps]),
      ('xdg-mime', ['default', '$_id.desktop', 'x-scheme-handler/yfme']),
    ]) {
      try {
        await _run(program, args);
      } on ProcessException {
        continue;
      }
    }
  }

  /// The keys the installer writes too.
  static const _keys = [
    r'HKCU\Software\Classes\*\shell\yfme',
    r'HKCU\Software\Classes\Directory\shell\yfme',
  ];

  @override
  Future<bool> get rightClick async {
    if (noRightClick != null) return false;
    if (_system == 'windows') {
      return (await _run('reg', ['query', _keys.first, '/ve'])).exitCode == 0;
    }
    return files().keys.any((f) => File(f).existsSync());
  }

  @override
  Future<void> setRightClick({required bool on}) async {
    if (noRightClick != null) throw const AppFailure('not_supported', why: 'right-click');
    if (_system == 'windows') return _registry(on);
    try {
      for (final MapEntry(key: path, value: text) in files().entries) {
        final f = File(path);
        if (on) {
          await f.parent.create(recursive: true);
          await f.writeAsString(text);
          // File managers run only what may be run.
          if (_system == 'linux') await _run('chmod', ['755', path]);
        } else if (f.existsSync()) {
          await f.delete();
        }
      }
      final bundle = Directory(_path.dirname(_service));
      if (_system == 'macos' && !on && bundle.existsSync()) await bundle.delete(recursive: true);
    } on FileSystemException catch (e) {
      Log.error('computer: right-click', e);
      throw const AppFailure('no_permission');
    }
  }

  Future<void> _registry(bool on) async {
    Future<void> reg(List<String> args) async {
      if ((await _run('reg', args)).exitCode != 0) {
        throw const AppFailure('no_permission', why: 'registry');
      }
    }

    for (final k in _keys) {
      if (!on) {
        if ((await _run('reg', ['query', k])).exitCode == 0) await reg(['delete', k, '/f']);
        continue;
      }
      await reg(['add', k, '/ve', '/d', _name, '/f']);
      await reg(['add', k, '/v', 'Icon', '/d', _app, '/f']);
      await reg(['add', '$k\\command', '/ve', '/d', '"$cli" send "%1"', '/f']);
    }
  }
}
