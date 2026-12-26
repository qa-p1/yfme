import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../core/clock.dart';
import '../core/failure.dart';
import '../core/log.dart';

/// Records the microphone into a file, one recording at a time.
abstract interface class Recorder {
  /// Whether the microphone may be used already. False when the system will ask, or was told no.
  Future<bool> get allowed;

  /// Asks for the microphone if it was not allowed yet, then records. Throws `no_permission` when it is refused.
  /// [plain] writes the sound so that its words can be read while it goes on, and gives the file.
  Future<String?> start({bool plain = false});
  Future<void> pause();
  Future<void> resume();

  /// Ends it and gives the file.
  Future<String?> stop();

  /// Ends it and throws the file away.
  Future<void> cancel();

  /// How loud it is, 0 to 1, about ten times a second while it records.
  Stream<double> get levels;
}

/// Removes a recording that was only made to be understood.
void forgetSound(String? file) {
  if (file == null) return;
  try {
    File(file).deleteSync();
  } on FileSystemException {
    // It is gone already, or the system clears it with the other temporary files.
  }
}

final recorderProvider = Provider<Recorder>((ref) {
  final recorder = MicRecorder();
  ref.onDispose(recorder.dispose);
  return recorder;
});

/// Lets an Android phone go on recording when its screen goes off. Without a service of the type `microphone` the system
/// gives an app that is not seen nothing but silence. iPhones need only the `audio` background mode.
///
/// **The channel `io.github.qap1.yfme/microphone`.** From Dart to Android, while yfme is seen:
/// - `on {title, text}`: starts that service with a quiet notification that opens yfme.
/// - `off`: ends it, and the notification with it.
class HoldsMicrophone {
  HoldsMicrophone({bool? android}) : _android = android ?? Platform.isAndroid;
  final bool _android;

  static const channel = MethodChannel('io.github.qap1.yfme/microphone');

  /// Recording works without it as long as yfme is seen, so nothing here may stop it.
  Future<void> call({required bool on}) async {
    if (!_android) return;
    try {
      await channel.invokeMethod<void>(
        on ? 'on' : 'off',
        on ? {'title': 'yfme records your voice', 'text': 'Tap to go back to it'} : null,
      );
    } on Object catch (e) {
      Log.warn('the microphone may stop with the screen: ${e.runtimeType}');
    }
  }
}

/// The real one. On Linux it needs `parecord`, which every desktop with PulseAudio or PipeWire has.
class MicRecorder implements Recorder {
  final _hold = HoldsMicrophone();
  AudioRecorder? _audio;
  final _levels = StreamController<double>.broadcast();
  StreamSubscription<Amplitude>? _loud;

  static const _voice = RecordConfig(
    // Speech in one channel. The words are read from it later, so it is not squeezed further.
    bitRate: 96000,
    numChannels: 1,
    noiseSuppress: true,
    // A call takes the microphone away. It goes on after it.
    audioInterruption: AudioInterruptionMode.pauseResume,
  );

  /// 16,000 samples a second are what the words are read from; that is 2 MB for a minute.
  static const _plain = RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    numChannels: 1,
    noiseSuppress: true,
    audioInterruption: AudioInterruptionMode.pauseResume,
  );

  AudioRecorder get _mic => _audio ??= AudioRecorder();

  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<bool> get allowed => _mic.hasPermission(request: false);

  @override
  Future<String?> start({bool plain = false}) async {
    final audio = _mic;
    if (!await audio.hasPermission()) throw const AppFailure('no_permission', why: 'microphone');
    try {
      final aac = !plain && await audio.isEncoderSupported(AudioEncoder.aacLc);
      final folder = await Directory(path.join((await getTemporaryDirectory()).path, 'yfme'))
          .create(recursive: true);
      final t = Clock.now();
      String two(int n) => '$n'.padLeft(2, '0');
      final name =
          'Voice ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
      final file = path.join(folder.path, '$name.${aac ? 'm4a' : 'wav'}');
      await _hold(on: true);
      await audio.start(aac ? _voice : _plain, path: file);
      await _loud?.cancel();
      _loud = audio
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          // From a whisper at -50 dB to as loud as it gets.
          .listen((a) => _levels.add(((a.current + 50) / 50).clamp(0.04, 1).toDouble()));
      return plain ? file : null;
    } on Object catch (e) {
      await _hold(on: false);
      Log.error('the microphone did not start', e);
      throw const AppFailure('not_supported', why: 'microphone');
    }
  }

  @override
  Future<void> pause() async => _audio?.pause();
  @override
  Future<void> resume() async => _audio?.resume();

  @override
  Future<String?> stop() async {
    await _quiet();
    try {
      return await _audio?.stop();
    } finally {
      await _hold(on: false);
    }
  }

  @override
  Future<void> cancel() async {
    await _quiet();
    try {
      await _audio?.cancel();
    } finally {
      await _hold(on: false);
    }
  }

  Future<void> _quiet() async {
    await _loud?.cancel();
    _loud = null;
  }

  void dispose() {
    _loud?.cancel().ignore();
    _levels.close().ignore();
    _audio?.dispose().ignore();
  }
}
