import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import 'pick.dart';

/// Files on their way into the chat, and out of it.
abstract interface class Passing {
  /// A copy of [f] that the core may take away. What was only on its way stays the same one; a file of the person is copied,
  /// so that theirs stays where it is.
  Future<DropFile> own(DropFile f);

  /// All of a small file, by its path or by the core's address for it.
  Future<List<int>> read(Uri at);

  /// Puts bytes into a file with this name, for the core to take.
  Future<String> write(List<int> bytes, String name);
}

final passingProvider = Provider<Passing>((ref) => const SystemPassing());

class SystemPassing implements Passing {
  const SystemPassing();
  static var _n = 0;

  static Future<File> _place(String name) async {
    final folder = Directory(
      path.join((await passing()).path, '${DateTime.now().microsecondsSinceEpoch}-${_n++}'),
    );
    await folder.create(recursive: true);
    return File(path.join(folder.path, name.isEmpty ? 'file' : name));
  }

  @override
  Future<DropFile> own(DropFile f) async {
    final from = f.path;
    if (from == null) throw const AppFailure('not_supported', why: 'address');
    if (f.take) return f;
    final to = await _place(path.basename(from));
    try {
      await File(from).copy(to.path);
    } on FileSystemException catch (e) {
      throw _why(e, to);
    }
    return f.copyWith(path: to.path, name: f.name ?? path.basename(from), take: true);
  }

  @override
  Future<List<int>> read(Uri at) async {
    if (at.scheme == 'file' || at.scheme.isEmpty) {
      return File(at.scheme.isEmpty ? at.path : at.toFilePath()).readAsBytes();
    }
    final client = HttpClient();
    try {
      final got = await (await client.getUrl(at)).close();
      if (got.statusCode != HttpStatus.ok) throw const AppFailure('no_copy');
      return [await for (final part in got) ...part];
    } on SocketException {
      throw const AppFailure('no_copy');
    } finally {
      client.close();
    }
  }

  @override
  Future<String> write(List<int> bytes, String name) async {
    final to = await _place(name);
    try {
      await to.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (e) {
      throw _why(e, to);
    }
    return to.path;
  }

  static AppFailure _why(FileSystemException e, File half) {
    Log.error('a file could not be copied', e);
    if (half.existsSync()) half.deleteSync();
    return AppFailure(const {28, 112}.contains(e.osError?.errorCode) ? 'disk_full' : 'not_found');
  }
}
