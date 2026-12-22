import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// Something on a drawing. All places are parts of its width and height, from 0 to 1, as the core has them.
@immutable
sealed class PenItem {
  const PenItem();

  static PenItem? of(Map<String, Object?> j) => j['text'] is String
      ? PenText(
          str(j['text']),
          at: Offset(real(j['x']), real(j['y'])),
          size: real(j['size']),
          color: str(j['color']),
        )
      : j['points'] is List
      ? PenLine(
          color: str(j['color']),
          width: real(j['width']),
          marker: yes(j['marker']),
          straight: yes(j['straight']),
          points: listOf(j['points'], (p) {
            final x = p is List ? p : const <Object?>[];
            return PenPoint(
              real(x.elementAtOrNull(0)),
              real(x.elementAtOrNull(1)),
              realOr(x.elementAtOrNull(2)) ?? .5,
            );
          }),
        )
      : null;

  Map<String, Object?> toJson();

  /// Where it lies on a sheet of [size].
  Rect box(Size size);
  void paint(Canvas canvas, Size size);

  /// Whether an eraser with this radius touches it at [at].
  bool touches(Offset at, double radius, Size size);
}

/// A place the pen went through, and how hard it was pressed, 0 to 1.
@immutable
class PenPoint {
  const PenPoint(this.x, this.y, [this.p = .5]);
  final double x;
  final double y;
  final double p;
  Offset on(Size s) => Offset(x * s.width, y * s.height);
}

/// A line of the pen or the marker. The core draws the same ones onto pictures and PDFs.
class PenLine extends PenItem {
  const PenLine({
    required this.color,
    required this.width,
    required this.points,
    this.marker = false,
    this.straight = false,
  });

  /// `#rrggbb`.
  final String color;

  /// As a part of the sheet's width.
  final double width;
  final List<PenPoint> points;
  final bool marker;

  /// Goes from point to point as a ruler would, and is not rounded.
  final bool straight;

  /// The outline is dear to work out, and needed again for every frame.
  static final _paths = Expando<(Size, ui.Path)>();

  @override
  Map<String, Object?> toJson() => {
    'color': color,
    'width': _short(width),
    'points': [
      for (final p in points) [_short(p.x), _short(p.y), _short(p.p)],
    ],
    if (marker) 'marker': true,
    if (straight) 'straight': true,
  };

  // Five digits are a tenth of a pixel on a very large picture, and a third of the space.
  static double _short(double x) => (x * 100000).round() / 100000;

  @override
  Rect box(Size size) {
    var r = Rect.fromCircle(center: points.first.on(size), radius: 0);
    for (final p in points) {
      r = r.expandToInclude(Rect.fromCircle(center: p.on(size), radius: 0));
    }
    return r.inflate(width * size.width / 2);
  }

  @override
  bool touches(Offset at, double radius, Size size) {
    final near = radius + width * size.width / 2;
    if (!box(size).inflate(radius).contains(at)) return false;
    if (points.length == 1) return (points.first.on(size) - at).distance <= near;
    for (var i = 1; i < points.length; i++) {
      if (toSegment(at, points[i - 1].on(size), points[i].on(size)) <= near) return true;
    }
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = colorOf(color).withValues(alpha: marker ? .4 : 1)
      ..isAntiAlias = true;
    final w = width * size.width;
    if (straight && points.length > 1) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    var path = _paths[this];
    if (path == null || path.$1 != size) {
      _paths[this] = path = (
        size,
        straight && points.length > 1
            ? (ui.Path()..addPolygon([for (final p in points) p.on(size)], false))
            : _stroke(size, w),
      );
    }
    canvas.drawPath(path.$2, paint);
  }

  ui.Path _stroke(Size size, double w) {
    if (points.length == 1) {
      return ui.Path()..addOval(
        Rect.fromCircle(center: points.first.on(size), radius: w * _radius(points.first.p)),
      );
    }
    final edge = getStroke(
      [for (final p in points) PointVector(p.x * size.width, p.y * size.height, p.p)],
      options: StrokeOptions(
        size: w,
        thinning: .5,
        smoothing: .5,
        streamline: .35,
        simulatePressure: false,
        // As thick as the core draws it: from a fifth of the width to a half.
        easing: (x) => .05 + .6 * x,
        isComplete: true,
      ),
    );
    final out = ui.Path();
    if (edge.isEmpty) return out;
    out.moveTo(edge.first.dx, edge.first.dy);
    for (var i = 1; i < edge.length - 1; i++) {
      final (a, b) = (edge[i], edge[i + 1]);
      out.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    }
    return out..close();
  }

