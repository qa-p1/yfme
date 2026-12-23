import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/passing.dart';
import 'package:yfme/system/plain_picture.dart';

class _Passing implements Passing {
  _Passing(this.dir);
  final Directory dir;
  @override
  Future<DropFile> own(DropFile f) => throw UnimplementedError();
  @override
  Future<List<int>> read(Uri at) => File(at.toFilePath()).readAsBytes();
  @override
  Future<String> write(List<int> bytes, String name) async =>
      (await File('${dir.path}/out-$name').writeAsBytes(bytes)).path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('yfme-plain'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<int>> picture() async {
    final r = ui.PictureRecorder();
    ui.Canvas(r).drawColor(const ui.Color(0xFF00AA00), ui.BlendMode.src);
    final image = await r.endRecording().toImage(400, 200);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  test('what the core reads itself stays as it is', () async {
    final plain = PlainPicture(_Passing(dir));
    expect(await plain(Uri.file('/nowhere.jpg'), const FileRef(name: 'a.jpg')), isNull);
  });

  test('the system makes a plain one of the same size', () async {
    // Its name says HEIC; what counts is whether the system reads it.
    final from = File('${dir.path}/IMG_1.HEIC')..writeAsBytesSync(await picture());
    final to = await PlainPicture(_Passing(dir))(from.uri, const FileRef(name: 'IMG_1.HEIC'));
    expect(to, endsWith('IMG_1.png'));
    final codec = await ui.instantiateImageCodec(File(to!).readAsBytesSync());
    expect((await codec.getNextFrame()).image.width, 400);
  });

  test('without anybody who reads it, it says so', () async {
    final from = File('${dir.path}/x.heic')..writeAsStringSync('no picture');
    for (final program in [null, '/usr/bin/false']) {
      final plain = PlainPicture(_Passing(dir), ffmpeg: () => program);
      await expectLater(
        plain(from.uri, const FileRef(name: 'x.heic', mime: 'image/heic')),
        throwsA(isA<AppFailure>().having((e) => e.code, 'code', 'not_supported')),
      );
    }
  });
}
