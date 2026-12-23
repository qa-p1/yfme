import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodCall;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/core_api.dart';
import '../core/log.dart';

// New photos and videos of the albums that were chosen in Rules go into the chat by themselves, each one once. The albums are
// the setting `albums` of this device: `[{id, name}]`. What was there before an album was chosen is left alone. What is
// deleted on the phone stays in the chat, because only new ones are ever looked at.
//
// An iPhone's own recorder puts its films among the photos too. The one that "Record screen" on Drop waits for comes from there.

/// A photo or a video on the phone.
@immutable
class RollItem {
  const RollItem({required this.id, required this.at, required this.file});
  final String id;

  /// When it was taken, or came onto the phone.
  final DateTime at;

  /// The original. Null when it is gone again, or lies in iCloud and cannot be had now.
  final Future<DropFile?> Function() file;
}

/// The phone's own photos.
abstract interface class PhotoRoll {
  /// Whether yfme may see them. Asks nobody: Rules does that when an album is chosen.
  Future<bool> get allowed;

  /// What an album has from [since] on, the oldest first.
  Future<List<RollItem>> since(String album, DateTime since);

  /// Asks whether yfme may see all of them. Throws `no_permission` when it may not.
  Future<void> ask();

  /// The films that the phone's own recorder made of its screen from [since] on, the oldest first. Only iPhones need this:
  /// there no app can do it itself.
  Future<List<RollItem>> screens(DateTime since);

  /// Tells when anything changed.
  void watch(VoidCallback changed);
  void unwatch();
}

/// What was taken in already, kept over restarts.
abstract interface class RollMemory {
  Future<Map<String, Object?>> read();
  Future<void> write(Map<String, Object?> now);
}

/// Null on computers, which watch folders instead. The app reads it once at its start and calls `start`.
final cameraRollProvider = Provider<CameraRoll?>((ref) {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final roll = CameraRoll(ref.watch(coreProvider), const PhonePhotos(), const RollFile());
  ref.onDispose(roll.stop);
  return roll;
});

class CameraRoll with WidgetsBindingObserver {
  CameraRoll(this._core, this._photos, this._memory);
  final CoreApi _core;
  final PhotoRoll _photos;
  final RollMemory _memory;

  /// A film is still written when the phone first tells of it.
  static const _settles = Duration(seconds: 2);

  StreamSubscription<CoreState>? _states;
  Timer? _soon;
  bool _runs = false;
  bool _busy = false;
  bool _once = false;
  String _chosen = '';

  void start() {
    if (_runs) return;
    _runs = true;
    WidgetsBinding.instance.addObserver(this);
    _photos.watch(_changed);
    _states = _core.states.listen((s) {
      final chosen = jsonEncode(s.settings['albums'] ?? const []);
      if (chosen == _chosen) return;
      _chosen = chosen;
      look().ignore();
    });
    look().ignore();
  }

  void stop() {
    if (!_runs) return;
    _runs = false;
    WidgetsBinding.instance.removeObserver(this);
    _photos.unwatch();
    _states?.cancel().ignore();
    _soon?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _changed();
  }

  void _changed() {
    _soon?.cancel();
    if (_runs) _soon = Timer(_settles, () => look().ignore());
  }

  /// The person starts the phone's own recorder next. The newest film it makes goes into the chat like [into] when yfme is
  /// opened again, also when the phone closed it meanwhile. Throws `no_permission`.
  Future<void> awaitScreen(Drop into) async {
    await _photos.ask();
    await _memory.write({
      ...await _memory.read(),
      'screen': {'since': Clock.now().millisecondsSinceEpoch, 'into': into.toJson()},
    });
  }

  /// So long it is worth looking for it.
  static const _waits = Duration(days: 1);

  /// Takes the newest film of the screen, if one is waited for.
  Future<void> _screen() async {
    final kept = await _memory.read();
    final waits = object(kept['screen']);
    if (waits.isEmpty) return;
    final since = moment(waits['since']);
    Future<void> over([String? id]) => _memory.write(
      {
        ...kept,
        // Else it would come once more with its album.
        'seen': [...listOf(kept['seen'], str), ?id],
      }..remove('screen'),
    );
    if (Clock.now().difference(since) > _waits) return over();
    if (!await _photos.allowed) return;
    final film = (await _photos.screens(since)).lastOrNull;
    final file = await film?.file();
    if (film == null || file == null || !_runs) return;
    await _core.drop(
      Drop.fromJson(object(waits['into']))
          .copyWith(kind: 'video', title: 'Screen recording', at: film.at, files: [file]),
    );
    await over(film.id);
  }

  /// Takes in everything that is new. While it does, another call only makes it look once more.
  Future<void> look() async {
    if (_busy) {
      _once = true;
      return;
    }
    _busy = true;
    try {
      do {
        _once = false;
        await _screen();
        await _take();
      } while (_once && _runs);
    } on Object catch (e) {
      Log.warn('camera roll: ${failureOf(e).code}');
    } finally {
      _busy = false;
    }
  }

