import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core/json.dart';
import '../core/log.dart';
import 'extractor.dart';

/// Gets something from the web, but no more than [most] bytes.
typedef GetBytes = Future<List<int>> Function(Uri from, int most);

enum UpdateAnswer {
  /// The one here is the newest.
  newest,
  updated,

  /// It is unpacked, and starts the next time yfme does: something is being saved now.
  later,

  /// The package index cannot be reached now.
  offline,

  /// The new one was refused or does not start. The one before goes on.
  refused,
}

/// Keeps yt-dlp new, because sites change all the time. A newer one is used only when its hash is the one that the
/// package index gives, and only when it starts.
class SaverUpdates {
  SaverUpdates({
    required this.dir,
    required this.extractor,
    GetBytes? get,
    DateTime Function()? now,
  }) : _get = get ?? getBytes,
       _now = now ?? DateTime.now {
    _read();
  }

  /// `saver` in the data folder. Each version has a folder of its own in it.
  final String dir;
  final Extractor extractor;
  final GetBytes _get;
  final DateTime Function() _now;

  static const _index = 'https://pypi.org/pypi';
  static const every = Duration(days: 7);

  String? _version;
  int _tries = 0;
  Set<String> _refused = {};
  Future<UpdateAnswer>? _running;

  /// When it was last looked for a newer one.
  DateTime? checked;

  /// When the one in use came. Null for the one in the app.
  DateTime? updated;

  /// Which yt-dlp runs. Empty until the extractor started.
  String get version => extractor.version;

  File get _file => File(p.join(dir, 'version.json'));
  String _folder(String version) => p.join(dir, version);

  void _read() {
    try {
      final j = object(jsonDecode(_file.readAsStringSync()));
      final v = str(j['version']);
      _version = _safe(v) ? v : null;
      _tries = whole(j['tries']);
      _refused = listOf(j['refused'], str).toSet();
      checked = momentOr(j['checked']);
      updated = momentOr(j['updated']);
    } on Object {
      // Not there yet, or broken: the one in the app is always good.
    }
  }

  Future<void> _write() async {
    final tmp = File('${_file.path}.new');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(
      jsonEncode({
        'version': _version,
        'tries': _tries,
        'refused': _refused.toList(),
        'checked': checked?.millisecondsSinceEpoch,
        'updated': updated?.millisecondsSinceEpoch,
      }),
      flush: true,
    );
    await tmp.rename(_file.path);
  }

  /// Starts the extractor with the newest one here. One that took the whole app down twice is not tried again.
  Future<void> start() => _started ??= _start();
  Future<void>? _started;

  Future<void> _start() async {
    final v = _version;
    String? folder;
    if (v != null) {
      if (_tries >= 2 || !Directory(_folder(v)).existsSync()) {
        await _giveUp(v);
      } else {
        folder = _folder(v);
        _tries++;
        await _write();
      }
    }
    await extractor.start(newer: folder);
    if (folder == null) return;
    if (yes(extractor.info['newer'])) {
      _tries = 0;
      await _write();
    } else {
      Log.warn('saver: the newer yt-dlp did not start');
      await _giveUp(v!);
    }
  }

  Future<void> _giveUp(String v) async {
    _refused.add(v);
    _version = null;
    _tries = 0;
    updated = null;
    await _write();
    await _remove(_folder(v));
  }

  /// Looks for a newer one. [quiet] is the weekly look: it does nothing before a week is over, and does not try
  /// again what did not start before.
  Future<UpdateAnswer> check({bool quiet = false}) {
    final last = checked;
    final now = _now();
    // A clock that was set back must not stop it for years.
    if (quiet && last != null && !last.isAfter(now) && now.difference(last) < every) {
      return Future.value(UpdateAnswer.newest);
    }
    return _running ??= _check(quiet).whenComplete(() => _running = null);
  }

  Future<UpdateAnswer> _check(bool quiet) async {
    try {
      await start();
      final about = object(
        jsonDecode(utf8.decode(await _get(Uri.parse('$_index/yt-dlp/json'), 20 << 20))),
      );
      final v = str(object(about['info'])['version']);
      final known = v == _version || !_newer(v, version) || (quiet && _refused.contains(v));
      if (known || !_safe(v)) {
        checked = _now();
        await _write();
        return UpdateAnswer.newest;
      }
      return await _take(v, about);
    } on _NotRight catch (e) {
      Log.warn('saver: an update was refused: ${e.why}');
      return UpdateAnswer.refused;
    } on ExtractorFailure catch (e) {
      Log.warn('saver: an update did not work: ${e.code}');
      return UpdateAnswer.refused;
    } on Object catch (e) {
      Log.error('saver: could not look for an update', e);
      return UpdateAnswer.offline;
    } finally {
      await _remove(p.join(dir, 'new'));
    }
  }

