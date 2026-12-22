import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../core/core_api.dart';
import '../core/log.dart';
import 'engine.dart';
import 'extractor.dart';
import 'ffmpeg.dart';
import 'models.dart';
import 'options.dart';
import 'resolver.dart';
import 'sign_ins.dart';
import 'updates.dart';

export 'models.dart' show LinkLook;
export 'sign_ins.dart' show Site, SiteCookie, SignIns, signInSites;
export 'updates.dart' show SaverUpdates, UpdateAnswer;

/// What can be read out of a video or sound that is here: how large, how long, and one picture of it as a file.
typedef Inside = ({int? w, int? h, int? ms, String? picture});

/// Saves what is behind links. The core asks with `SaveWanted`, the answer goes back as `Saved`.
class Saver {
  Saver({
    required this.core,
    required this.dir,
    required this.engine,
    required this.extractor,
    required this.signIns,
    required this.updates,
    this._inside,
    DateTime Function()? now,
    this.most = 2,
    this.pace = const Duration(milliseconds: 500),
    this.waits = const [
      Duration(minutes: 1),
      Duration(minutes: 5),
      Duration(minutes: 15),
      Duration(hours: 1),
    ],
    this.rest = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now,
       resolver = Resolver(
         engine: engine,
         extractor: extractor,
         signIns: signIns,
         ready: updates.start,
         now: now,
       );

  /// The saver of the running app. [folder] is the data folder. [inside] reads a saved file (see
  /// `VideoTools.inside`): it is asked when the site gives no picture or no size.
  factory Saver.app(CoreApi core, String folder, {Future<Inside> Function(String path)? inside}) {
    final dir = p.join(folder, 'saver');
    final engine = SaverEngine(dir: dir);
    final extractor = Extractor(dir: p.join(dir, 'python'), js: engine.js, ffmpeg: findFfmpeg());
    return Saver(
      core: core,
      dir: dir,
      engine: engine,
      extractor: extractor,
      signIns: SignIns(folder: folder, writePrivate: engine.private),
      updates: SaverUpdates(dir: dir, extractor: extractor),
      inside: inside,
    );
  }

  final CoreApi core;

  /// `saver` in the data folder.
  final String dir;
  final SaverEngine engine;
  final Extractor extractor;
  final SignIns signIns;
  final SaverUpdates updates;
  final Resolver resolver;
  final Future<Inside> Function(String path)? _inside;
  final DateTime Function() _now;

  /// How many links are saved at a time.
  final int most;

  /// Progress is told no more often than this.
  final Duration pace;

  /// When something that had no network, or no room, is tried again.
  final List<Duration> waits;

  /// Between two tries of a download that broke off.
  final Duration rest;

  final _jobs = <String, _Job>{};
  final _queue = Queue<_Job>();
  final _later = <String, ({Timer timer, String url, int tries})>{};
  final _helped = <String>{};
  final _subs = <StreamSubscription<Object?>>[];
  final _looks = <Timer>[];
  int _busy = 0;
  bool _closed = false;

  /// Listens to the core, goes on with what was not finished, and keeps yt-dlp new. Call it once, in the main
  /// window.
  Future<void> start() async {
    _subs
      ..add(
        core.events.listen((e) {
          if (e is SaveWanted) unawaited(save(e.thing, e.url));
        }),
      )
      ..add(core.changed.listen((ids) => unawaited(_changed(ids))));
    try {
      await engine.start();
    } on EngineFailure catch (e) {
      // Each link says so then. The rest of yfme goes on.
      Log.error('saver: the engine did not start', e);
    }
    // Python takes a moment. Nobody waits for it before a link comes.
    unawaited(updates.start().catchError((Object e) => Log.error('saver: not ready', e)));
    void newer([Timer? _]) => unawaited(updates.check(quiet: true));
    _looks
      ..add(Timer(const Duration(minutes: 1), newer))
      ..add(Timer.periodic(const Duration(hours: 6), newer));
    await _tidy();
    await _pickUp();
  }

  /// Saves what is behind [url] into the thing. Also what "Try again" does. Never throws: what went wrong stands in
  /// the thing.
  Future<void> save(String thing, String url) => _add(thing, url, quiet: false, tries: 0);

  Future<void> _add(String thing, String url, {required bool quiet, required int tries}) {
    final old = _jobs[thing];
    if (old != null) return old.over.future;
    if (_closed) return Future.value();
    _later.remove(thing)?.timer.cancel();
    final job = _Job(thing, url, quiet, tries);
    _jobs[thing] = job;
    _queue.add(job);
    _next();
    return job.over.future;
  }

  void _end(_Job job) {
    _jobs.remove(job.thing);
    job.over.complete();
  }

  void _next() {
    while (!_closed && _busy < most && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _busy++;
      unawaited(
        _run(job).whenComplete(() {
          _busy--;
          _end(job);
          _next();
        }),
      );
    }
  }

  /// Tries at once what waits for the network or for room. For when the device is online again.
  void tryAgain() {
    for (final e in _later.entries.toList()) {
      e.value.timer.cancel();
      _later.remove(e.key);
      unawaited(_add(e.key, e.value.url, quiet: false, tries: e.value.tries));
    }
  }

  Future<void> _run(_Job job) async {
    try {
      await _tell(job, 0, first: true);
      await _save(job);
    } on _Stopped {
      // The thing is gone, or yfme closes. Then it goes on the next time.
      if (job.gone) await _clear(job.thing);
    } on Object catch (e) {
      final f = e is AppFailure ? e : const AppFailure('cannot_save');
      if (e is! AppFailure) Log.error('saver: a link could not be saved', e);
      await _failed(job, f.code);
    }
  }

  Future<void> _failed(_Job job, String code) async {
    if (job.stopped) return;
    Log.info('saver: not saved, $code');
    if (job.quiet) return;
    await _answer(job, {'state': 'failed', 'code': code});
    if (const {'no_link', 'disk_full'}.contains(code) && job.tries < 24) {
      final wait = waits[min(job.tries, waits.length - 1)];
      _later[job.thing] = (
        timer: Timer(wait, () {
          _later.remove(job.thing);
          unawaited(_add(job.thing, job.url, quiet: false, tries: job.tries + 1));
        }),
        url: job.url,
        tries: job.tries + 1,
      );
    }
  }

  Map<String, Object?> get _settings => core.now.settings;

  Future<Post> _find(_Job job, {bool fresh = false}) => resolver.find(
    job.url,
    most: linesOf(_settings['video_size']),
    soundOnly: yes(_settings['sound_only']),
    fresh: fresh,
  );

  Future<void> _save(_Job job) async {
    final post = await _find(job);
    if (job.stopped) throw const _Stopped();
    if (post.isPage) return _page(job, post);
    final films = post.items.any((i) => i.kind == MediaKind.video);
    if (films && _settings['save_video'] == false) {
      // "Save the real video" is off: the picture and the words are kept.
      final folder = _folder(job);
      final files = <Map<String, Object?>>[];
      final small = await _small(job, post.pictures, const {}, folder, 'about');
      if (small != null) files.add({'role': 'thumb', 'path': small, 'name': p.basename(small)});
      return _done(job, {..._about(post), 'kind': 'link', 'files': files});
    }
    await _items(job, post, post.items);
  }

  /// Not a video: the core reads the page.
  Future<void> _page(_Job job, Post post) async {
    try {
      await core.run(SavePage(job.thing, job.url));
    } on AppFailure catch (e) {
      // Nothing to read on it, but a film or a sound: then that is what it is about.
      if (e.code == 'cannot_save' && post.spare.isNotEmpty) {
        return _items(job, post, post.spare);
      }
      rethrow;
    }
    await _clear(job.thing);
  }

  Map<String, Object?> _about(Post post) => {
    'title': post.title,
    if (_settings['save_captions'] != false) 'caption': post.caption,
    'creator': post.creator,
    'sound': post.sound,
    'posted': post.posted,
    'canonical': post.url,
  };

  Future<void> _items(_Job job, Post post, List<Item> items) async {
    final folder = _folder(job);
    final files = <Map<String, Object?>>[];
    var now = items;
    for (var i = 0; i < items.length; i++) {
      final got = await _item(
        job,
        now,
        i,
        folder,
        _name(post, i, items.length),
        (fresh) => now = fresh,
      );
      final item = now[i];
      final path = got.path;
      final name = p.basename(path);
      var (w, h, ms) = (item.get.w, item.get.h, item.length?.inMilliseconds);
      String? small;
      if (item.kind != MediaKind.photo && item.kind != MediaKind.file) {
        small = await _small(job, item.pictures, item.headers, p.dirname(path), 'small');
        if (_inside != null &&
            (small == null || ms == null || item.kind == MediaKind.video && w == null)) {
          final inside = await _look(path);
          w ??= inside.w;
          h ??= inside.h;
          ms ??= inside.ms;
          if (small == null) {
            small = inside.picture;
          } else if (inside.picture != null) {
            await _delete(File(inside.picture!));
          }
        }
      }
      files.add({'role': 'main', 'path': path, 'name': name, 'w': ?w, 'h': ?h, 'ms': ?ms});
      // A small picture belongs to the file whose name it has.
      if (small != null) files.add({'role': 'thumb', 'path': small, 'name': name});
      if (got.sound != null) {
        files.add({'role': 'sound', 'path': got.sound, 'name': p.basename(got.sound!), 'ms': ?ms});
      }
    }
    if (job.stopped) throw const _Stopped();
    final kind = post.isPage ? items.first.kind.name : post.kind;
    await _done(job, {..._about(post), 'kind': kind, 'files': files});
  }

  Future<Inside> _look(String path) async {
    try {
      return await _inside!(path);
    } on Object catch (e) {
      Log.error('saver: could not look into a file', e);
      return (w: null, h: null, ms: null, picture: null);
    }
  }

  String _name(Post post, int i, int of) {
    final own = post.items.length == of && i < of ? post.items[i].name : '';
    final base = [own, post.title, post.creator, hostOf(post.url)].firstWhere((s) => s.isNotEmpty);
    return of == 1 ? base : '${clean(base, 80)} ${i + 1}';
  }

  /// Downloads one file. A link that ran out is asked for again, a line that broke is tried again, and what was
  /// there already stays.
  Future<Fetched> _item(
    _Job job,
    List<Item> items,
    int i,
    String folder,
    String title,
    void Function(List<Item>) renewed,
  ) async {
    var all = items;
    var (asked, broke) = (0, 0);
    while (true) {
      final item = all[i];
      final id = '${job.thing}-$i-${_plain(item.get.key)}';
      final own = Directory(p.join(folder, '$i-${_plain(item.get.key)}'));
      final mark = File(p.join(own.path, '.done'));
      if (mark.existsSync()) {
        final j = object(jsonDecode(await mark.readAsString()));
        final (path, sound) = (str(j['path']), j['sound'] as String?);
        if (File(path).existsSync() && (sound == null || File(sound).existsSync())) {
          return (path: path, sound: sound);
        }
      }
      void step(int done, int total) {
        final part = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;
        unawaited(_tell(job, (i + part) / all.length));
      }

      try {
        // yt-dlp keeps its halves in here; the engine has a place of its own for them.
        if (item.get.format == null) await _delete(own);
        await own.create(recursive: true);
        final got = await _fetch(job, id, item.get, own.path, title, step);
        if (job.stopped) throw const _Stopped();
        final path = item.kind == MediaKind.photo ? await _rightEnding(got.path) : got.path;
        if (path == null) throw const EngineFailure('http');
        await mark.writeAsString(jsonEncode({'path': path, 'sound': got.sound}));
        return (path: path, sound: got.sound);
      } on EngineFailure catch (e) {
        if (job.stopped || e.kind == 'stopped') throw const _Stopped();
        Log.info('saver: a download stopped: ${e.kind}');
        switch (e.kind) {
          case 'expired' when asked < 2:
            asked++;
            final post = await _find(job, fresh: true);
            final fresh = post.items.isEmpty ? post.spare : post.items;
            if (fresh.length != all.length) throw const AppFailure('cannot_save');
            renewed(all = fresh);
          case 'network' || 'http' when broke < 3:
            broke++;
            await Future.any([Future<void>.delayed(rest * broke), job.stop.future]);
            if (job.stopped) throw const _Stopped();
          case 'network':
            throw const AppFailure('no_link');
          case 'disk':
            throw const AppFailure('disk_full');
          default:
            throw const AppFailure('cannot_save');
        }
      } on FileSystemException catch (e) {
        throw AppFailure(_full(e) ? 'disk_full' : 'cannot_save');
      }
    }
  }

  static bool _full(FileSystemException e) =>
      const {28, 122, 112, 39}.contains(e.osError?.errorCode ?? 0);

  Future<Fetched> _fetch(
    _Job job,
    String id,
    Pick pick,
    String folder,
    String title,
    void Function(int, int) step,
  ) async {
    if (job.stopped) throw const _Stopped();
    if (pick.format == null) {
      job.stopIt = () => engine.stop(id, forget: job.gone);
      return engine.fetch(id, pick, folder: folder, name: title, onStep: step);
    }
    job.stopIt = () => extractor.stop(id);
    try {
      final path = await extractor.download(
        id,
        url: pick.page,
        format: pick.format!,
        folder: folder,
        name: await engine.safeName(title),
        cookies: signIns.cookieFile,
        browser: signIns.browser,
        onStep: step,
      );
      if (!File(path).existsSync()) throw const EngineFailure('failed');
      return (path: path, sound: null);
    } on ExtractorFailure catch (e) {
      throw switch (e.code) {
        'login' => const AppFailure('needs_sign_in'),
        'network' || 'timeout' || 'offline' => const EngineFailure('network'),
        'cancelled' => const EngineFailure('stopped'),
        _ => const EngineFailure('failed'),
      };
    }
  }

  /// The small picture from the site: the first address that gives one.
  Future<String?> _small(
    _Job job,
    List<String> from,
    Map<String, String> headers,
    String folder,
    String name,
  ) async {
    for (final (n, url) in from.indexed) {
      if (job.stopped) throw const _Stopped();
      final id = '${job.thing}-$name$n';
      job.stopIt = () => engine.stop(id, forget: true);
      try {
        final got = await engine.fetch(
          id,
          Pick(
            key: name,
            parts: [Part(kind: PartKind.http, url: url, ext: extOf(url, 'jpg'), headers: headers)],
            ext: extOf(url, 'jpg'),
          ),
          folder: folder,
          name: name,
        );
        final path = await _rightEnding(got.path);
        if (path != null) return path;
      } on EngineFailure catch (e) {
        Log.info('saver: no small picture: ${e.kind}');
        if (e.kind == 'disk') throw const AppFailure('disk_full');
      }
    }
    return null;
  }

  /// Gives a picture the ending of what it really is. Null, and the file is gone, when it is no picture.
  static Future<String?> _rightEnding(String path) async {
    final f = File(path);
    final r = await f.open();
    final List<int> b;
    try {
      b = await r.read(16);
    } finally {
      await r.close();
    }
    bool at(int i, List<int> x) =>
        b.length >= i + x.length &&
        [for (var k = 0; k < x.length; k++) b[i + k] == x[k]].every((v) => v);
    final ext = at(0, [0xff, 0xd8, 0xff])
        ? 'jpg'
        : at(0, [0x89, 0x50, 0x4e, 0x47])
        ? 'png'
        : at(0, 'GIF8'.codeUnits)
        ? 'gif'
        : at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)
        ? 'webp'
        : at(4, 'ftypavi'.codeUnits)
        ? 'avif'
        : at(4, 'ftyphei'.codeUnits) || at(4, 'ftypmif'.codeUnits)
        ? 'heic'
        : at(0, 'BM'.codeUnits)
        ? 'bmp'
        : null;
    if (ext == null) {
      await f.delete();
      return null;
    }
    final to = p.setExtension(path, '.$ext');
    return to == path ? path : (await f.rename(to)).path;
  }

  // ---- telling the core ----

  Future<void> _tell(_Job job, double part, {bool first = false}) async {
    if (job.quiet || job.stopped || job.telling != null) return;
    final now = _now();
    final (last, was) = (job.told, job.part);
    if (!first && last != null && now.difference(last).abs() < pace) return;
    // Every step is written into the chat's log on all devices, so small ones are left out.
    if (!first && (part - was).abs() < 0.02) return;
    job.told = now;
    job.part = part;
    job.telling = _put(job, {
      'state': 'saving',
      'part': (part * 100).round() / 100,
    }).whenComplete(() => job.telling = null);
    await job.telling;
  }

  Future<void> _done(_Job job, Map<String, Object?> result) async {
    await _answer(job, {'state': 'done', ...result});
    if (job.problem != null) {
      await _failed(job, job.problem!);
      return;
    }
    await _clear(job.thing);
  }

  Future<void> _answer(_Job job, Map<String, Object?> result) async {
    await job.telling;
    if (!job.stopped) await _put(job, result);
  }

  Future<void> _put(_Job job, Map<String, Object?> result) async {
    job.problem = null;
    try {
      await core.run(Saved(job.thing, result));
    } on AppFailure catch (e) {
      if (e.code == 'not_found') {
        await _stop(job, gone: true);
      } else {
        Log.warn('saver: the core did not take it: ${e.code}');
        job.problem = e.code == 'disk_full' ? 'disk_full' : 'cannot_save';
      }
    }
  }

  Future<void> _stop(_Job job, {required bool gone}) async {
    if (job.stopped) return;
    job.gone = gone;
    job.stop.complete();
    try {
      await job.stopIt?.call();
    } on Object catch (e) {
      Log.error('saver: could not stop a download', e);
    }
    if (gone) await _clear(job.thing);
  }

  // ---- what others do ----

  Future<void> _changed(Set<String> ids) async {
    // The first sync brings a whole chat. Nothing in it is new.
    if (_closed || ids.length > 200) return;
    for (final id in ids) {
      if (id == listsChanged) continue;
      final job = _jobs[id];
      if (job == null && !_later.containsKey(id) && !_computer(core.now.me.kind)) continue;
      final Thing? t;
      try {
        t = await core.thing(id);
      } on AppFailure {
        continue;
      }
      if (t == null || t.yes('removed')) {
        _later.remove(id)?.timer.cancel();
        if (job != null) {
          await _stop(job, gone: true);
          if (_queue.remove(job)) _end(job);
        }
        continue;
      }
      if (job == null) _help(t);
    }
  }

  static bool _computer(DeviceKind k) =>
      const {DeviceKind.windows, DeviceKind.macos, DeviceKind.linux}.contains(k);

  /// A phone could not save it. A computer may: it can have a sign-in, or a newer yt-dlp. One computer tries, once.
  void _help(Thing t) {
    final now = core.now;
    final by = now.device(t.by);
    final url = t.link?.url ?? '';
    if (t.saveState != 'failed' || url.isEmpty || by == null || by.id == now.me.id) return;
    if (_computer(by.kind) || !_computer(now.me.kind)) return;
    final others = now.devices.where((d) => _computer(d.kind) && d.way != LinkWay.none);
    if (others.any((d) => d.id.compareTo(now.me.id) < 0)) return;
    if (_helped.add(t.id)) unawaited(_add(t.id, url, quiet: true, tries: 0));
  }

  /// What this device had not finished when yfme was closed, or could not do without a network.
  Future<void> _pickUp() async {
    final me = core.now.me.id;
    final since = _now().subtract(const Duration(days: 14));
    String? before;
    try {
      for (var page = 0; page < 5; page++) {
        final list = await core.things(
          Query(kinds: const {'reel', 'link', 'video', 'sound', 'photo'}, from: me, since: since),
          before: before,
        );
        for (final t in list.things) {
          final open =
              const {'wait', 'saving'}.contains(t.saveState) ||
              t.saveState == 'failed' && const {'no_link', 'disk_full'}.contains(t.saveCode);
          final url = t.link?.url ?? '';
          if (t.by == me && open && url.isNotEmpty) unawaited(save(t.id, url));
        }
        before = list.before;
        if (before == null) return;
      }
    } on AppFailure catch (e) {
      Log.warn('saver: could not look for unfinished links: ${e.code}');
    }
  }

  // ---- looking first ----

  /// A look at a link before anything is saved. Gives what is known in the end.
  Future<LinkLook> look(String url) => looks(url).last;

  /// The same, quick answer first: title and picture as soon as the page is there, size and kind when yt-dlp is done.
  Stream<LinkLook> looks(String url) {
    late final StreamController<LinkLook> out;
    out = StreamController<LinkLook>(
      onListen: () async {
        var last = LinkLook(url: url, site: hostOf(url));
        void add(LinkLook l) {
          last = l;
          if (!out.isClosed) out.add(l);
        }

        AppFailure? problem;
        try {
          final post = await resolver.find(
            url,
            most: linesOf(_settings['video_size']),
            soundOnly: yes(_settings['sound_only']),
            early: add,
          );
          add(LinkLook.of(post));
        } on AppFailure catch (e) {
          problem = e;
        } on Object catch (e) {
          Log.error('saver: could not look at a link', e);
          problem = const AppFailure('cannot_save');
        }
        if (problem != null) {
          add(
            LinkLook(
              url: last.url,
              kind: last.kind,
              title: last.title,
              site: last.site,
              picture: last.picture,
              sure: true,
              problem: problem,
            ),
          );
        }
        await out.close();
      },
    );
    return out.stream;
  }

  /// Which sites a browser on this computer is signed in to: ids of [Site]. Throws `not_found` when that browser is
  /// not here or cannot be read.
  Future<Set<String>> signedInWith(String browser) async {
    try {
      await updates.start();
      return await extractor.signed(browser, SignIns.question);
    } on ExtractorFailure {
      throw const AppFailure('not_found');
    }
  }

  // ---- folders ----

  String _folder(_Job job) => p.join(dir, 'done', _plain(job.thing));

  static String _plain(String s) {
    final t = s.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
    return t.length <= 80 ? t : '${t.substring(0, 60)}_${t.hashCode.toUnsigned(32)}';
  }

  Future<void> _clear(String thing) async {
    await _delete(Directory(p.join(dir, 'done', _plain(thing))));
    final jobs = Directory(p.join(dir, 'jobs'));
    if (!jobs.existsSync()) return;
    await for (final d in jobs.list()) {
      if (p.basename(d.path).startsWith('$thing-')) await _delete(d);
    }
  }

  /// Half of something that nobody asked for in two weeks goes.
  Future<void> _tidy() async {
    final old = _now().subtract(const Duration(days: 14));
    for (final name in const ['done', 'jobs']) {
      final d = Directory(p.join(dir, name));
      if (!d.existsSync()) continue;
      await for (final x in d.list()) {
        if ((await x.stat()).modified.isBefore(old)) await _delete(x);
      }
    }
  }

  static Future<void> _delete(FileSystemEntity x) async {
    try {
      if (x.existsSync()) await x.delete(recursive: true);
    } on FileSystemException catch (e) {
      Log.error('saver: could not tidy up', e);
    }
  }

  /// Stops everything. What is half done goes on after the next [start].
  Future<void> dispose() async {
    _closed = true;
    for (final t in _looks) {
      t.cancel();
    }
    for (final l in _later.values) {
      l.timer.cancel();
    }
    _later.clear();
    for (final s in _subs) {
      await s.cancel();
    }
    while (_queue.isNotEmpty) {
      _end(_queue.removeFirst());
    }
    final jobs = _jobs.values.toList();
    for (final j in jobs) {
      await _stop(j, gone: false);
    }
    await extractor.dispose();
    await Future.wait([for (final j in jobs) j.over.future])
        .timeout(const Duration(seconds: 5), onTimeout: () => const []);
    await resolver.dispose();
    await signIns.dispose();
    await engine.dispose();
  }
}

class _Job {
  _Job(this.thing, this.url, this.quiet, this.tries);
  final String thing;
  final String url;

  /// Helping another device: only a success is told.
  final bool quiet;
  final int tries;
  final over = Completer<void>();
  final stop = Completer<void>();
  bool gone = false;
  bool get stopped => stop.isCompleted;
  Future<void> Function()? stopIt;
  Future<void>? telling;
  DateTime? told;
  double part = 0;
  String? problem;
}

class _Stopped implements Exception {
  const _Stopped();
}
