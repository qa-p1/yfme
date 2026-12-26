import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;
import 'package:url_launcher/url_launcher.dart';

import '../core/failure.dart';
import '../core/log.dart';
import 'phone_extras.dart';

/// Hands files and links to the system: opens them in their own app, or shows a file in its folder.
abstract interface class FileOpener {
  /// Phones have no folders a person could look into.
  bool get canShow;

  /// Opens a file in the app the system has for it. Throws `not_supported` when there is none.
  Future<void> open(String file);

  /// Opens the folder of a file with the file marked.
  Future<void> show(String file);

  /// Opens a link in the browser, or in the app it belongs to.
  Future<void> link(Uri to);
}

final fileOpenerProvider = Provider<FileOpener>((ref) => const SystemOpener());

class SystemOpener implements FileOpener {
  const SystemOpener();

  @override
  bool get canShow => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Future<void> open(String file) async {
    if (Platform.isWindows) {
      // The package goes through `cmd`, which would run what stands after an & in a name.
      if (await launchUrl(Uri.file(file, windows: true))) return;
      throw const AppFailure('not_supported', why: 'no app');
    }
    if (Platform.isAndroid) {
      // The package wants the right to all files for one in Documents, where the files of the chat are. yfme owns them and can hand
      // on the one without it.
      return switch (await PhoneChannel().view(file)) {
        'done' => null,
        'gone' => throw const AppFailure('not_found'),
        _ => throw const AppFailure('not_supported', why: 'no app'),
      };
    }
    final done = await OpenFilex.open(file);
    switch (done.type) {
      case ResultType.done:
        return;
      case ResultType.fileNotFound:
        throw const AppFailure('not_found');
      case ResultType.permissionDenied:
        throw const AppFailure('no_permission');
      case ResultType.noAppToOpen || ResultType.error:
        throw const AppFailure('not_supported', why: 'no app');
    }
  }

  @override
  Future<void> show(String file) async {
    if (!canShow) throw const AppFailure('not_supported', why: 'folders');
    try {
      if (Platform.isWindows) {
        // Explorer gives 1 even when all went well.
        await Process.run('explorer.exe', ['/select,', file]);
        return;
      }
      if (Platform.isMacOS) return _ran(await Process.run('open', ['-R', file]));
      final asked = await Process.run('dbus-send', [
        '--session',
        '--print-reply',
        '--dest=org.freedesktop.FileManager1',
        '/org/freedesktop/FileManager1',
        'org.freedesktop.FileManager1.ShowItems',
        // A comma would part it into two files.
        'array:string:${Uri.file(file).toString().replaceAll(',', '%2C')}',
        'string:',
      ]);
      // A file manager that cannot mark a file still opens the folder.
      if (asked.exitCode != 0) _ran(await Process.run('xdg-open', [path.dirname(file)]));
    } on ProcessException catch (e) {
      Log.error('no file manager', e);
      throw const AppFailure('not_supported', why: 'file manager');
    }
  }

  void _ran(ProcessResult r) {
    if (r.exitCode != 0) throw const AppFailure('not_found');
  }

  @override
  Future<void> link(Uri to) async {
    if (!const {'https', 'http', 'mailto', 'tel', 'sms', 'geo'}.contains(to.scheme)) {
      throw const AppFailure('refused', why: 'link');
    }
    if (!await launchUrl(to, mode: LaunchMode.externalApplication)) {
      throw const AppFailure('not_supported', why: 'no app');
    }
  }
}
