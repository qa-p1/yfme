import 'dart:async';

import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/system/sound.dart';

/// A microphone that hears what a test says.
class FakeRecorder implements Recorder {
  bool may = true;
  bool refuses = false;
  final did = <String>[];
  final _levels = StreamController<double>.broadcast();

  void hear(double x) => _levels.add(x);

  @override
  Future<bool> get allowed async => may;
  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<void> start() async {
    if (refuses) throw const AppFailure('no_permission');
    may = true;
    did.add('start');
  }

  @override
  Future<void> pause() async => did.add('pause');
  @override
  Future<void> resume() async => did.add('resume');
  @override
  Future<void> cancel() async => did.add('cancel');

  @override
  Future<String?> stop() async {
    did.add('stop');
    return '/tmp/Voice.m4a';
  }
}

/// A clipboard that holds what a test puts in it.
class FakePaste implements PasteBoard {
  Pasted holds = const Pasted();
  Map<String, Object?>? got;

  @override
  Future<Pasted> read() async => holds;

  @override
  Future<bool> put(Map<String, Object?> copied) async {
    got = copied;
    return str(copied['text']).isNotEmpty;
  }
}

/// A player without a sound. [now] says what it was told.
class FakeSound extends SoundPlayer {
  @override
  Future<void> play(String thing, Uri address, {Duration from = Duration.zero}) async =>
      now.value = SoundNow(
        thing: thing,
        playing: true,
        at: from,
        length: const Duration(seconds: 38),
        speed: now.value.speed,
      );

  @override
  Future<void> resume() async => now.value = now.value.copyWith(playing: true);
  @override
  Future<void> pause() async => now.value = now.value.copyWith(playing: false);
  @override
  Future<void> seek(Duration to) async => now.value = now.value.copyWith(at: to);
  @override
  Future<void> speed(double x) async => now.value = now.value.copyWith(speed: x);
}

/// Remembers what was opened.
class FakeOpener implements FileOpener {
  FakeOpener({this.canShow = true});
  @override
  final bool canShow;
  final did = <String>[];

  @override
  Future<void> open(String file) async => did.add('open $file');
  @override
  Future<void> show(String file) async => did.add('show $file');
  @override
  Future<void> link(Uri to) async => did.add('link $to');
}