  Future<UpdateAnswer> _take(String v, Map<String, Object?> about) async {
    final wheels = [_wheel(about, 'yt_dlp-$v-')];
    // The scripts that solve YouTube's puzzles belong to one version of yt-dlp.
    final want = listOf(object(about['info'])['requires_dist'], str)
        .map(RegExp(r'^yt-dlp-ejs==([0-9][0-9.]*)\s*;.*extra == "default"').firstMatch)
        .nonNulls
        .firstOrNull
        ?.group(1);
    if (want != null) {
      final more = await _get(Uri.parse('$_index/yt-dlp-ejs/$want/json'), 5 << 20);
      wheels.add(_wheel(object(jsonDecode(utf8.decode(more))), 'yt_dlp_ejs-$want-'));
    }
    final to = Directory(p.join(dir, 'new'));
    await to.create(recursive: true);
    final files = <({String path, String sha256})>[];
    for (final (n, w) in wheels.indexed) {
      final f = File(p.join(to.path, '$n.whl'));
      await f.writeAsBytes(await _get(w.url, 50 << 20), flush: true);
      files.add((path: f.path, sha256: w.sha256));
    }
    await extractor.unpack(files, _folder(v));
    final before = _version;
    var answer = UpdateAnswer.updated;
    try {
      await extractor.use(_folder(v));
    } on ExtractorFailure catch (e) {
      if (e.code != 'busy') {
        _refused.add(v);
        checked = _now();
        await _write();
        await _remove(_folder(v));
        rethrow;
      }
      answer = UpdateAnswer.later;
    }
    _version = v;
    _tries = 0;
    _refused.remove(v);
    checked = updated = _now();
    await _write();
    if (before != null && answer == UpdateAnswer.updated) await _remove(_folder(before));
    return answer;
  }

  ({Uri url, String sha256}) _wheel(Map<String, Object?> about, String name) {
    for (final u in listOf(about['urls'], object)) {
      final file = str(u['filename']);
      if (u['packagetype'] != 'bdist_wheel' || yes(u['yanked'])) continue;
      if (!file.startsWith(name) || !file.endsWith('-none-any.whl')) continue;
      final url = Uri.tryParse(str(u['url']));
      final sum = str(object(u['digests'])['sha256']);
      if (url == null || url.scheme != 'https' || url.host != 'files.pythonhosted.org') continue;
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sum)) continue;
      return (url: url, sha256: sum);
    }
    throw const _NotRight('no wheel with a hash');
  }

  static Future<void> _remove(String folder) async {
    final d = Directory(folder);
    try {
      if (d.existsSync()) await d.delete(recursive: true);
    } on FileSystemException catch (e) {
      Log.error('saver: could not tidy up', e);
    }
  }

  /// It becomes the name of a folder.
  static bool _safe(String v) => RegExp(r'^[0-9]+(\.[0-9]+)*$').hasMatch(v);

  static bool _newer(String a, String b) {
    if (!_safe(a)) return false;
    if (!_safe(b)) return true;
    final (x, y) = (a.split('.').map(int.parse).toList(), b.split('.').map(int.parse).toList());
    for (var i = 0; i < x.length || i < y.length; i++) {
      final (m, n) = (i < x.length ? x[i] : 0, i < y.length ? y[i] : 0);
      if (m != n) return m > n;
    }
    return false;
  }
}

class _NotRight implements Exception {
  const _NotRight(this.why);
  final String why;
}

/// The plain way to get something. Refuses while yfme is told to stay offline.
Future<List<int>> getBytes(Uri from, int most) async {
  if (Platform.environment['YFME_OFFLINE'] == '1') throw const SocketException('offline');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final answer = await (await client.getUrl(from)).close().timeout(const Duration(seconds: 30));
    if (answer.statusCode != 200) throw HttpException('HTTP ${answer.statusCode}');
    final out = BytesBuilder(copy: false);
    await for (final b in answer.timeout(const Duration(seconds: 30))) {
      out.add(b);
      if (out.length > most) throw const HttpException('too large');
    }
    return out.takeBytes();
  } finally {
    client.close(force: true);
  }
}
