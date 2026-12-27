import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' as mk;

import '../core/core_api.dart';
import '../core/live.dart';
import '../core/log.dart';

/// What plays now, and where in it.
@immutable
class SoundNow {
  const SoundNow({
    this.thing = '',
    this.playing = false,
    this.at = Duration.zero,
    this.length = Duration.zero,
    this.speed = 1,
    this.failed = false,
  });

  /// Empty when nothing was played yet.
  final String thing;
  final bool playing;
  final Duration at;
  final Duration length;
  final double speed;

  /// The file could not be played.
  final bool failed;

  double get part => length == Duration.zero
      ? 0
      : (at.inMilliseconds / length.inMilliseconds).clamp(0, 1).toDouble();

  SoundNow copyWith({
    String? thing,
    bool? playing,
    Duration? at,
    Duration? length,
    double? speed,
    bool? failed,
  }) => SoundNow(
    thing: thing ?? this.thing,
    playing: playing ?? this.playing,
    at: at ?? this.at,
    length: length ?? this.length,
    speed: speed ?? this.speed,
    failed: failed ?? this.failed,
  );
}

/// Whether a sound stands still that should play. It may complain and play all the same.
bool standsStill(SoundNow was, SoundNow now) => now.thing == was.thing && now.at <= was.at;

/// Plays voice notes and songs, one at a time in all of yfme: a second one stops the first.
abstract class SoundPlayer {
  final now = ValueNotifier(const SoundNow());

  /// Plays [address] from [from] on. It may still be on its way here: the core gives it as it comes.
  Future<void> play(String thing, Uri address, {Duration from = Duration.zero});
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration to);

  /// 1 to 2. It stays for the next sound.
  Future<void> speed(double x);

  /// Plays it, or stops it when it plays.
  Future<void> toggle(String thing, Uri address, {Duration from = Duration.zero}) {
    final n = now.value;
    if (n.thing != thing || n.failed) return play(thing, address, from: from);
    return n.playing ? pause() : resume();
  }

  void dispose() => now.dispose();
}

final soundProvider = Provider<SoundPlayer>((ref) {
  final core = ref.watch(coreProvider);
  final player = MediaSound(
    file: (thing) async => (await core.ask(Ask('lies', {'thing': thing})))['path'] as String?,
  );
  // While something plays the core does no heavy work.
  var was = false;
  void tell() {
    final on = player.now.value.playing;
    if (on == was) return;
    was = on;
    core.run(Playing(on)).ignore();
  }

  player.now.addListener(tell);
  ref.onDispose(player.dispose);
  return player;
});

/// The real one, on all five systems.
class MediaSound extends SoundPlayer {
  MediaSound({this.file});

  /// Where the sound of a thing lies on this device.
  final Future<String?> Function(String thing)? file;

  mk.Player? _player;
  Timer? _look;

  /// It is played from its file already.
  bool _second = false;
  bool _closed = false;
  final _subs = <StreamSubscription<Object?>>[];

  mk.Player _open() {
    final have = _player;
    if (have != null) return have;
    mk.MediaKit.ensureInitialized();
    final player = _player = mk.Player(
      configuration: const mk.PlayerConfiguration(title: 'yfme', pitch: true),
    );
    final s = player.stream;
    _subs.addAll([
      s.playing.listen((x) => now.value = now.value.copyWith(playing: x)),
      s.position.listen(
        // It complained and plays all the same.
        (x) => now.value = now.value.copyWith(at: x, failed: now.value.failed && x <= now.value.at),
      ),
      s.duration.listen((x) {
        if (x > Duration.zero) now.value = now.value.copyWith(length: x);
      }),
      s.completed.listen((x) {
        if (x) now.value = now.value.copyWith(playing: false, at: Duration.zero);
      }),
      s.error.listen((why) {
        // What it says can hold the name of the file.
        Log.warn('a sound: ${why.contains('audio device') ? 'no way out for it' : 'a complaint'}');
        if (!(_look?.isActive ?? false)) _watch(const Duration(milliseconds: 1500));
      }),
    ]);
    return player;
  }

  /// Looks in a while whether it plays. Without a [complaint] it may only wait for what comes from another device.
  void _watch(Duration after, {bool complaint = true}) {
    final was = now.value;
    _look?.cancel();
    _look = Timer(after, () {
      if (!_closed && standsStill(was, now.value)) _again(was, complaint: complaint).ignore();
    });
  }

  /// Once more, straight from the file, before it is given up.
  Future<void> _again(SoundNow was, {required bool complaint}) async {
    String? path;
    try {
      path = _second ? null : await file?.call(was.thing);
    } on Object {
      // It is not here as a whole.
    }
    if (_closed || !standsStill(was, now.value)) return;
    if (path == null) {
      if (!complaint) return;
      Log.warn('a sound could not be played');
      now.value = now.value.copyWith(playing: false, failed: true);
      return;
    }
    _second = true;
    final from = was.at;
    await _open().open(mk.Media('${Uri.file(path)}', start: from > Duration.zero ? from : null));
    await _open().setRate(now.value.speed);
    _watch(const Duration(seconds: 3));
  }

  @override
  Future<void> play(String thing, Uri address, {Duration from = Duration.zero}) async {
    final player = _open();
    _look?.cancel();
    _second = false;
    now.value = SoundNow(thing: thing, at: from, speed: now.value.speed);
    await player.open(mk.Media('$address', start: from > Duration.zero ? from : null));
    await player.setRate(now.value.speed);
    if (!(_look?.isActive ?? false)) _watch(const Duration(seconds: 3), complaint: false);
  }

  @override
  Future<void> resume() async {
    final player = _player;
    if (player == null) return;
    // At its end it begins again.
    if (player.state.completed) await player.seek(Duration.zero);
    await player.play();
  }

  @override
  Future<void> pause() async {
    _look?.cancel();
    await _player?.pause();
  }

  @override
  Future<void> seek(Duration to) async {
    now.value = now.value.copyWith(at: to);
    await _player?.seek(to);
  }

  @override
  Future<void> speed(double x) async {
    now.value = now.value.copyWith(speed: x);
    await _player?.setRate(x);
  }

  @override
  void dispose() {
    _closed = true;
    _look?.cancel();
    for (final s in _subs) {
      s.cancel().ignore();
    }
    _player?.dispose().ignore();
    super.dispose();
  }
}

/// Plays a voice note or a song where it was stopped, or stops it and remembers the place.
void playSound(WidgetRef ref, Thing t) {
  final player = ref.read(soundProvider);
  final main = t.main!;
  final now = player.now.value;
  if (now.thing == t.id && now.playing) {
    player.pause().ignore();
    ref.run(SetField(t.id, 'played', now.at.inMilliseconds)).ignore();
    return;
  }
  final at = Duration(milliseconds: whole(t.f['played']));
  final near = at.inMilliseconds >= (main.ms ?? 0) - 500;
  player
      .toggle(
        t.id,
        ref.read(coreProvider).file(main.root, main.name),
        from: near ? Duration.zero : at,
      )
      .ignore();
}
