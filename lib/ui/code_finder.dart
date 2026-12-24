import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The picture of a camera with corners around where a code belongs.
class CodeFinder extends StatelessWidget {
  const CodeFinder({super.key, required this.child, required this.busy});
  final Widget child;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: SizedBox(
        height: 360,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: p.surface),
            Semantics(label: 'Camera, looking for a code', child: child),
            Center(
              child: CustomPaint(
                size: const Size(245, 247),
                painter: _Corners(p.accent),
                child: busy
                    ? SizedBox.square(
                        dimension: 48,
                        child: CircularProgressIndicator(color: p.accent),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    const arm = 39.0;
    const r = Radius.circular(12);
    for (final (x, y, dx, dy, right) in [
      (0.0, 0.0, 1, 1, true),
      (size.width, 0.0, -1, 1, false),
      (size.width, size.height, -1, -1, true),
      (0.0, size.height, 1, -1, false),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + arm * dy)
          ..lineTo(x, y + 12 * dy)
          ..arcToPoint(Offset(x + 12 * dx, y), radius: r, clockwise: right)
          ..lineTo(x + arm * dx, y),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_Corners old) => old.color != color;
}
