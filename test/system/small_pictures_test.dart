import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/small_pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late SmallPictures small;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('yfme-small');
    small = SmallPictures('${dir.path}/out', width: 100);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a photo that the system can read becomes a small one', () async {
    final r = ui.PictureRecorder();
    ui.Canvas(r).drawColor(const ui.Color(0xFF00AA00), ui.BlendMode.src);
    final data = await (await r.endRecording().toImage(
      400,
      200,
    )).toByteData(format: ui.ImageByteFormat.png);
    // Its name says HEIC; what counts is whether the system reads it.
    final from = File('${dir.path}/IMG_1.HEIC')..writeAsBytesSync(data!.buffer.asUint8List());
    final to = await small(from.uri, const FileRef(name: 'IMG_1.HEIC', mime: 'image/heic'));
    final codec = await ui.instantiateImageCodec(File(to!).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    expect((image.width, image.height), (100, 50));
  });

  test('what cannot be read, is too large or is something else, has none', () async {
    final from = File('${dir.path}/x.heic')..writeAsStringSync('no picture');
    expect(await small(from.uri, const FileRef(name: 'x.heic', mime: 'image/heic')), isNull);
    expect(await small(from.uri, const FileRef(name: 'x.zip', mime: 'application/zip')), isNull);
    expect(
      await small(from.uri, const FileRef(name: 'x.heic', mime: 'image/heic', size: 1 << 30)),
      isNull,
    );
  });
}