  Future<void> _take() async {
    final chosen = [
      for (final a in listOf(_core.now.settings['albums'], object))
        if (str(a['id']).isNotEmpty) str(a['id']),
    ];
    final kept = await _memory.read();
    final before = object(kept['albums']);
    final now = Clock.now();
    // An album counts from the moment it was chosen. One that was given up starts anew when it is chosen again.
    final albums = {for (final id in chosen) id: wholeOr(before[id]) ?? now.millisecondsSinceEpoch};
    final seen = {for (final id in listOf(kept['seen'], str)) id};
    final screen = kept['screen'];
    Future<void> keep() =>
        _memory.write({'albums': albums, 'seen': seen.toList(), 'screen': ?screen});
    if (jsonEncode(albums) != jsonEncode(before)) {
      if (albums.isEmpty) seen.clear();
      await keep();
    }
    if (albums.isEmpty || !await _photos.allowed) return;

    // One photo can lie in several albums.
    final all = <String, RollItem>{};
    for (final MapEntry(key: id, value: since) in albums.entries) {
      final from = DateTime.fromMillisecondsSinceEpoch(since);
      for (final i in await _photos.since(id, from)) {
        if (!i.at.isBefore(from) && !seen.contains(i.id)) all[i.id] = i;
      }
    }
    for (final i in all.values.toList()..sort((a, b) => a.at.compareTo(b.at))) {
      if (!_runs) return;
      final DropFile? file;
      try {
        file = await i.file();
      } on Object catch (e) {
        // It comes with the next look.
        Log.warn('camera roll: one could not be read: ${e.runtimeType}');
        continue;
      }
      if (file == null) continue;
      // Without room, or without the core, all the others would fail too.
      await _core.drop(Drop(files: [file], at: i.at, more: const {'roll': true}));
      seen.add(i.id);
      // Written after each one, so that nothing comes twice when the phone stops the app.
      await keep();
    }
  }
}

/// The photo library of iPhones and the media store of Android.
class PhonePhotos implements PhotoRoll {
  const PhonePhotos();
  static final _calls = <void Function(MethodCall)>[];

  @override
  Future<bool> get allowed async {
    final may = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    );
    return may.hasAccess;
  }

  @override
  Future<void> ask() async {
    final may = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(),
    );
    // With only some pictures a new film would never be among them.
    if (may != PermissionState.authorized) throw const AppFailure('no_permission', why: 'photos');
  }

  @override
  Future<List<RollItem>> screens(DateTime since) async {
    if (!Platform.isIOS) return const [];
    final all = await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: RequestType.video,
      filterOption: _from(since),
    );
    final out = <RollItem>[];
    for (final a in await all.firstOrNull?.getAssetListRange(start: 0, end: 100) ?? const []) {
      // Control Centre gives all its films this name.
      if (!(await a.titleAsync).startsWith('RPReplay')) continue;
      out.add(RollItem(id: a.id, at: a.createDateTime, file: () => _file(a)));
    }
    return out;
  }

  static FilterOptionGroup _from(DateTime since) => FilterOptionGroup(
    createTimeCond: DateTimeCond(min: since, max: DateTime.now().add(const Duration(days: 1))),
    orders: const [OrderOption(asc: true)],
  );

  @override
  Future<List<RollItem>> since(String album, DateTime since) async {
    final AssetPathEntity one;
    try {
      one = await AssetPathEntity.fromId(album, filterOption: _from(since));
    } on Object {
      // The album was deleted.
      return const [];
    }
    final out = <RollItem>[];
    const step = 200;
    for (var at = 0; ; at += step) {
      final some = await one.getAssetListRange(start: at, end: at + step);
      out.addAll([
        for (final a in some) RollItem(id: a.id, at: a.createDateTime, file: () => _file(a)),
      ]);
      if (some.length < step) return out;
    }
  }

  static Future<DropFile?> _file(AssetEntity a) async {
    final f = await a.originFile;
    if (f == null) return null;
    final name = await a.titleAsync;
    return DropFile(
      path: f.path,
      name: name.isEmpty ? path.basename(f.path) : name,
      // An iPhone hands out a copy. On Android it is the photo itself, which stays where it is.
      take: Platform.isIOS,
    );
  }

  @override
  void watch(VoidCallback changed) {
    void call(MethodCall _) => changed();
    _calls.add(call);
    PhotoManager.addChangeCallback(call);
    PhotoManager.startChangeNotify().ignore();
  }

  @override
  void unwatch() {
    _calls
      ..forEach(PhotoManager.removeChangeCallback)
      ..clear();
    PhotoManager.stopChangeNotify().ignore();
  }
}

/// A small file in the app's own folder. It is only about this phone, so it is no setting and never leaves it.
class RollFile implements RollMemory {
  const RollFile();

  static Future<File> get _file async =>
      File(path.join((await getApplicationSupportDirectory()).path, 'camera_roll.json'));

  @override
  Future<Map<String, Object?>> read() async {
    final f = await _file;
    // Not to be read is no reason to take everything in again, so that is for `look` to stop at.
    return f.existsSync() ? object(jsonDecode(await f.readAsString())) : {};
  }

  @override
  Future<void> write(Map<String, Object?> now) async {
    final f = await _file;
    final next = File('${f.path}.new');
    await next.writeAsString(jsonEncode(now), flush: true);
    await next.rename(f.path);
  }
}
