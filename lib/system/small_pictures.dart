import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as path;
import 'package:pdfrx/pdfrx.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// Small pictures of what is no video and what the core cannot read itself: the first page of a PDF, and a photo in the
/// camera's own way of writing (HEIC, AVIF), which the system can read. For `FilmPictures.others`.
class SmallPictures {
  SmallPictures(this.folder, {this.width = 512});

  /// The pictures lie here until the core took them.
  final String folder;
  final int width;
  int _n = 0;

  /// Nothing larger is read into memory for a small picture.
  static const _most = 80 << 20;

  Future<String?> call(Uri from, FileRef f) async {
    final ext = path.extension(f.name).toLowerCase();
    if (f.size > _most) return null;
    if (f.mime == 'application/pdf' || ext == '.pdf') return _pdf(from);
    if (f.mime.startsWith('image/') || const {'.heic', '.heif', '.avif'}.contains(ext)) {
      return _photo(from);
    }
    return null;
  }

  Future<String?> _pdf(Uri from) async {
    pdfrxFlutterInitialize();
    final PdfDocument doc;
    try {
      doc = from.isScheme('file')
          ? await PdfDocument.openFile(from.toFilePath())
          : await PdfDocument.openUri(from);
    } on PdfException catch (e) {
      // With a password, or damaged. It keeps the sign of its kind.
      Log.info('a PDF has no small picture: ${e.runtimeType}');
      return null;
    }
    try {
      final page = doc.pages.firstOrNull;
      if (page == null || page.width <= 0) return null;
      final got = await page.render(
        fullWidth: width.toDouble(),
        fullHeight: width * page.height / page.width,
        backgroundColor: 0xFFFFFFFF,
      );
      if (got == null) return null;
      final image = await got.createImage();
      got.dispose();
      return await _write(image);
    } finally {
      await doc.dispose();
    }
  }

  Future<String?> _photo(Uri from) async {
    final bytes = await _read(from);
    if (bytes == null) return null;
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      return await _write(image);
    } on Exception catch (e) {
      // Windows and Linux cannot read HEIC. A phone of the person makes the picture then.
      Log.info('a photo has no small picture: ${e.runtimeType}');
      return null;
    }
  }

  static Future<Uint8List?> _read(Uri from) async {
    if (from.isScheme('file')) return File(from.toFilePath()).readAsBytes();
    final client = HttpClient();
    try {
      final got = await (await client.getUrl(from)).close();
      if (got.statusCode != HttpStatus.ok) return null;
      final all = BytesBuilder(copy: false);
      await got.forEach(all.add);
      return all.takeBytes();
    } finally {
      client.close();
    }
  }

  Future<String> _write(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(folder).create(recursive: true);
    final to = File(
      path.join(folder, 'small-${DateTime.now().microsecondsSinceEpoch}-${_n++}.png'),
    );
    await to.writeAsBytes(data!.buffer.asUint8List());
    return to.path;
  }
}
