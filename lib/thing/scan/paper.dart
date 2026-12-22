import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../edit/frame.dart' show HoldsPage;

/// The four corners of a paper as parts of the picture, from the top left on, in the direction of a clock.
typedef Corners = List<Offset>;

const Corners wholePicture = [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)];

/// Reads corners the way the core gives them. Null when it found no paper.
Corners? cornersOf(Object? x) {
  final all = listOf(
    x,
    (p) => switch (p) {
      {'x': final num x, 'y': final num y} => Offset(x.toDouble(), y.toDouble()),
      [final num x, final num y] => Offset(x.toDouble(), y.toDouble()),
      _ => null,
    },
  ).nonNulls.toList();
  return all.length == 4 ? all : null;
}

List<Map<String, double>> cornersJson(Corners c) => [
  for (final p in c) {'x': p.dx, 'y': p.dy},
];

/// A page that was taken: its photo, where the paper is on it, and what was made of it.
@immutable
class TakenPage {
  const TakenPage({
    required this.photo,
    required this.shape,
    required this.corners,
    this.found = true,
    this.made,
  });
  final String photo;

  /// Of the photo, width by height.
  final double shape;
  final Corners corners;

  /// The edges were found, or drawn by hand.
  final bool found;

  /// The paper alone, straight and clean. Null while it is not made yet.
  final String? made;

  TakenPage at(Corners next) => TakenPage(photo: photo, shape: shape, corners: next);
  TakenPage done(String? path) =>
      TakenPage(photo: photo, shape: shape, corners: corners, found: found, made: path);
}

/// Decides when a paper lies still: the same corners [times] in a row. After a page it waits until the paper was moved or
/// changed, so that none is taken twice.
class Steady {
  Steady({this.times = 4});
  final int times;
  Corners? _last;
  Corners? _taken;
  int _same = 0;

  /// How far apart two sightings are at most, as a part of the picture.
  static double _far(Corners a, Corners b) =>
      [for (var i = 0; i < 4; i++) (a[i] - b[i]).distance].reduce(max);

  /// True when the page is to be taken now.
  bool see(Corners? now) {
    final last = _last;
    _last = now;
    if (now == null) {
      _same = 0;
      _taken = null;
      return false;
    }
    if (_taken case final t?) {
      if (_far(t, now) < .12) return false;
      _taken = null;
      _same = 0;
    }
    _same = last != null && _far(last, now) < .015 ? _same + 1 : 0;
    // The first sighting is the start of the time, not a part of it.
    return _same >= times;
  }

  void took() {
    _taken = _last;
    _same = 0;
  }
}

/// The edges of a paper on its picture.
class EdgePainter extends CustomPainter {
  const EdgePainter(this.corners, this.p, {this.handles = false});
  final Corners corners;
  final YfPalette p;
  final bool handles;

  @override
  void paint(Canvas canvas, Size size) {
    final at = [for (final c in corners) Offset(c.dx * size.width, c.dy * size.height)];
    canvas.drawPath(
      Path()..addPolygon(at, true),
      Paint()
        ..color = p.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
    if (!handles) return;
    for (final c in at) {
      canvas
        ..drawCircle(c, 11, Paint()..color = p.bg)
        ..drawCircle(c, 8, Paint()..color = p.accent);
    }
  }

  @override
  bool shouldRepaint(EdgePainter old) =>
      !listEquals(old.corners, corners) || old.p != p || old.handles != handles;
}

/// Drags the corners of a paper. [onEnd] says when a finger let go.
class EdgeBox extends StatefulWidget {
  const EdgeBox({super.key, required this.corners, required this.onChanged, required this.onEnd});
  final Corners corners;
  final ValueChanged<Corners> onChanged;
  final VoidCallback onEnd;

  static const names = ['Top left', 'Top right', 'Bottom right', 'Bottom left'];

  @override
  State<EdgeBox> createState() => _EdgeBoxState();
}

class _EdgeBoxState extends State<EdgeBox> {
  int? _pointer;
  int _corner = 0;
  Offset _off = Offset.zero;

  void _set(int corner, Offset to) => widget.onChanged([
    for (final (i, c) in widget.corners.indexed)
      i == corner ? Offset(to.dx.clamp(0, 1), to.dy.clamp(0, 1)) : c,
  ]);

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    widget.onEnd();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      Offset on(Offset p) => Offset(p.dx / size.width, p.dy / size.height);
      Offset place(Offset c) => Offset(c.dx * size.width, c.dy * size.height);
      return HoldsPage(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            // The nearest corner comes along, from wherever the finger is, so that it does not cover it.
            final far = [for (final c in widget.corners) (place(c) - e.localPosition).distance];
            _corner = far.indexOf(far.reduce(min));
            _off = place(widget.corners[_corner]) - e.localPosition;
          },
          onPointerMove: (e) {
            if (e.pointer == _pointer) _set(_corner, on(e.localPosition + _off));
          },
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: EdgePainter(widget.corners, context.yf, handles: true)),
              ),
              for (final (i, c) in widget.corners.indexed)
                Positioned.fromRect(
                  rect: Rect.fromCenter(
                    center: place(c),
                    width: YfSize.minTap,
                    height: YfSize.minTap,
                  ),
                  child: Semantics(
                    slider: true,
                    label: '${EdgeBox.names[i]} corner. Up and down move it out and in',
                    value: '${(c.dx * 100).round()} across, ${(c.dy * 100).round()} down',
                    increasedValue: 'further out',
                    decreasedValue: 'further in',
                    onIncrease: () => _step(i, 1.05),
                    onDecrease: () => _step(i, .95),
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  /// Away from the middle of the paper, or towards it.
  void _step(int i, double by) {
    final mid = widget.corners.reduce((a, b) => a + b) / 4;
    _set(i, mid + (widget.corners[i] - mid) * by);
    widget.onEnd();
  }
}
