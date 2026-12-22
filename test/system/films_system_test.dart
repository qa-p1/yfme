import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pro_video_editor/pro_video_editor.dart';
import 'package:yfme/core/failure.dart';
import 'package:yfme/system/films_system.dart';
import 'package:yfme/system/video_tools.dart';

/// What a phone would do. The real one runs in `docs/device-tests-saver.md`.
class FakeEditor extends ProVideoEditor {
  bool sound = true;
  ui.Size size = const ui.Size(1920, 1080);
  Object? trouble;
  bool slow = false;
  final cancelled = <String>[];
  final rendered = <VideoRenderData>[];
  final asked = <Duration>[];
  AudioExtractConfigs? audio;
  Uint8List picture = Uint8List(0);
  final _steps = StreamController<ProgressModel>.broadcast();
  Completer<void>? _wait;

  @override
  void initializeStream() {}
  @override
  Stream<ProgressModel> get progressStream => _steps.stream;
  @override
  Stream<ProgressModel> progressStreamById(String taskId) =>
      _steps.stream.where((s) => s.id == taskId);

  @override
  Future<VideoMetadata> getMetadata(
    EditorVideo value, {
    bool checkStreamingOptimization = false,
    NativeLogLevel? nativeLogLevel,
  }) async => VideoMetadata(
    duration: const Duration(seconds: 10),
    extension: 'mp4',
    fileSize: 10000000,
    resolution: size,
    rotation: 0,
    bitrate: 8000000,
    frameRate: 30,
  );
  @override
  Future<bool> hasAudioTrack(EditorVideo value, {NativeLogLevel? nativeLogLevel}) async => sound;
  @override
  Future<List<Uint8List>> getThumbnails(
    ThumbnailConfigs value, {
    NativeLogLevel? nativeLogLevel,
  }) async {
    asked.addAll(value.timestamps);
    return [for (final _ in value.timestamps) picture];
  }

  Future<String> _make(String path, String id) async {
    await File(path).writeAsString('half');
    _steps.add(ProgressModel(id: id, progress: 0.5));
    if (trouble != null) throw trouble!;
    if (slow) {
      _wait = Completer();
      await _wait!.future;
      throw const RenderCanceledException();
    }
    return path;
  }

  @override
  Future<String> renderVideoToFile(
    String filePath,
    VideoRenderData value, {
    NativeLogLevel? nativeLogLevel,
  }) {
    rendered.add(value);
    return _make(filePath, value.id);
  }

  @override
  Future<String> extractAudioToFile(
    String filePath,
    AudioExtractConfigs value, {
    NativeLogLevel? nativeLogLevel,
  }) {
    audio = value;
    return _make(filePath, value.id);
  }

  @override
  Future<void> cancel(String taskId) async {
    cancelled.add(taskId);
    _wait?.complete();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String film;
  late FakeEditor editor;
  late VideoTools tools;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('yfme-phone');
    film = '${dir.path}/my film.mp4';
    File(film).writeAsStringSync('film');
    editor = FakeEditor();
    tools = VideoTools(
      folder: '${dir.path}/out',
      films: SystemFilms(editor: editor),
    );
    addTearDown(() => dir.deleteSync(recursive: true));
  });
  bool nothingLeft() =>
      Directory('${dir.path}/out').listSync(recursive: true).whereType<File>().isEmpty;

  test('a trim asks for a part and no bit rate, so that the system may copy', () async {
    final steps = <double>[];
    final w = tools.trim(film, from: const Duration(seconds: 2), to: const Duration(seconds: 5))
      ..steps.listen(steps.add);
    expect(await w.done, endsWith('/my film.mp4'));
    final r = editor.rendered.single;
    expect((r.bitrate, r.transform), (null, null));
    expect(r.videoSegments!.single.startTime, const Duration(seconds: 2));
    expect(r.videoSegments!.single.endTime, const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(steps.last, 1);
  });

  test('a smaller one gets a size and a bit rate', () async {
    await tools.shrink(film, lines: 720).done;
    final r = editor.rendered.single;
    expect(r.transform!.scaleX, closeTo(720 / 1080, 0.001));
    expect(r.bitrate, 2500000);
    expect(r.videoSegments!.single.startTime, null);
  });

  test('only the sound, and none', () async {
    expect(await tools.sound(film, to: const Duration(seconds: 4)).done, endsWith('.m4a'));
    expect(
      (editor.audio!.format, editor.audio!.endTime),
      (AudioFormat.m4a, const Duration(seconds: 4)),
    );
    editor.sound = false;
    await expectLater(tools.sound(film).done, throwsA(const AppFailure('not_supported')));
  });

  test('stopping tells the system and leaves nothing', () async {
    editor.slow = true;
    final w = tools.shrink(film, lines: 480);
    await w.steps.first;
    await w.stop();
    expect(await w.done, null);
    expect(editor.cancelled, [editor.rendered.single.id]);
    expect(nothingLeft(), true);
  });

  test('what goes wrong', () async {
    for (final (e, code) in [
      (PlatformException(code: 'X', message: 'write failed: ENOSPC (No space left)'), 'disk_full'),
      (PlatformException(code: 'X', message: 'something'), 'unknown'),
      (const RenderEncoderException('no'), 'not_supported'),
    ]) {
      editor.trouble = e;
      await expectLater(tools.shrink(film, lines: 480).done, throwsA(AppFailure(code)));
      expect(nothingLeft(), true);
    }
    await expectLater(tools.probe('${dir.path}/gone.mp4'), throwsA(const AppFailure('not_found')));
  });

  test('pictures, and a GIF made of them', () async {
    final r = ui.PictureRecorder();
    ui.Canvas(r).drawColor(const ui.Color(0xff00ff00), ui.BlendMode.src);
    final i = await r.endRecording().toImage(64, 36);
    editor.picture = (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    expect(File(await tools.frame(film, const Duration(seconds: 1))).lengthSync(), greaterThan(0));
    editor.asked.clear();
    final gif = await tools
        .gif(film, from: const Duration(seconds: 1), to: const Duration(seconds: 2), widest: 64)
        .done;
    expect(editor.asked, hasLength(12));
    expect(editor.asked.first, const Duration(seconds: 1));
    final codec = await ui.instantiateImageCodec(File(gif!).readAsBytesSync());
    expect(codec.frameCount, 12);
    final dots = (await (await codec.getNextFrame()).image.toByteData())!;
    expect(dots.getUint32(0), 0x00ff00ff);
  });
}
