import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'pick.dart';

/// Folders that the core reads and writes by their path: for a backup, for bringing in and for taking out.
///
/// Android gives a picked folder as an address that only Kotlin can use. With the right to manage files, which it asks the
/// person for on a page of its settings, the same folder can be used by its path, on the phone, on a card or on a disk.
abstract interface class Folders {
  /// Whether the system will ask for that right first. Then a sentence that says why comes before.
  Future<bool> get asks;

  /// The path of the folder the person picked, or null when nothing was picked. Throws `no_permission`, or
  /// `not_supported` when the folder has no path, as one in the cloud.
  Future<String?> pick();

  /// Removes a copy that a picker made on the way into yfme, once it was taken.
  Future<void> done(DropFile picked);
}

final foldersProvider = Provider<Folders>((ref) => SystemFolders(ref.watch(pickerProvider)));

class SystemFolders implements Folders {
  const SystemFolders(this._picker);
  final Picker _picker;

  /// The right to manage files is new in Android 11. Before that it is the one for the storage.
  Future<bool> _may({required bool ask}) async {
    if (!Platform.isAndroid) return true;
    for (final p in [Permission.manageExternalStorage, Permission.storage]) {
      if (await p.isGranted || ask && await p.request().isGranted) return true;
    }
    return false;
  }

  @override
  Future<bool> get asks async => !await _may(ask: false);

  @override
  Future<String?> pick() async {
    if (!await _may(ask: true)) throw const AppFailure('no_permission', why: 'files');
    final f = await _picker.folder();
    if (f == null) return null;
    final path = f.path ?? pathOfTree(Uri.parse(f.uri ?? ''));
    if (path == null || !Directory(path).existsSync()) {
      throw const AppFailure('not_supported', why: 'folder without a path');
    }
    return path;
  }

  @override
  Future<void> done(DropFile picked) async {
    final path = picked.path;
    if (!picked.take || path == null) return;
    try {
      await File(path).delete();
    } on Object catch (e) {
      Log.error('folders: a copy stayed', e);
    }
  }
}

/// `content://com.android.externalstorage.documents/tree/1A2B-3C4D%3ABackup` is `/storage/1A2B-3C4D/Backup`. Null for a folder
/// that lies in no storage of the phone.
String? pathOfTree(Uri tree) {
  if (tree.host != 'com.android.externalstorage.documents') return null;
  final s = tree.pathSegments;
  if (s.length < 2 || s.first != 'tree') return null;
  final cut = s[1].indexOf(':');
  if (cut <= 0) return null;
  final (disk, inside) = (s[1].substring(0, cut), s[1].substring(cut + 1));
  if (disk.contains('/') || inside.split('/').contains('..')) return null;
  final root = switch (disk) {
    'primary' => '/storage/emulated/0',
    'home' => '/storage/emulated/0/Documents',
    _ => '/storage/$disk',
  };
  return inside.isEmpty ? root : '$root/$inside';
}
