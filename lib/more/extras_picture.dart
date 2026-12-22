import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';

/// How it looks on a phone: the bubble with the last copy, or the widgets.
class ExtrasPicture extends ConsumerWidget {
  const ExtrasPicture({super.key, required this.android});
  final bool android;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ClipRRect(
    borderRadius: BorderRadius.circular(YfRadii.picture),
    child: CustomPaint(
      painter: _Hills(context.yf.accent),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 230),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 150, 16, 16),
            child: android ? const _Bubble() : const _Widgets(),
          ),
        ),
      ),
    ),
  );
}

class _Bubble extends ConsumerWidget {
  const _Bubble();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final night = YfBrand.yfme.dark;
    final copy = ref.now((s) {
      final c = s.clip;
      if (c == null || c.text.trim().isEmpty) return 'What you copy anywhere shows here';
      final by = c.by == s.me.id ? 'You' : s.nameOf(c.by);
      return '$by copied “${c.text.trim()}”';
    });
    return Row(
      spacing: YfSpace.cards,
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(YfRadii.primary),
            ),
            child: Text(
              copy,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: YfType.strong.copyWith(color: p.ink),
            ),
          ),
        ),
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(color: night.bg, shape: BoxShape.circle),
          child: Icon(PhFill.chatCircle, size: 28, color: night.accent),
        ),
      ],
    );
  }
}

class _Widgets extends StatelessWidget {
  const _Widgets();

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Row(
      spacing: YfSpace.s,
      children: [
        for (final (icon, label) in const [
          (Ph.plus, 'Drop'),
          (Ph.magnifyingGlass, 'Find'),
          (Ph.microphone, 'Record'),
        ])
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(YfSpace.m),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(YfRadii.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 22,
                children: [
                  Icon(icon, size: 24, color: p.accent),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.strong.copyWith(color: p.ink),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A Home Screen's picture: hills at sunrise.
class _Hills extends CustomPainter {
  const _Hills(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    final snow = Color.lerp(YfSwatch.apricot.color, YfSwatch.plum.on, .85)!;
    final hill = Color.lerp(YfSwatch.plum.color, YfSwatch.brick.color, .32)!;
    void shape(Color c, List<(double, double)> at) {
      final path = Path()..moveTo(at.first.$1 * w, at.first.$2 * h);
      for (final (x, y) in at.skip(1)) {
        path.lineTo(x * w, y * h);
      }
      canvas.drawPath(path..close(), Paint()..color = c);
    }

    canvas
      ..drawRect(Offset.zero & size, Paint()..color = YfSwatch.apricot.color)
      ..drawCircle(
        Offset(.7 * w, .02 * h),
        40,
        Paint()..color = Color.lerp(YfSwatch.sun.color, YfSwatch.plum.on, .35)!,
      );
    shape(hill, [(0, .72), (.275, .12), (.475, .5), (.7, .04), (1, .64), (1, 1), (0, 1)]);
    shape(snow, [(.275, .12), (.35, .28), (.29, .24), (.25, .31), (.21, .27)]);
    shape(snow, [(.7, .04), (.795, .23), (.72, .2), (.66, .27), (.615, .21)]);
    canvas.drawPath(
      Path()
        ..moveTo(0, .92 * h)
        ..quadraticBezierTo(.3 * w, .74 * h, .62 * w, .9 * h)
        ..quadraticBezierTo(.82 * w, h, w, .82 * h)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      Paint()..color = YfSwatch.plum.color,
    );
  }

  @override
  bool shouldRepaint(_Hills old) => old.accent != accent;
}
