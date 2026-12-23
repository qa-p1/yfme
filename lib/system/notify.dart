import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'bell.dart';
import 'phone_extras.dart' show PhoneChannel, PhonePlace;
import 'places.dart' show Spot;

export 'bell.dart' show Answered, Bell, BellAnswer, BellRight, Ring;

/// Where this device goes, for reminders at a place. Never asks for the permission: the page Remind does that.
abstract interface class Whereabouts {
  /// Null when yfme may not know.
  Future<Spot?> now();
  Stream<Spot> moves();
}

/// Places that the phone watches by itself, also while yfme sleeps.
abstract interface class Fences {
  /// All of them each time. False when the phone does not do it.
  Future<bool> watch(List<Map<String, Object?>> places);

  /// Came to one, or left it.
  Stream<Crossed> get crossed;
}

/// Came to a place, or left it. With `rang` the phone has shown the reminder itself.
typedef Crossed = ({String thing, bool inside, bool rang});

class PhoneFences implements Fences {
  PhoneFences([PhoneChannel? phone]) : _phone = phone ?? PhoneChannel();
  final PhoneChannel _phone;

  @override
  Future<bool> watch(List<Map<String, Object?>> places) => _phone.places(places);

  @override
  Stream<Crossed> get crossed => !_phone.can
      ? const Stream.empty()
      : _phone.says
            .where((s) => s is PhonePlace)
            .cast<PhonePlace>()
            .map((p) => (thing: p.thing, inside: p.inside, rang: p.rang));
}

class SystemWhereabouts implements Whereabouts {
  const SystemWhereabouts();

  static bool get _phone => Platform.isAndroid || Platform.isIOS;

  static Future<bool> _may() async =>
      _phone &&
      const {
        LocationPermission.always,
        LocationPermission.whileInUse,
      }.contains(await Geolocator.checkPermission());

  /// A hundred metres are close enough, and cost little battery.
  static LocationSettings get _how => Platform.isAndroid
      ? AndroidSettings(
          forceLocationManager: true,
          accuracy: LocationAccuracy.medium,
          distanceFilter: 60,
          intervalDuration: const Duration(minutes: 2),
        )
      : AppleSettings(
          accuracy: LocationAccuracy.medium,
          distanceFilter: 60,
          pauseLocationUpdatesAutomatically: true,
        );

  static Spot _spot(Position p) => (lat: p.latitude, lon: p.longitude);

