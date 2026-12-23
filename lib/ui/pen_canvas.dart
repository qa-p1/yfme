import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent, kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'pen.dart';

/// A sheet to draw on with a finger, a mouse or a pen. Once a pen was seen, fingers and the palm only move the sheet.
/// Two fingers make it larger. A line that is held at its end becomes the straight shape it was meant to be.
class PenCanvas extends StatefulWidget {
  const PenCanvas({
    super.key,
    required this.sheet,
    this.under,
    this.dots = true,
    this.label = 'Drawing',
    this.radius = YfRadii.sheet,
    this.onStart,
    this.fill = true,
  });

  final PenSheet sheet;

  /// Lies below the lines: a photo, or the page of a PDF.
  final Widget? under;
  final bool dots;
  final String label;
  final double radius;

  /// A line begins.
  final VoidCallback? onStart;

  /// White paper behind it.
  final bool fill;

  @override
  State<PenCanvas> createState() => _PenCanvasState();
}

class _PenCanvasState extends State<PenCanvas> {
  static const _hold = Duration(milliseconds: 550);

  bool _penSeen = false;
  int? _pointer;
  final _touches = <int, Offset>{};
  List<PenPoint> _points = [];
  bool _straight = false;
  Timer? _still;
  Offset? _stillAt;
  Offset? _rubbed;
  final _erased = <PenItem>{};

  /// How the sheet is moved and made larger.
  double _zoom = 1;
  Offset _shift = Offset.zero;
  bool _moving = false;

  PenSheet get s => widget.sheet;

  @override
  void dispose() {
    _still?.cancel();
    super.dispose();
  }

  Offset _on(Offset screen) => (screen - _shift) / _zoom;

  static double _press(PointerEvent e) {
    if (e.kind != PointerDeviceKind.stylus && e.kind != PointerDeviceKind.invertedStylus) return .5;
    final room = e.pressureMax - e.pressureMin;
    // Light strokes stay visible, and a normal one is a medium one.
    return room <= 0 ? .5 : ((e.pressure - e.pressureMin) / room).clamp(.05, 1).toDouble();
  }

