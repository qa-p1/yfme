import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A sound as bars, [part] of it heard already. With [onSeek] a tap or a drag goes to a place in it.
class SoundWave extends StatelessWidget {
  const SoundWave({
    super.key,
    required this.levels,
    this.part = 1,
    this.height = 34,
    this.bar = 4,
    this.onSeek,
    this.label = 'Place in the sound',
  });

  /// Each 0 to 1. The more there are, the thinner they stand.
  final List<double> levels;

  /// How much of it is behind, 0 to 1.
  final double part;
  final double height;

  /// The most a bar is wide.
  final double bar;
  final ValueChanged<double>? onSeek;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final wave = CustomPaint(
      size: Size(double.infinity, height),
      painter: _Wave(levels, part.clamp(0, 1).toDouble(), bar, p.accent, p.line),
    );
    final seek = onSeek;
    if (seek == null) return ExcludeSemantics(child: wave);
    String say(double x) => '${(x.clamp(0, 1) * 100).round()} percent';
    return LayoutBuilder(
      builder: (_, box) {
        void go(Offset at) => seek((at.dx / box.maxWidth).clamp(0, 1).toDouble());
        return Semantics(
          slider: true,
          label: label,
          value: say(part),
          increasedValue: say(part + .1),
          decreasedValue: say(part - .1),
          onIncrease: () => seek((part + .1).clamp(0, 1).toDouble()),
          onDecrease: () => seek((part - .1).clamp(0, 1).toDouble()),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) => go(d.localPosition),
            onHorizontalDragUpdate: (d) => go(d.localPosition),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: YfSize.minTap),
              child: Center(child: wave),
            ),
          ),
        );
      },
    );
  }
}

class _Wave extends CustomPainter {
  _Wave(this.levels, this.part, this.most, this.heard, this.rest);

  final List<double> levels;
  final double part;
  final double most;
  final Color heard;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;
    const gap = 3.0;
    final n = levels.length;
    final w = ((size.width - gap * (n - 1)) / n).clamp(1.0, most);
    final step = n == 1 ? 0.0 : (w == most ? w + gap : (size.width - w) / (n - 1));
    final heardTo = (part * n).round();
    for (var i = 0; i < n; i++) {
      final h = (levels[i].clamp(0.0, 1.0) * size.height).clamp(w, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * step, (size.height - h) / 2, w, h),
          Radius.circular(w / 2),
        ),
        Paint()..color = i < heardTo ? heard : rest,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) =>
      old.part != part || old.levels != levels || old.heard != heard || old.rest != rest;
}
