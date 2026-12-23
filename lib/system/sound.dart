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
  final player = MediaSound();
  final core = ref.watch(coreProvider);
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
  mk.Player? _player;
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
      s.error.listen((_) {
        Log.warn('a sound could not be played');
        now.value = now.value.copyWith(playing: false, failed: true);
      }),
    ]);
    return player;
  }

  @override
  Future<void> play(String thing, Uri address, {Duration from = Duration.zero}) async {
    final player = _open();
    now.value = SoundNow(thing: thing, at: from, speed: now.value.speed);
    await player.open(mk.Media('$address', start: from > Duration.zero ? from : null));
    await player.setRate(now.value.speed);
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
  Future<void> pause() async => _player?.pause();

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