  void _down(PointerDownEvent e, Size size) {
    final pen = e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;
    if (pen) _penSeen = true;
    if (e.kind == PointerDeviceKind.touch) {
      _touches[e.pointer] = e.localPosition;
      if (_touches.length > 1 || _penSeen) {
        // The second finger: it was no line, the sheet is being moved.
        if (_pointer != null && _touches.containsKey(_pointer)) _forget();
        _moving = true;
        return;
      }
    }
    if (_pointer != null || _moving) return;
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton) return;
    widget.onStart?.call();
    _pointer = e.pointer;
    _erased.clear();
    _straight = false;
    _points = [];
    _move(e, size);
  }

  bool get _erasing => s.tool == PenTool.eraser;

  void _move(PointerEvent e, Size size) {
    if (_moving && _touches.containsKey(e.pointer)) return _slide(e, size);
    if (e.pointer != _pointer) return;
    final at = _on(e.localPosition);
    if (_erasing || e.kind == PointerDeviceKind.invertedStylus) {
      // A fast hand is seen only here and there, so the way between counts too.
      final from = _rubbed ?? at;
      _rubbed = at;
      final steps = ((at - from).distance / (6 / _zoom)).ceil().clamp(1, 200);
      final hit = {
        for (final i in s.items)
          if (!_erased.contains(i) &&
              [for (var n = 0; n <= steps; n++) Offset.lerp(from, at, n / steps)!]
                  .any((o) => i.touches(o, 10 / _zoom, size)))
            i,
      };
      if (hit.isNotEmpty) setState(() => _erased.addAll(hit));
      return;
    }
    if (_straight) return;
    final p = PenPoint(at.dx / size.width, at.dy / size.height, _press(e));
    final last = _points.lastOrNull;
    if (last != null && (last.on(size) - at).distance < .6 / _zoom) return;
    setState(() => _points.add(p));
    if (_stillAt == null || (_stillAt! - at).distance > 5 / _zoom) {
      _stillAt = at;
      _still?.cancel();
      _still = Timer(_hold, () => _held(size));
    }
  }

  /// The pen rests: what was drawn becomes the shape it looks like.
  void _held(Size size) {
    if (_pointer == null || _straight || _erasing) return;
    final made = shapeOf([for (final p in _points) p.on(size)]);
    if (made == null) return;
    HapticFeedback.mediumImpact().ignore();
    setState(() {
      _straight = true;
      _points = [for (final o in made) PenPoint(o.dx / size.width, o.dy / size.height)];
    });
  }

  void _up(PointerEvent e, Size size) {
    _touches.remove(e.pointer);
    if (_touches.isEmpty) _moving = false;
    if (e.pointer != _pointer) return;
    final (points, erased) = (_points, {..._erased});
    final line = _line;
    _forget();
    if (erased.isNotEmpty) {
      s.replace(erased, const []);
    } else if (points.isNotEmpty && line != null) {
      s.shape ??= size.aspectRatio;
      s.add(line);
    }
  }

  void _forget() {
    _still?.cancel();
    _stillAt = _rubbed = null;
    _pointer = null;
    if (mounted) {
      setState(() {
        _points = [];
        _erased.clear();
        _straight = false;
      });
    }
  }

  PenLine? get _line => _points.isEmpty
      ? null
      : PenLine(
          color: s.color,
          width: s.width * (s.tool == PenTool.marker ? 4 : 1),
          marker: s.tool == PenTool.marker,
          straight: _straight,
          points: [..._points],
        );

  void _slide(PointerEvent e, Size size) {
    final before = Map.of(_touches);
    _touches[e.pointer] = e.localPosition;
    Offset mid(Iterable<Offset> all) => all.reduce((a, b) => a + b) / all.length.toDouble();
    double wide(Map<int, Offset> m) => m.length < 2
        ? 1
        : (m.values.first - m.values.elementAt(1)).distance.clamp(1, double.infinity);
    final (a, b) = (mid(before.values), mid(_touches.values));
    setState(() => _place(a, b, _zoom * wide(_touches) / wide(before), size));
  }

  /// What was below [from] is below [to] now, [zoom] times as large.
  void _place(Offset from, Offset to, double zoom, Size size) {
    final next = zoom.clamp(1.0, 8.0);
    final at = (from - _shift) / _zoom;
    final shift = to - at * next;
    _zoom = next;
    _shift = Offset(
      shift.dx.clamp(size.width * (1 - next), 0),
      shift.dy.clamp(size.height * (1 - next), 0),
    );
  }

  void _wheel(PointerSignalEvent e, Size size) {
    if (e is! PointerScrollEvent) return;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    setState(
      () => ctrl
          ? _place(
              e.localPosition,
              e.localPosition,
              _zoom * (e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15),
              size,
            )
          : _place(e.localPosition, e.localPosition - e.scrollDelta, _zoom, size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paper = YfBrand.yfme.light;
    return Semantics(
      label: widget.label,
      image: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _down(e, size),
              onPointerMove: (e) => _move(e, size),
              onPointerUp: (e) => _up(e, size),
              onPointerCancel: (e) {
                _touches.remove(e.pointer);
                if (_touches.isEmpty) _moving = false;
                if (e.pointer == _pointer) _forget();
              },
              onPointerSignal: (e) => _wheel(e, size),
              // Nothing around it scrolls or goes back while a line is drawn.
              child: GestureDetector(
                onPanStart: (_) {},
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(widget.radius),
                  child: ColoredBox(
                    color: widget.fill ? paper.surface : Colors.transparent,
                    child: Transform(
                      transform: Matrix4.translationValues(_shift.dx, _shift.dy, 0)
                        ..scaleByDouble(_zoom, _zoom, 1, 1),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ?widget.under,
                          if (widget.dots) CustomPaint(painter: _Dots(paper.line)),
                          ListenableBuilder(
                            listenable: s,
                            builder: (_, _) => RepaintBoundary(
                              child: CustomPaint(painter: _Items(s.items, {..._erased})),
                            ),
                          ),
                          CustomPaint(painter: _Now(_line)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Dots extends CustomPainter {
  const _Dots(this.color);
  final Color color;
  static const _gap = 40.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = _gap / 2; x < size.width; x += _gap) {
      for (var y = _gap * .75; y < size.height; y += _gap) {
        canvas.drawCircle(Offset(x, y), 1.5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

class _Items extends CustomPainter {
  const _Items(this.items, this.gone);
  final List<PenItem> items;
  final Set<PenItem> gone;

  @override
  void paint(Canvas canvas, Size size) {
    for (final i in items) {
      if (!gone.contains(i)) i.paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_Items old) => !identical(old.items, items) || old.gone.length != gone.length;
}

class _Now extends CustomPainter {
  const _Now(this.line);
  final PenLine? line;

  @override
  void paint(Canvas canvas, Size size) => line?.paint(canvas, size);

  @override
  bool shouldRepaint(_Now old) => old.line != line;
}

/// The pens above a sheet: pen, marker and eraser. A second tap on the one in use, or the first on another, shows its
/// colours in [PenColors].
class PenButtons extends StatelessWidget {
  const PenButtons({super.key, required this.sheet, required this.onPick});
  final PenSheet sheet;
  final ValueChanged<PenTool> onPick;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sheet,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        for (final (tool, icon, label) in const [
          (PenTool.pen, Ph.penNib, 'Pen'),
          (PenTool.marker, Ph.highlighter, 'Marker'),
          (PenTool.eraser, Ph.eraser, 'Eraser'),
        ])
          Semantics(
            selected: sheet.tool == tool,
            child: YfIconButton(
              icon: icon,
              label: label,
              filled: sheet.tool == tool,
              onTap: () => onPick(tool),
            ),
          ),
      ],
    ),
  );
}

/// Colours and widths to pick from.
class PenColors extends StatelessWidget {
  const PenColors({super.key, required this.sheet, this.color});
  final PenSheet sheet;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return ListenableBuilder(
      listenable: sheet,
      builder: (context, _) => Material(
        color: color ?? p.raised,
        borderRadius: BorderRadius.circular(YfRadii.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: YfSpace.xs),
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (name, c) in penColors)
                _Choice(
                  label: name,
                  on: sheet.color == hexOf(c),
                  onTap: () => sheet.use(color: hexOf(c)),
                  // Ink on the dark panel shows only by its edge.
                  child: _dot(c, 26, p.inkFaint),
                ),
              for (final (name, w) in penWidths)
                _Choice(
                  label: name,
                  on: sheet.width == w,
                  onTap: () => sheet.use(width: w),
                  child: _dot(p.ink, 5 + w * 390 * 1.2, null),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _dot(Color c, double size, Color? edge) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: c,
      shape: BoxShape.circle,
      border: edge == null ? null : Border.all(color: edge),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.on, required this.onTap, required this.child});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => YfPress(
    onTap: onTap,
    label: label,
    selected: on,
    radius: YfSize.minTap / 2,
    child: Container(
      width: YfSize.minTap,
      height: YfSize.minTap,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: on ? context.yf.accent : Colors.transparent, width: 2.5),
      ),
      child: child,
    ),
  );
}
