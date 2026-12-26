import 'dart:async';
import 'dart:math';

import 'core_api.dart';
import 'fake/story.dart';
import 'fake/words.dart';

export 'fake/pictures.dart' show FakePicture;
export 'fake/story.dart' show Story;

part 'fake/ask.dart';
part 'fake/find.dart';
part 'fake/run.dart';

/// A core without Rust, a second device or a disk. It holds the story of the prototype, and commands change that story
/// the way the real core would.
///
/// Making one stops [Clock] at the story's own time, a Thursday morning.
class FakeCore implements CoreApi {
  /// An empty chat that begins with [start].
  FakeCore({CoreState? start}) : this.of(start == null ? Story.empty() : Story(start));

  FakeCore.of(this.story) {
    Clock.stop(Story.now);
    _count();
  }

  /// Everything the pictures show, seen from the phone. With `on: 'pc'` as the pictures that begin with PC show it.
  static FakeCore full({String on = phone}) => FakeCore.of(Story.full(on: on));

  /// The first day: nothing dropped, no other device.
  static FakeCore empty() => FakeCore.of(Story.empty());

  Story story;

  /// How long a command takes.
  Duration wait = const Duration(milliseconds: 200);

  /// Whether transfers, downloads and backups go on by themselves while somebody listens to [states].
  bool moves = true;

  /// For tests: commands work at once and nothing moves by itself, so no timer is left. [tick] moves things by hand.
  void still() {
    wait = Duration.zero;
    moves = false;
    _timer?.cancel();
    _timer = null;
  }

  /// For tests: what the next questions `hear` answer, the last one again and again.
  List<String> says = ['Call the dentist on Friday.'];

  static const _beat = Duration(milliseconds: 500);

  final _states = StreamController<CoreState>.broadcast();
  final _changed = StreamController<Set<String>>.broadcast();
  final _events = StreamController<CoreEvent>.broadcast();
  final _random = Random(7);
  Timer? _timer;
  int _listeners = 0;
  int _wrongCodes = 0;
  int _wrongPins = 0;
  DateTime? _pinNext;
  int _new = 0;
  List<String> _order = [];

  String get me => story.state.me.id;

  @override
  CoreState get now => story.state;

  @override
  Stream<CoreState> get states => Stream.multi((c) {
    c.add(now);
    final s = _states.stream.listen(c.add, onDone: c.close);
    _listeners++;
    if (moves) _timer ??= Timer.periodic(_beat, (_) => tick());
    c.onCancel = () {
      if (--_listeners == 0) {
        _timer?.cancel();
        _timer = null;
      }
      return s.cancel();
    };
  });

  @override
  Stream<Set<String>> get changed => _changed.stream;
  @override
  Stream<CoreEvent> get events => _events.stream;

  /// Raises an event, as another device or the core itself would.
  void raise(CoreEvent e) => _events.add(e);

  /// Puts the core into another state: `core.become((s) => s.copyWith(problem: 'gone'))`.
  void become(CoreState Function(CoreState s) change) => _tell(state: change(now));

  @override
  Uri file(String root, String name) => Uri(scheme: 'fake', host: '', pathSegments: [root, name]);

