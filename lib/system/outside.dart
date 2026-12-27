import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'phone_extras.dart';

/// Where a phone can keep what stays when yfme is deleted.
class OutsidePlace {
  const OutsidePlace(this.folder, {this.sees = true, this.writes = true, this.files = false});
  final String folder;

  /// yfme may read what an earlier yfme wrote there.
  final bool sees;

  /// yfme may write there now, without asking.
  final bool writes;

  /// The files of the chat can live there themselves.
  final bool files;
}

/// The folder outside of the app. Android has one for every app, Documents. On an iPhone the person picks one.
abstract interface class Outside {
  /// A phone. What a computer keeps stays when yfme is deleted there.
  bool get can;

  /// The person picks the folder themselves.
  bool get picks;

  /// Null when there is none yet, or when it cannot be reached.
  Future<OutsidePlace?> at();

  /// Asks for what is missing: the right to all files on Android, the folder on an iPhone. Null when the person said no.
  Future<OutsidePlace?> ask();

  /// Folders with a chat of an earlier yfme, by their names alone: they may not be readable yet.
  Future<List<String>> found();

  /// The name of the folder an iPhone had before yfme was installed again, when it wants the person to point at it once more.
  Future<String?> remembered();

  /// The copy goes on in this folder, which was picked for bringing a chat back. False when it lies on another disk.
  Future<bool> adopt(String folder);

  /// Lets go of a picked folder.
  Future<void> forget();

  /// Opens the other folders that were picked, as for a backup. Those with a new path: before and now.
  Future<Map<String, String>> enter();
}

final outsideProvider = Provider<Outside>((ref) => SystemOutside());

class SystemOutside implements Outside {
  SystemOutside([PhoneChannel? phone]) : _phone = phone ?? PhoneChannel();
  final PhoneChannel _phone;

  @override
  bool get can => _phone.can;
  @override
  bool get picks => Platform.isIOS;

  @override
  Future<OutsidePlace?> at() async {
    if (!can) return null;
    final a = await _phone.outside('at');
    return a == null ? null : placeOf(a, android: !picks);
  }

  @override
  Future<OutsidePlace?> ask() async {
    if (picks) {
      final folder = await _phone.pickFolder(copy: true);
      return folder == null ? null : OutsidePlace(folder);
    }
    // The right to all files is new in Android 11. Before that it is the one for the storage.
    for (final p in [Permission.manageExternalStorage, Permission.storage]) {
      if (await p.request().isGranted) break;
    }
    final now = await at();
    return now == null || !now.sees ? null : now;
  }

  @override
  Future<List<String>> found() async {
    final a = await at();
    if (a == null) return const [];
    // An iPhone's folder may hold it, or one that yfme made in it. The core looks which.
    return picks ? [a.folder] : chatsIn(path.dirname(a.folder));
  }

  @override
  Future<String?> remembered() async {
    if (!picks) return null;
    final a = await _phone.outside('at');
    return yes(a?['gone']) ? str(a?['name']) : null;
  }

  @override
  Future<bool> adopt(String folder) async => picks && await _phone.adopt(folder);

  @override
  Future<void> forget() async {
    if (picks) await _phone.outside('forget');
  }

  @override
  Future<Map<String, String>> enter() async => picks ? await _phone.enterFolders() : const {};
}

/// What the phone said, as a place. The folder of an iPhone is the one that was picked, Android's gets one of its own in Documents.
OutsidePlace? placeOf(Map<String, Object?> a, {required bool android}) {
  final folder = str(a['folder']);
  if (folder.isEmpty) return null;
  if (!android) return OutsidePlace(folder);
  return OutsidePlace(
    path.join(folder, 'yfme'),
    sees: yes(a['sees']),
    writes: yes(a['writes']),
    files: true,
  );
}

/// `yfme`, `yfme 2` and so on, where a chat lies in them. Android shows folders to every app, and what is in them only to the one
/// that wrote it.
List<String> chatsIn(String documents) {
  final out = <String>[];
  for (var n = 1; n < 100; n++) {
    final at = path.join(documents, n == 1 ? 'yfme' : 'yfme $n');
    try {
      if (Directory(path.join(at, 'yfme-backup')).existsSync()) out.add(at);
    } on FileSystemException {
      // Not even to be looked at. Then it is not offered.
    }
    // One may have been taken away in between, but not many.
    if (n > 3 && out.length < n - 3) break;
  }
  return out;
}

/// Turns the copy on by itself as soon as there is something to lose, and tells the core on each start where an iPhone's folder is
/// now.
class CopyOutside {
  CopyOutside(this._core, this._outside);
  final CoreApi _core;
  final Outside _outside;
  StreamSubscription<CoreState>? _sub;
  bool _done = false;

  Future<void> start() async {
    if (!_outside.can) return;
    if (_outside.picks) _follow().ignore();
    _sub = _core.states.listen((s) => _look(s).ignore());
    await _look(_core.now);
  }

  /// The backup goes on where its folder is now.
  Future<void> _follow() async {
    try {
      final moved = await _outside.enter();
      if (moved.isEmpty) return;
      final now = moved[str((await _core.ask(const Ask('backup')))['folder'])];
      if (now != null) await _core.run(BackupSet(folder: now));
    } on Object catch (e) {
      Log.error('outside: a folder could not be opened', e);
    }
  }

  Future<void> _look(CoreState s) async {
    if (_done || !s.setUp || s.counts.things == 0) return;
    // Once each time yfme starts. What did not work is said by the core, and the page Backup helps.
    _done = true;
    try {
      await _turnOn();
    } on Object catch (e) {
      Log.error('outside: the copy could not be turned on', e);
    }
  }

  Future<void> _turnOn() async {
    final copy = object((await _core.ask(const Ask('backup')))['copy']);
    if (yes(copy['off'])) return;
    final on = yes(copy['on']);
    // Android's stays where it is. An iPhone may give the picked folder another path after each start.
    if (on && !_outside.picks) return;
    final at = await _outside.at();
    if (at == null || !at.writes) return;
    final a = await _core.run(
      CopyOn(
        at.folder,
        files: at.files,
        sees: at.sees,
        beside: !_outside.picks,
        inside: _outside.picks,
      ),
    );
    if (yes(a['other']) && !on && !yes(_core.now.settings['old_chat_said'])) {
      await _core.run(const Setting('old_chat_said', true));
      await _core.run(const Setting('note', 'old_chat'));
    }
  }

  Future<void> dispose() async => _sub?.cancel();
}
