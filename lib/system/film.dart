import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

import '../core/log.dart';

/// How the film on a page stands.
@immutable
class FilmNow {
  const FilmNow({
    this.address = '',
    this.playing = false,
    this.waiting = false,
    this.at = Duration.zero,
    this.length = Duration.zero,
    this.sound = true,
    this.failed = false,
    this.shape,
  });

  /// Empty until it was opened.
  final String address;
  final bool playing;

  /// It plays, but what comes next is not here yet.
  final bool waiting;
  final Duration at;
  final Duration length;
  final bool sound;
  final bool failed;

  /// Width by height, once it is known.
  final double? shape;

  bool get open => address.isNotEmpty;

  FilmNow copyWith({
    String? address,
    bool? playing,
    bool? waiting,
    Duration? at,
    Duration? length,
    bool? sound,
    bool? failed,
    double? shape,
  }) => FilmNow(
    address: address ?? this.address,
    playing: playing ?? this.playing,
    waiting: waiting ?? this.waiting,
    at: at ?? this.at,
    length: length ?? this.length,
    sound: sound ?? this.sound,
    failed: failed ?? this.failed,
    shape: shape ?? this.shape,
  );
}

/// Plays one video on one page, over and over. The page that made it closes it.
abstract class FilmPlayer {
  final now = ValueNotifier(const FilmNow());

  /// Opens [address], which may still be on its way here, at [from].
  Future<void> open(Uri address, {Duration from = Duration.zero, bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> sound(bool on);

  /// The moving picture. It fills the room it gets the way [fit] says.
  Widget view(BoxFit fit);

  void close() => now.dispose();
}

/// mpv complains about many things and plays on: no loudspeaker, no help from the graphics card, one bad spot. So a film
/// that could not be played is one that said so and still stands at its beginning a moment later.
bool stuck(FilmNow was, FilmNow now) =>
    now.address == was.address && now.at <= was.at && !now.waiting;

/// Makes a player for a page.
final filmProvider = Provider<FilmPlayer Function()>((_) => MediaFilm.new);

/// The real one, on all five systems.
class MediaFilm extends FilmPlayer {
  mk.Player? _player;
  mkv.VideoController? _view;
  final _subs = <StreamSubscription<Object?>>[];
  bool _closed = false;
  Timer? _look;

  void _set(FilmNow next) {
    if (!_closed) now.value = next;
  }

  mk.Player _made() {
    final have = _player;
    if (have != null) return have;
    mk.MediaKit.ensureInitialized();
    final player = _player = mk.Player(configuration: const mk.PlayerConfiguration(title: 'yfme'));
    _view = mkv.VideoController(player);
    final s = player.stream;
    _subs.addAll([
      s.playing.listen((x) => _set(now.value.copyWith(playing: x))),
      s.buffering.listen((x) => _set(now.value.copyWith(waiting: x))),
      s.position.listen(
        (x) => _set(now.value.copyWith(at: x, failed: now.value.failed && x <= now.value.at)),
      ),
      s.duration.listen((x) {
        if (x > Duration.zero) _set(now.value.copyWith(length: x));
      }),
      s.videoParams.listen((x) {
        final (w, h) = (x.dw ?? 0, x.dh ?? 0);
        if (w > 0 && h > 0) _set(now.value.copyWith(shape: w / h));
      }),
      s.error.listen((_) {
        final was = now.value;
        if (_look?.isActive ?? false) return;
        _look = Timer(const Duration(seconds: 3), () {
          if (_closed || !stuck(was, now.value)) return;
          // What it said can hold the name of the file.
          Log.warn('a video could not be played');
          _set(now.value.copyWith(playing: false, waiting: false, failed: true));
        });
      }),
    ]);
    return player;
  }

  @override
  Future<void> open(Uri address, {Duration from = Duration.zero, bool play = true}) async {
    final player = _made();
    _set(FilmNow(address: '$address', at: from, sound: now.value.sound));
    await player.setPlaylistMode(mk.PlaylistMode.single);
    await player.open(mk.Media('$address', start: from > Duration.zero ? from : null), play: play);
    if (!now.value.sound) await player.setVolume(0);
  }

  @override
  Future<void> play() async => _player?.play();
  @override
  Future<void> pause() async => _player?.pause();

  @override
  Future<void> seek(Duration to) async {
    _set(now.value.copyWith(at: to));
    await _player?.seek(to);
  }

  @override
  Future<void> sound(bool on) async {
    _set(now.value.copyWith(sound: on));
    await _player?.setVolume(on ? 100 : 0);
  }

  @override
  Widget view(BoxFit fit) {
    _made();
    return mkv.Video(
      controller: _view!,
      fit: fit,
      fill: const Color(0x00000000),
      controls: mkv.NoVideoControls,
    );
  }

  @override
  void close() {
    _closed = true;
    _look?.cancel();
    for (final s in _subs) {
      s.cancel().ignore();
    }
    _player?.dispose().ignore();
    super.close();
  }
}