  static double _radius(double p) => .2 + .3 * p.clamp(0, 1);
}

/// Written words on a drawing.
class PenText extends PenItem {
  const PenText(this.text, {required this.at, required this.size, required this.color});
  final String text;

  /// Its upper left corner.
  final Offset at;

  /// How high a letter is, as a part of the sheet's width.
  final double size;
  final String color;

  @override
  Map<String, Object?> toJson() => {
    'text': text,
    'x': at.dx,
    'y': at.dy,
    'size': size,
    'color': color,
  };

  TextPainter _painter(Size s) => TextPainter(
    text: TextSpan(
      text: text,
      style: YfType.title.copyWith(fontSize: max(1, size * s.width), color: colorOf(color)),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: max(20, s.width * (1 - at.dx)));

  @override
  Rect box(Size size) {
    final t = _painter(size);
    final r = Offset(at.dx * size.width, at.dy * size.height) & t.size;
    t.dispose();
    return r;
  }

  @override
  bool touches(Offset at, double radius, Size size) => box(size).inflate(radius).contains(at);

  @override
  void paint(Canvas canvas, Size size) => _painter(size)
    ..paint(canvas, Offset(at.dx * size.width, at.dy * size.height))
    ..dispose();
}

/// `#rrggbb` as a colour. Black when it is none.
Color colorOf(String hex) =>
    Color(0xFF000000 | (int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0));

String hexOf(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// How far [at] is from the line between [a] and [b].
double toSegment(Offset at, Offset a, Offset b) {
  final ab = b - a;
  final n = ab.distanceSquared;
  if (n == 0) return (at - a).distance;
  final t = (((at - a).dx * ab.dx + (at - a).dy * ab.dy) / n).clamp(0.0, 1.0);
  return (at - a - ab * t).distance;
}

/// What the person meant with a line that was held at its end: a straight line, a triangle, a box, a circle, or straight
/// lines with corners. Null when it is none of them.
List<Offset>? shapeOf(List<Offset> drawn) {
  if (drawn.length < 3) return null;
  var box = Rect.fromPoints(drawn.first, drawn.first);
  var way = 0.0;
  for (var i = 1; i < drawn.length; i++) {
    box = box.expandToInclude(Rect.fromPoints(drawn[i], drawn[i]));
    way += (drawn[i] - drawn[i - 1]).distance;
  }
  final large = max(box.width, box.height);
  if (large < 12) return null;
  final closed = (drawn.last - drawn.first).distance < way * .16;
  if (!closed) {
    final corners = _corners(drawn, large * .07);
    return corners.length <= 6 ? corners : null;
  }
  // A circle keeps the same distance from its middle, when it is as wide as it is high.
  final c = box.center;
  final (rx, ry) = (max(box.width / 2, 1), max(box.height / 2, 1));
  var worst = 0.0;
  for (final p in drawn) {
    final r = Offset((p.dx - c.dx) / rx, (p.dy - c.dy) / ry).distance;
    worst = max(worst, (r - 1).abs());
  }
  if (worst < .2) {
    // Nearly as wide as high: a circle.
    final round = (rx - ry).abs() < large * .1;
    final (a, b) = round ? ((rx + ry) / 2, (rx + ry) / 2) : (rx, ry);
    return [
      for (var i = 0; i <= 64; i++)
        c + Offset(cos(i * pi / 32 - pi / 2) * a, sin(i * pi / 32 - pi / 2) * b),
    ];
  }
  // The corner it began at may lie in the middle of a side, so the ring is opened at its farthest point.
  final far = drawn.indexed.reduce((a, b) => (a.$2 - c).distance > (b.$2 - c).distance ? a : b).$1;
  final ring = [...drawn.skip(far), ...drawn.take(far), drawn[far]];
  final corners = _corners(ring, large * .1)..removeLast();
  if (corners.length == 4 && _upright(corners)) {
    double mid(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
    final (xs, ys) = (corners.map((p) => p.dx), corners.map((p) => p.dy));
    final side = Rect.fromLTRB(
      mid(xs.where((x) => x < c.dx)),
      mid(ys.where((y) => y < c.dy)),
      mid(xs.where((x) => x >= c.dx)),
      mid(ys.where((y) => y >= c.dy)),
    );
    return [side.topLeft, side.topRight, side.bottomRight, side.bottomLeft, side.topLeft];
  }
  return corners.length >= 3 && corners.length <= 6 ? [...corners, corners.first] : null;
}

/// Whether four corners stand like those of a box that is not turned.
bool _upright(List<Offset> c) {
  for (var i = 0; i < 4; i++) {
    final d = c[(i + 1) % 4] - c[i];
    final angle = atan2(d.dy.abs(), d.dx.abs());
    if (min(angle, pi / 2 - angle) > .24) return false;
  }
  return true;
}

/// Leaves out every point that lies nearer than [off] to the line between those that stay.
List<Offset> _corners(List<Offset> all, double off) {
  if (all.length < 3) return [...all];
  var (at, worst) = (0, 0.0);
  for (var i = 1; i < all.length - 1; i++) {
    final d = toSegment(all[i], all.first, all.last);
    if (d > worst) (at, worst) = (i, d);
  }
  if (worst <= off) return [all.first, all.last];
  return [
    ..._corners(all.sublist(0, at + 1), off)..removeLast(),
    ..._corners(all.sublist(at), off),
  ];
}

enum PenTool { pen, marker, eraser }

/// A drawing: what is on it, how to go back, and which pen is in the hand.
class PenSheet extends ChangeNotifier {
  PenSheet({List<PenItem> items = const [], this.shape, String? color})
    : _items = [...items],
      color = color ?? hexOf(YfBrand.yfme.light.ink);

  /// Reads the file that lies beside the picture of a drawing.
  factory PenSheet.of(Map<String, Object?> j) => PenSheet(
    shape: realOr(j['shape']),
    items: [for (final x in listOf(j['items'], object)) ?PenItem.of(x)],
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'shape': ?shape,
    'items': [for (final i in _items) i.toJson()],
  };

  /// Width by height. Set when the first line is drawn, from the room there was.
  double? shape;
  List<PenItem> _items;
  final _undo = <List<PenItem>>[];
  final _redo = <List<PenItem>>[];

  PenTool tool = PenTool.pen;
  String color;

  /// Of the pen, as a part of the width of a sheet that is 390 wide.
  double width = 5 / 390;

  List<PenItem> get items => _items;
  Iterable<PenLine> get lines => _items.whereType<PenLine>();
  bool get isEmpty => _items.isEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _set(List<PenItem> next) {
    _undo.add(_items);
    _redo.clear();
    _items = next;
    notifyListeners();
  }

  void add(PenItem i) => _set([..._items, i]);
  void replace(Iterable<PenItem> gone, Iterable<PenItem> came) {
    final out = gone.toSet();
    _set([
      for (final i in _items)
        if (!out.contains(i)) i,
      ...came,
    ]);
  }

  void clear() {
    if (_items.isNotEmpty) _set([]);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_items);
    _items = _undo.removeLast();
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_items);
    _items = _redo.removeLast();
    notifyListeners();
  }

  void use({PenTool? tool, String? color, double? width}) {
    this.tool = tool ?? this.tool;
    this.color = color ?? this.color;
    this.width = width ?? this.width;
    notifyListeners();
  }

  void paint(Canvas canvas, Size size) {
    for (final i in _items) {
      i.paint(canvas, size);
    }
  }
}

/// What pens there are.
final penColors = <(String, Color)>[
  ('Ink', YfBrand.yfme.light.ink),
  ('Purple', YfBrand.yfme.light.accent),
  ('Blue', YfSwatch.cobalt.color),
  ('Green', YfSwatch.pine.color),
  ('Yellow', YfSwatch.sun.color),
  ('Red', YfSwatch.brick.color),
];

const penWidths = <(String, double)>[('Fine', 2.5 / 390), ('Medium', 5 / 390), ('Thick', 10 / 390)];

/// The drawing as a PNG on white paper, [width] pixels wide. On a see-through ground with [paper] off.
Future<List<int>> penPicture(PenSheet s, {int width = 1600, bool paper = true}) async {
  final size = Size(width.toDouble(), (width / (s.shape ?? 1)).roundToDouble().clamp(1, 8000));
  final out = ui.PictureRecorder();
  final canvas = Canvas(out);
  if (paper) canvas.drawRect(Offset.zero & size, Paint()..color = YfBrand.yfme.light.surface);
  s.paint(canvas, size);
  final picture = out.endRecording();
  final image = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
