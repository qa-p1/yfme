import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/failure.dart';
import '../core/log.dart';

/// A PDF that is open to be looked at.
abstract interface class PdfBook {
  int get pages;

  /// Width by height of a page, counted from 1.
  double shape(int page);

  /// The page itself, as large as its place.
  Widget view(int page);

  /// The page as a PNG, [width] pixels wide.
  Future<List<int>> picture(int page, {int width = 1654});
  void close();
}

/// Opens a PDF by its address. Throws `locked` for one with a password and `damaged` for one that cannot be read.
final pdfBookProvider = Provider<Future<PdfBook> Function(Uri at)>((_) => PdfrxBook.open);

class PdfrxBook implements PdfBook {
  PdfrxBook._(this._doc);
  final PdfDocument _doc;

  static Future<PdfBook> open(Uri at) async {
    try {
      pdfrxFlutterInitialize();
      return PdfrxBook._(
        at.isScheme('file')
            ? await PdfDocument.openFile(at.toFilePath())
            : await PdfDocument.openUri(at),
      );
    } on PdfPasswordException {
      throw const AppFailure('locked', why: 'pdf');
    } on Object catch (e) {
      Log.error('a PDF could not be opened', e);
      throw const AppFailure('damaged', why: 'pdf');
    }
  }

  @override
  int get pages => _doc.pages.length;

  @override
  double shape(int page) {
    final p = _doc.pages[page - 1];
    return p.height <= 0 ? 1 : p.width / p.height;
  }

  @override
  Widget view(int page) => PdfPageView(
    document: _doc,
    pageNumber: page,
    decoration: const BoxDecoration(color: Color(0xFFFFFFFF)),
  );

  @override
  Future<List<int>> picture(int page, {int width = 1654}) async {
    final p = _doc.pages[page - 1];
    final got = await p.render(
      fullWidth: width.toDouble(),
      fullHeight: width / shape(page),
      backgroundColor: 0xFFFFFFFF,
    );
    if (got == null) throw const AppFailure('damaged', why: 'pdf');
    final image = await got.createImage();
    got.dispose();
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  @override
  void close() => _doc.dispose().ignore();
}