  @override
  Future<Spot?> now() async {
    try {
      if (!await _may()) return null;
      return _spot(
        await Geolocator.getCurrentPosition(locationSettings: _how)
            .timeout(const Duration(seconds: 15)),
      );
    } on Object catch (e) {
      Log.info('notify: no position: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Stream<Spot> moves() async* {
    if (!await _may()) return;
    yield* Geolocator.getPositionStream(locationSettings: _how)
        .map(_spot)
        .handleError((Object e) => Log.info('notify: no positions: ${e.runtimeType}'));
  }
}

/// What rang already and where this device was, so that a new start neither rings twice nor forgets one.
abstract interface class NotifyMemory {
  Future<Map<String, Object?>> read();
  Future<void> write(Map<String, Object?> all);
}

/// A small file beside the chat. It holds ids and times, no words.
class FileMemory implements NotifyMemory {
  FileMemory(this.path);
  final String path;
  Future<void> _last = Future.value();

  @override
  Future<Map<String, Object?>> read() async {
    try {
      final f = File(path);
      return f.existsSync() ? object(jsonDecode(await f.readAsString())) : {};
    } on Object catch (e) {
      Log.error('notify: what rang is not known', e);
      return {};
    }
  }

  @override
  Future<void> write(Map<String, Object?> all) =>
      // One after the other: two at once would take the half file from each other.
      _last = _last.catchError((_) {}).then((_) => _write(all));

  Future<void> _write(Map<String, Object?> all) async {
    final half = File('$path.new');
    await half.writeAsString(jsonEncode(all), flush: true);
    await half.rename(path);
  }
}

/// Null in small windows and where nothing can ring.
final notifyProvider = Provider<Notify?>((ref) => null);

/// What the system lets yfme do, for Remember and Remind. Read it again with `ref.invalidate` after asking.
final bellRightProvider = FutureProvider<BellRight>(
  (ref) async => await ref.watch(notifyProvider)?.bell.right() ?? BellRight.exact,
);

/// Lets reminders ring: at their time, at their place, and when somebody sits down here. The core says what this device has
/// to ring by itself; other devices ring a minute later, and not at all when it was answered meanwhile.
class Notify {
  Notify(
    this._core,
    this.bell,
    this._memory, {
    this._where = const SystemWhereabouts(),
    Fences? fences,
    this.onOpen,
    this.together = const Duration(seconds: 1),
  }) : _fences = fences ?? PhoneFences();

  final CoreApi _core;
  final Bell bell;
  final NotifyMemory _memory;
  final Whereabouts _where;
  final Fences _fences;

  /// A notification was tapped.
  void Function(String thing)? onOpen;

  /// Things change in bunches.
  final Duration together;

  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<Spot>? _moves;
  Timer? _soon;
  Timer? _next;
  Timer? _hourly;
  bool _over = false;

  /// What was handed to the system or shown, by the notification's id: when it was to ring.
  Map<String, Object?> _given = {};

  /// For each reminder at a place, whether this device was inside.
  Map<String, Object?> _inside = {};

  /// Only for systems that do not tell.
  final _shown = <int, String>{};
  List<({String thing, Place place, String title})> _places = const [];
  List<({String thing, String title})> _here = const [];

  /// The same reminder at the same time is the same notification, after a new start too.
  static int idOf(String thing, Object when) {
    var h = 0x811c9dc5;
    for (final c in '$thing/$when'.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h & 0x7fffffff;
  }

  Future<void> _load() async {
    final kept = await _memory.read();
    _given = {...object(kept['given'])};
    _inside = {...object(kept['inside'])};
  }

  /// One look, for the moment that a phone gives now and then: plans what is new, and looks where it is.
  Future<void> once() async {
    await _load();
    await plan();
    if (_places.isEmpty) return;
    final here = await _where.now();
    if (here != null) await at(here);
  }

  /// An answer that came while yfme did not run.
  Future<void> answerOnce(Answered a) async {
    await _load();
    await answer(a.what, a.thing, a.at);
  }

  Future<void> start() async {
    await _load();
    _subs
      ..add(bell.answers.listen((a) => answer(a.what, a.thing, a.at).ignore()))
      ..add(_core.changed.listen((_) => again()))
      ..add(
        _core.events.listen((e) {
          if (e is DoneElsewhere) quiet(e.thing).ignore();
          if (e is SatDown) satDown().ignore();
        }),
      );
    _subs.add(
      _fences.crossed.listen((c) => crossed(c.thing, inside: c.inside, rang: c.rang).ignore()),
    );
    // Who rings first depends on which device is in use, and nobody tells when that changes.
    _hourly = Timer.periodic(const Duration(hours: 1), (_) => again());
    await plan();
  }

  void again() {
    if (_over || (_soon?.isActive ?? false)) return;
    _soon = Timer(together, () => plan().ignore());
  }

  Future<void>? _busy;

  /// Reads what is to ring and brings the system in line with it. One at a time.
  Future<void> plan() async {
    while (_busy != null) {
      await _busy;
    }
    if (_over) return;
    final done = Completer<void>();
    _busy = done.future;
    try {
      await _plan();
    } on Object catch (e) {
      Log.error('notify: the plan', e);
    } finally {
      _busy = null;
      done.complete();
    }
  }

  Future<void> _plan() async {
    if (!_core.now.setUp) return;
    final all = await _core.ask(const Ask('plan'));
    final now = Clock.now();
    final want = <int, Ring>{};
    for (final r in listOf(all['rings'], object)) {
      final id = idOf(str(r['thing']), whole(r['at']));
      want[id] = Ring(
        id: id,
        thing: str(r['thing']),
        at: moment(r['ring'] ?? r['at']),
        title: str(r['title']).isEmpty ? 'yfme' : str(r['title']),
        text: str(r['text']),
      );
    }
    final right = await bell.right();
    final had = {for (final r in await bell.planned()) r.id: r};
    for (final id in had.keys) {
      if (!want.containsKey(id)) await bell.cancel(id);
    }
    DateTime? next;
    for (final r in want.values) {
      final given = _given['${r.id}'] == r.at.millisecondsSinceEpoch;
      if (!r.at.isAfter(now)) {
        // Its time is over: it rang, or this device was off.
        if (had.containsKey(r.id) || _given.containsKey('${r.id}')) continue;
        if (right != BellRight.none) await _show(r);
        continue;
      }
      if (next == null || r.at.isBefore(next)) next = r.at;
      if (right == BellRight.none || !bell.plans || given && had[r.id] == r) continue;
      await bell.plan(r, exact: right == BellRight.exact);
      _give(r);
    }
    _next?.cancel();
    if (!bell.plans && next != null) {
      final wait = next.difference(now);
      // A timer does not count while a computer sleeps, so it looks again now and then.
      _next = Timer(
        wait > const Duration(minutes: 5) ? const Duration(minutes: 5) : wait,
        () => plan().ignore(),
      );
    }
    await _follow(all);
    await _tidy(want.keys.toSet());
    final old = now.subtract(const Duration(days: 60)).millisecondsSinceEpoch;
    _given.removeWhere((id, at) => !want.containsKey(int.tryParse(id)) && whole(at) < old);
    await _remember();
  }

  Future<List<(int, String)>> _seen() async => [
    ...await bell.showing(),
    for (final e in _shown.entries) (e.key, e.value),
  ];

  /// What is still to be seen, though it was done, put off or taken away in yfme itself.
  Future<void> _tidy(Set<int> want) async {
    for (final (id, thing) in await _seen()) {
      if (want.contains(id) ||
          id == idOf(thing, 'place') && _places.any((p) => p.thing == thing) ||
          id == idOf(thing, 'here') && _here.any((h) => h.thing == thing)) {
        continue;
      }
      _shown.remove(id);
      await bell.cancel(id);
    }
  }

  void _give(Ring r) => _given['${r.id}'] = r.at.millisecondsSinceEpoch;

  Future<void> _show(Ring r) async {
    _give(r);
    _shown[r.id] = r.thing;
    await bell.show(r);
  }

  Future<void> _remember() => _memory.write({'given': _given, 'inside': _inside});

  // ---- places, and sitting down ----

  Future<void> _follow(Map<String, Object?> all) async {
    _here = [
      for (final o in listOf(all['on'], object)) (thing: str(o['thing']), title: str(o['title'])),
    ];
    _places = [
      for (final o in listOf(all['places'], object))
        (thing: str(o['thing']), title: str(o['title']), place: Place.fromJson(object(o['place']))),
    ];
    _inside.removeWhere((t, _) => !_places.any((p) => p.thing == t));
    final watched = await _fence();
    if (_places.isEmpty || watched) {
      _moves?.cancel().ignore();
      _moves = null;
    } else {
      // Nobody's position is asked for while there is no such reminder.
      _moves ??= _where.moves().listen((s) => at(s).ignore(), onDone: () => _moves = null);
    }
    // Where it is now is only where it was: a reminder for home does not ring at home at once.
    if (_places.any((p) => !_inside.containsKey(p.thing))) {
      _where.now().then((s) => s == null ? null : at(s)).ignore();
    }
  }

  String? _fenced;
  bool _watched = false;
  DateTime? _since;

  /// Lets the phone watch the places. An iPhone watches 20 at most, and Swift takes the nearest.
  Future<bool> _fence() async {
    final all = [
      for (final p in _places)
        {
          'thing': p.thing,
          'id': idOf(p.thing, 'place'),
          'tag': 'open|${p.thing}|0',
          'title': p.title,
          'lat': p.place.lat,
          'lon': p.place.lon,
          'metres': p.place.metres,
          'leaving': p.place.leaving,
          'name': p.place.name,
        },
    ];
    final now = jsonEncode(all);
    // A right that was given later counts too, so what did not work is tried again.
    if (now != _fenced || !_watched && all.isNotEmpty) {
      _watched = await _fences.watch(all);
      _fenced = now;
      _since = Clock.now();
    }
    return _watched;
  }

  /// The phone says that it came to a place or left it. Right after it began to watch, that says only where the phone was already.
  Future<void> crossed(String thing, {required bool inside, bool rang = false}) async {
    if (_over) return;
    final p = _places.where((p) => p.thing == thing).firstOrNull;
    if (p == null || _inside[thing] == inside) return;
    if (rang) {
      _inside[thing] = inside;
      return _remember();
    }
    final since = _since;
    if (since != null && Clock.now().difference(since) > const Duration(minutes: 2)) {
      _inside.putIfAbsent(thing, () => !inside);
    }
    await _cross(p, inside);
    await _remember();
  }

  Future<void> _cross(({String thing, Place place, String title}) p, bool inside) async {
    final was = _inside[p.thing];
    _inside[p.thing] = inside;
    if (was == null || inside == p.place.leaving) return;
    final name = p.place.name.isEmpty ? 'the place' : p.place.name;
    await _show(
      Ring(
        id: idOf(p.thing, 'place'),
        thing: p.thing,
        at: Clock.now(),
        title: p.title,
        text: inside ? 'You are at $name' : 'You left $name',
      ),
    );
  }

  /// This device is at [here]. The first time only says where it was, so a reminder for home does not ring at home at once.
  @visibleForTesting
  Future<void> at(Spot here) async {
    if (_over) return;
    var changed = false;
    for (final p in _places) {
      final away = metres(here, (lat: p.place.lat, lon: p.place.lon));
      final was = _inside[p.thing];
      // A position jumps about. Who is inside leaves only with some steps.
      final inside = away <= p.place.metres + (was == true ? 60 : 0);
      if (was == inside) continue;
      changed = true;
      await _cross(p, inside);
    }
    if (changed) await _remember();
  }

  /// Metres between two places, on a round earth.
  static double metres(Spot a, Spot b) {
    double r(double d) => d * pi / 180;
    final h =
        pow(sin(r(b.lat - a.lat) / 2), 2) +
        cos(r(a.lat)) * cos(r(b.lat)) * pow(sin(r(b.lon - a.lon) / 2), 2);
    return 2 * 6371000 * asin(min(1, sqrt(h)));
  }

  /// Somebody is at this device again: what waited for that rings now, once.
  Future<void> satDown() async {
    for (final h in _here) {
      final id = idOf(h.thing, 'here');
      if (_shown.containsKey(id)) continue;
      await _show(Ring(id: id, thing: h.thing, at: Clock.now(), title: h.title));
    }
    await _remember();
  }

  // ---- answers ----

  /// Takes away what is shown for a thing: it was answered on another device.
  Future<void> quiet(String thing) async {
    for (final (id, t) in await _seen()) {
      if (t == thing) await bell.cancel(id);
    }
    _shown.removeWhere((_, t) => t == thing);
    await plan();
  }

  Future<void> answer(BellAnswer what, String thing, DateTime at) async {
    _shown.removeWhere((_, t) => t == thing);
    final now = Clock.now();
    switch (what) {
      case BellAnswer.open:
        onOpen?.call(thing);
        return;
      case BellAnswer.done:
        await _core.run(RemindDone(thing));
      case BellAnswer.ten:
        await _core.run(RemindLater(thing, now.add(const Duration(minutes: 10))));
      case BellAnswer.tomorrow:
        // At the same time of the clock, also when the clocks change in the night.
        await _core.run(
          RemindLater(thing, DateTime(now.year, now.month, now.day + 1, at.hour, at.minute)),
        );
    }
    await plan();
  }

  Future<void> dispose() async {
    _over = true;
    _soon?.cancel();
    _next?.cancel();
    _hourly?.cancel();
    _moves?.cancel().ignore();
    for (final s in _subs) {
      s.cancel().ignore();
    }
  }
}
