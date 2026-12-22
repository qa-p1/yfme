import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'frame.dart';

/// A frame on a picture: its corners are dragged, and from its middle all of it is moved. [value] is a part of the
/// picture, from 0 to 1. [dim] darkens what is outside.
class CropBox extends StatefulWidget {
  const CropBox({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'The part that stays',
    this.dim = true,
  });
  final Rect value;
  final ValueChanged<Rect> onChanged;
  final String label;
  final bool dim;

  static const all = Rect.fromLTWH(0, 0, 1, 1);

  @override
  State<CropBox> createState() => _CropBoxState();
}

class _CropBoxState extends State<CropBox> {
  static const _least = .06;
  int? _pointer;

  /// Which edges move: -1 left or top, 1 right or bottom, 0 none. Both 0 moves all of it.
  (int, int)? _edges;
  Offset _from = Offset.zero;
  Rect _start = CropBox.all;

  void _down(PointerDownEvent e, Size size) {
    if (_pointer != null) return;
    final r = widget.value;
    final at = e.localPosition;
    final box = Rect.fromLTRB(
      r.left * size.width,
      r.top * size.height,
      r.right * size.width,
      r.bottom * size.height,
    );
    // A small frame leaves room in its middle to move it.
    final (rx, ry) = (min(28.0, box.width / 3), min(28.0, box.height / 3));
    int near(double x, double a, double b, double reach) {
      if ((x - a).abs() <= max(reach, a - x)) return -1;
      if ((x - b).abs() <= max(reach, x - b)) return 1;
      return 0;
    }

    _pointer = e.pointer;
    _from = at;
    _start = r;
    _edges = (near(at.dx, box.left, box.right, rx), near(at.dy, box.top, box.bottom, ry));
  }

  void _move(PointerMoveEvent e, Size size) {
    final edges = _edges;
    if (e.pointer != _pointer || edges == null) return;
    final by = Offset(
      (e.localPosition.dx - _from.dx) / size.width,
      (e.localPosition.dy - _from.dy) / size.height,
    );
    var (l, t, r, b) = (_start.left, _start.top, _start.right, _start.bottom);
    if (edges == (0, 0)) {
      final dx = by.dx.clamp(-l, 1 - r);
      final dy = by.dy.clamp(-t, 1 - b);
      (l, t, r, b) = (l + dx, t + dy, r + dx, b + dy);
    } else {
      if (edges.$1 < 0) l = (l + by.dx).clamp(0, r - _least);
      if (edges.$1 > 0) r = (r + by.dx).clamp(l + _least, 1);
      if (edges.$2 < 0) t = (t + by.dy).clamp(0, b - _least);
      if (edges.$2 > 0) b = (b + by.dy).clamp(t + _least, 1);
    }
    widget.onChanged(Rect.fromLTRB(l, t, r, b));
  }

  void _up(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = _edges = null;
  }

  /// For whoever cannot drag: smaller or larger around its middle.
  void _by(double x) {
    final r = widget.value;
    final (w, h) = ((r.width + x).clamp(_least, 1.0), (r.height + x).clamp(_least, 1.0));
    widget.onChanged(
      Rect.fromLTWH(
        (r.center.dx - w / 2).clamp(0, 1 - w),
        (r.center.dy - h / 2).clamp(0, 1 - h),
        w,
        h,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      String say(double x) => '${(x.clamp(0, 1) * 100).round()} percent';
      return Semantics(
        label: widget.label,
        slider: true,
        value: say(widget.value.width),
        increasedValue: say(widget.value.width + .1),
        decreasedValue: say(widget.value.width - .1),
        onIncrease: () => _by(.1),
        onDecrease: () => _by(-.1),
        child: HoldsPage(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _down(e, size),
            onPointerMove: (e) => _move(e, size),
            onPointerUp: _up,
            onPointerCancel: _up,
            child: CustomPaint(
              size: size,
              painter: CropFrame(widget.value, context.yf, dim: widget.dim),
            ),
          ),
        ),
      );
    },
  );
}

class CropFrame extends CustomPainter {
  const CropFrame(this.part, this.p, {this.dim = true, this.handles = true});
  final Rect part;
  final YfPalette p;
  final bool dim;
  final bool handles;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(
      part.left * size.width,
      part.top * size.height,
      part.right * size.width,
      part.bottom * size.height,
    );
    if (dim) {
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          Path()..addRect(r),
        ),
        Paint()..color = p.bg.withValues(alpha: .72),
      );
    }
    final line = Paint()
      ..color = p.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(r, line);
    if (!handles) return;
    final arm = min(22.0, min(r.width, r.height) / 3);
    final thick = Paint()
      ..color = p.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    for (final (c, x, y) in [
      (r.topLeft, 1, 1),
      (r.topRight, -1, 1),
      (r.bottomLeft, 1, -1),
      (r.bottomRight, -1, -1),
    ]) {
      canvas
        ..drawLine(c, c + Offset(arm * x, 0), thick)
        ..drawLine(c, c + Offset(0, arm * y), thick);
    }
  }

  @override
  bool shouldRepaint(CropFrame old) =>
      old.part != part || old.p != p || old.dim != dim || old.handles != handles;
}