  @override
  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    // Not waited for: a widget test's clock stands still when it ends.
    for (final c in [_states, _changed, _events]) {
      unawaited(c.close());
    }
  }

  // ---- things ----

  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) async => _things(q, before, limit);

  Page _things(Query q, [String? before, int limit = 60]) {
    if (q.hidden && !now.lock.open) throw const AppFailure('locked');
    final down = q.sort != 'old' && q.sort != 'name';
    int byKey(Object a, Object b) =>
        a is String ? a.compareTo(b as String) : (a as num).compareTo(b as num);
    int order((Object, Thing) a, (Object, Thing) b) {
      final n = byKey(a.$1, b.$1);
      final m = n != 0 ? n : a.$2.id.compareTo(b.$2.id);
      return down ? -m : m;
    }

    Object key(Thing t) => switch (q.sort) {
      'size' => t.size,
      'name' => t.name.toLowerCase(),
      _ when q.removed => whole(t.f['removed']),
      _ => t.at.millisecondsSinceEpoch,
    };
    var all = [
      for (final t in story.things.values)
        if (_fits(t, q)) (key(t), t),
    ]..sort(order);
    if (before != null) {
      final cut = before.lastIndexOf('|');
      final (k, id) = (before.substring(0, cut), before.substring(cut + 1));
      final last = (q.sort == 'name' ? k as Object : int.parse(k), Thing(id: id, at: Story.now));
      all = all.where((x) => order(x, last) > 0).toList();
    }
    final page = all.take(limit).toList();
    return Page(
      things: [for (final (_, t) in page) _dress(t, short: true)],
      before: all.length > limit ? '${page.last.$1}|${page.last.$2.id}' : null,
    );
  }

  @override
  Future<Thing?> thing(String id) async {
    final t = story.things[id];
    if (t == null || t.kind.isEmpty) return null;
    if (t.yes('hidden') && !now.lock.open) throw const AppFailure('locked');
    return _dress(t);
  }

  bool _fits(Thing t, Query q) {
    final main = t.main;
    final to = t.f['to'];
    return t.kind.isNotEmpty &&
        t.yes('hidden') == q.hidden &&
        t.yes('removed') == q.removed &&
        (to == null || to == me || t.by == me) &&
        (q.kinds.isNotEmpty
            ? q.kinds.contains(t.kind)
            : q.clips || q.removed || t.kind != 'clip') &&
        (q.collection == null || t.yes('in/${q.collection}')) &&
        (q.tag == null || t.yes('tag/${q.tag}')) &&
        (q.fact == null || t.facts.any((x) => x.f == q.fact)) &&
        (!q.words || t.said.isNotEmpty || t.text('read').isNotEmpty) &&
        (q.from == null || t.by == q.from) &&
        (q.since == null || !t.at.isBefore(q.since!)) &&
        (q.until == null || t.at.isBefore(q.until!)) &&
        (q.pinned == null || t.pinned == q.pinned) &&
        (q.opened == null || t.yes('opened') == q.opened) &&
        (q.host == null || t.link?.host == q.host) &&
        (q.ext == null || main?.ext == q.ext);
  }

  double _part(String id, String device) => story.parts[id]?[device] ?? 1;

  /// Adds how many devices have it and how much of it is here. A list needs the start of long words only.
  Thing _dress(Thing t, {bool short = false}) {
    final ids = now.all.map((d) => d.id);
    return t.copyWith(
      here: _part(t.id, me),
      // The picture shows the folder on four devices, though only one has all of it.
      devices: t.id == 'studio' ? ids.length : ids.where((d) => _part(t.id, d) >= 1).length,
      f: !short || t.kind != 'note' && t.kind != 'link' && t.kind != 'text'
          ? null
          : {
              for (final e in t.f.entries)
                e.key: switch ((e.key, e.value)) {
                  ('read', final String s) when s.length > 300 => s.substring(0, 300),
                  ('text', final String s) when s.length > 4000 => s.substring(0, 4000),
                  (_, final v) => v,
                },
            },
    );
  }

  // ---- what goes out ----

  /// Counts again and tells everybody. [ids] are the things that changed.
  void _tell({Iterable<String> ids = const [], bool lists = false, CoreState? state}) {
    if (_states.isClosed) return;
    if (state != null) story.state = state;
    _count();
    _states.add(now);
    final all = {...ids, if (lists) listsChanged};
    if (all.isNotEmpty) _changed.add(all);
  }

  void _count() {
    final kinds = <String, int>{};
    var (hidden, removed) = (0, 0);
    Thing? clip;
    for (final t in story.things.values) {
      if (t.yes('hidden')) {
        hidden++;
      } else if (t.yes('removed')) {
        removed++;
      } else {
        kinds.update(t.kind, (n) => n + 1, ifAbsent: () => 1);
        if (t.kind == 'clip' && (clip == null || t.at.isAfter(clip.at))) clip = t;
      }
    }
    final all = kinds.entries.where((e) => e.key != 'clip').fold<int>(0, (n, e) => n + e.value);
    story.state = now.copyWith(
      counts: Counts(
        things: all - story.uncounted,
        kinds: kinds,
        collections: story.collections.values.where((c) => c['removed'] != true).length,
        reminders: _coming().length,
        removed: removed,
        hidden: hidden,
        versions: story.versions.length,
      ),
      clip: clip == null
          ? null
          : ClipNow(
              thing: clip.id,
              at: clip.at,
              by: clip.by,
              clip: clip.text('clip'),
              text: clip.words,
              colour: clip.f['colour'] as String?,
              problem: now.clip?.problem,
              order: _order.length,
            ),
    );
  }

  /// Moves everything on by [time]: transfers, downloads, a backup, a link that is being saved.
  void tick([Duration time = _beat]) {
    final s = now;
    if (s.paused && s.backup == null) return;
    final ids = <String>{};
    var changed = false;
    final transfers = [
      for (final t in s.transfers)
        if (t.state != TransferState.moving || s.paused)
          t
        else
          () {
            changed = true;
            final done = min(t.size, t.done + t.speed * time.inMilliseconds ~/ 1000);
            final to = t.to ?? me;
            if (!t.id.contains('/')) {
              final parts = story.parts.putIfAbsent(t.thing, () => {});
              parts[to] = t.size == 0 ? 1 : done / t.size;
            } else if (done == t.size) {
              _gotFile(t);
            }
            ids.add(t.thing);
            return done < t.size
                ? t.copyWith(done: done)
                : t.copyWith(done: done, speed: 0, state: TransferState.done);
          }(),
    ];
    final jobs = {
      for (final MapEntry(key: name, value: j) in s.jobs.entries)
        name: !j.getting
            ? j
            : () {
                changed = true;
                final here = min(j.size, j.here + max<int>(1, j.size ~/ 8));
                return j.copyWith(here: here, getting: here < j.size);
              }(),
    };
    var backup = s.backup;
    if (backup != null) {
      changed = true;
      backup = backup.done >= backup.of ? null : Steps(done: backup.done + 1, of: backup.of);
      if (backup == null) {
        story.backup = {
          ...story.backup,
          'at': Clock.now().millisecondsSinceEpoch,
          'fresh': 0,
          'problem': null,
        };
        raise(const BackedUp());
      }
    }
    for (final t in story.things.values.where((t) => t.saveState == 'saving').toList()) {
      changed = true;
      ids.add(t.id);
      _saveLink(t);
    }
    if (!changed) return;
    _tell(
      ids: ids,
      state: now.copyWith(transfers: transfers, jobs: jobs, backup: backup),
    );
  }

  void _gotFile(Transfer t) {
    final path = t.id.substring(t.id.indexOf('/') + 1);
    final folder = story.folders[t.thing];
    final old = folder?[path];
    if (folder != null && old != null) folder[path] = (old.$1, 1);
  }

  /// What the saver would have found behind a link.
  void _saveLink(Thing t) {
    final link = t.link!;
    final reel = t.kind == 'reel';
    final title = t.title.isNotEmpty ? t.title : 'Something from ${link.host}';
    story.things[t.id] = t.copyWith(
      f: {
        ...t.f,
        'title': title,
        'files': reel
            ? clipFiles('pasta.${t.id}', '$title.mp4', 18 * mb, 42)
            : [fileRef('house.${t.id}', 'page.jpg', 80 * kb, role: 'thumb', w: 800)],
      }..remove('save'),
    );
  }

  // ---- doing ----

  @override
  Future<String> drop(Drop d) async {
    if (d.isEmpty) throw const AppFailure('refused', why: 'empty');
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    return _drop(d);
  }

  @override
  Future<Map<String, Object?>> run(Command c) async {
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    return _run(c);
  }

  @override
  Future<Found> find(String text, {Query q = const Query(), int limit = 60}) async =>
      _find(text, q, limit);

  @override
  Future<Map<String, Object?>> ask(Ask a) async => _ask(a.name, a.args);
}
