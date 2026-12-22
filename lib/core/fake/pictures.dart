import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'scenes.dart';

/// The picture behind `fake:///<root>/<name>`. It is drawn in code and there at once, so a test sees it in the first
/// frame. The root says which: `pasta`, or `pasta.12` for the twelfth with that picture.
@immutable
class FakePicture extends ImageProvider<FakePicture> {
  const FakePicture(this.scene);

  /// Null when nothing is drawn for this address: a PDF, a sound.
  static FakePicture? of(Uri at) {
    if (at.scheme != 'fake' || at.pathSegments.isEmpty) return null;
    final scene = at.pathSegments.first.split('.').first;
    return scenes.containsKey(scene) ? FakePicture(scene) : null;
  }

  final String scene;

  @override
  Future<FakePicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(FakePicture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: drawScene(key.scene))));

  @override
  bool operator ==(Object other) => other is FakePicture && other.scene == scene;
  @override
  int get hashCode => scene.hashCode;
}

/// How large a scene is drawn, in pixels.
ui.Size sceneSize(String scene) {
  final (w, h, _) = scenes[scene]!;
  return ui.Size(w * 2, h * 2);
}

ui.Image drawScene(String scene) {
  final (_, _, shapes) = scenes[scene]!;
  final size = sceneSize(scene);
  final out = ui.PictureRecorder();
  final canvas = ui.Canvas(out)..scale(2);
  for (final line in shapes.split('\n')) {
    if (line.isNotEmpty) _shape(canvas, line);
  }
  final picture = out.endRecording();
  final image = picture.toImageSync(size.width.round(), size.height.round());
  picture.dispose();
  return image;
}

void _shape(ui.Canvas canvas, String line) {
  final w = line.split(' ');
  double n(int i) => double.parse(w[i]);
  ui.Color c(int i, [double opacity = 1]) =>
      ui.Color(0xFF000000 | int.parse(w[i], radix: 16)).withValues(alpha: opacity);
  String rest(int i) => w.sublist(i).join(' ');
  switch (w[0]) {
    case 'r':
      final box = ui.Rect.fromLTWH(n(1), n(2), n(3), n(4));
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(box, ui.Radius.circular(n(5))),
        ui.Paint()..color = c(6),
      );
    case 'c':
      canvas.drawCircle(
        ui.Offset(n(1), n(2)),
        n(3),
        ui.Paint()..color = c(4, w.length > 5 ? n(5) : 1),
      );
    case 'f':
      canvas.drawPath(readPath(rest(2)), ui.Paint()..color = c(1));
    case 's':
      final [d, ...dash] = rest(3).split(' | ');
      final paint = ui.Paint()
        ..color = c(1)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = n(2)
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round;
      final path = readPath(d);
      canvas.drawPath(dash.isEmpty ? path : _dashed(path, dash.first), paint);
    case 'g':
      _turned(canvas, n(1), n(2), n(3));
    case 'e':
      canvas.restore();
    case 't':
      _turned(canvas, n(4), n(1), n(2));
      final text = TextPainter(
        text: TextSpan(
          text: rest(6),
          style: TextStyle(
            fontFamily: 'packages/yf_kit/Bricolage',
            fontSize: n(3),
            color: c(5),
            fontVariations: const [ui.FontVariation('wght', 600)],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final base = text.computeDistanceToActualBaseline(ui.TextBaseline.alphabetic);
      text
        ..paint(canvas, ui.Offset(n(1), n(2) - base))
        ..dispose();
      canvas.restore();
  }
}

void _turned(ui.Canvas canvas, double angle, double x, double y) => canvas
  ..save()
  ..translate(x, y)
  ..rotate(angle * pi / 180)
  ..translate(-x, -y);

ui.Path _dashed(ui.Path path, String dash) {
  final [on, off] = dash.split(' ').map(double.parse).toList();
  final out = ui.Path();
  for (final m in path.computeMetrics()) {
    for (var at = 0.0; at < m.length; at += on + off) {
      out.addPath(m.extractPath(at, min(at + on, m.length)), ui.Offset.zero);
    }
  }
  return out;
}

final _part = RegExp(r'([A-Za-z])|(-?\d*\.?\d+)');

/// Reads the path language of SVG, as far as the scenes use it.
ui.Path readPath(String d) {
  final out = ui.Path();
  final parts = [for (final m in _part.allMatches(d)) m.group(0)!];
  var i = 0;
  var at = ui.Offset.zero;
  var start = ui.Offset.zero;
  var mirror = ui.Offset.zero;
  var command = 'M';
  double next() => double.parse(parts[i++]);
  while (i < parts.length) {
    if (double.tryParse(parts[i]) == null) {
      command = parts[i++];
    } else if (command == 'M') {
      command = 'L';
    } else if (command == 'm') {
      command = 'l';
    }
    final from = command == command.toLowerCase() ? at : ui.Offset.zero;
    ui.Offset point() => from + ui.Offset(next(), next());
    switch (command.toUpperCase()) {
      case 'M':
        at = start = mirror = point();
        out.moveTo(at.dx, at.dy);
      case 'L':
        at = mirror = point();
        out.lineTo(at.dx, at.dy);
      case 'H':
        at = mirror = ui.Offset(from.dx + next(), at.dy);
        out.lineTo(at.dx, at.dy);
      case 'V':
        at = mirror = ui.Offset(at.dx, from.dy + next());
        out.lineTo(at.dx, at.dy);
      case 'Q' || 'T':
        final by = command.toUpperCase() == 'Q' ? point() : mirror;
        at = point();
        mirror = at * 2 - by;
        out.quadraticBezierTo(by.dx, by.dy, at.dx, at.dy);
      case 'C' || 'S':
        final a = command.toUpperCase() == 'C' ? point() : mirror;
        final b = point();
        at = point();
        mirror = at * 2 - b;
        out.cubicTo(a.dx, a.dy, b.dx, b.dy, at.dx, at.dy);
      case 'Z':
        out.close();
        at = mirror = start;
    }
  }
  return out;
}
