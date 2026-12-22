import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/gif.dart';

void main() {
  test('a GIF is read back as it was drawn', () async {
    final dir = Directory.systemTemp.createTempSync('yfme-gif');
    addTearDown(() => dir.deleteSync(recursive: true));
    final (w, h) = (97, 61);
    final r = Random(7);
    Uint8List dots(int Function(int x, int y, int c) of) => Uint8List.fromList([
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++)
          for (var c = 0; c < 4; c++) c == 3 ? 255 : of(x, y, c),
    ]);
    final pictures = [
      dots((x, y, c) => c == 0 ? 255 : 0),
      dots((x, y, c) => x < w / 2 ? 0 : 255),
      dots((x, y, c) => [x * 2, y * 4, 128][c]),
      // The packing table fills up and starts again.
      dots((x, y, c) => r.nextInt(256)),
    ];
    final file = File('${dir.path}/a.gif');
    final gif = GifWriter(file.openSync(mode: FileMode.write), w, h, fps: 10);
    for (final d in pictures) {
      gif.add(gifPicture(d, w, h, gif.wait));
    }
    gif.close();

    final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
    expect((codec.frameCount, codec.repetitionCount), (4, -1));
    for (final (n, want) in pictures.indexed) {
      final f = await codec.getNextFrame();
      expect((f.image.width, f.image.height), (w, h));
      expect(f.duration, const Duration(milliseconds: 100));
      final got = (await f.image.toByteData())!.buffer.asUint8List();
      var off = 0.0;
      for (var i = 0; i < got.length; i++) {
        off += (got[i] - want[i]).abs();
      }
      expect(off / got.length, lessThan([4, 4, 6, 20][n]), reason: 'picture $n');
    }
  });
}
