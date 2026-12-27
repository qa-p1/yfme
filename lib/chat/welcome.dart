import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/outside.dart';

/// The welcome, until there is a chat.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  bool _busy = false;

  /// A chat of an earlier yfme lies on this phone.
  bool _before = false;

  @override
  void initState() {
    super.initState();
    _look().ignore();
  }

  Future<void> _look() async {
    final outside = ref.read(outsideProvider);
    final before = (await outside.found()).isNotEmpty || await outside.remembered() != null;
    if (mounted && before) setState(() => _before = true);
  }

  Future<void> _start() async {
    setState(() => _busy = true);
    final done = await ref.run(const Setting('set_up', true));
    if (!mounted) return;
    if (done == null) return setState(() => _busy = false);
    context.go('/first');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final text = [
      // Two lines on every phone: a little smaller on a narrow one.
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          'One chat with yourself,\non every device.',
          style: YfType.display.copyWith(color: p.ink),
        ),
      ),
      const SizedBox(height: YfSpace.blocks),
      Text(
        'Drop reels, photos, files of any size, links and notes. Find them anywhere in seconds. '
        'Free, private, no account.',
        style: YfType.body.copyWith(color: p.inkSoft),
      ),
    ];
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(YfSpace.xl, 26, YfSpace.xl, YfSpace.xxl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: YfWordmark('yfme'),
                          ),
                          const SizedBox(height: YfSpace.blocks),
                          const SizedBox(height: 270, child: ExcludeSemantics(child: _Drawing())),
                          const SizedBox(height: YfSpace.blocks),
                          ...text,
                          const Spacer(),
                          const SizedBox(height: YfSpace.xl),
                          YfPrimaryButton(
                            label: 'Start',
                            icon: Ph.chatCircle,
                            busy: _busy,
                            onTap: _start,
                          ),
                          if (_before) ...[
                            const SizedBox(height: YfSpace.blocks),
                            YfQuietButton(
                              label: 'Bring your chat back',
                              icon: Ph.clockCounterClockwise,
                              onPage: true,
                              onTap: () => context.push('/backup?tab=restore').ignore(),
                            ),
                          ],
                          const SizedBox(height: YfSpace.blocks),
                          YfQuietButton(
                            label: 'I use yfme on another device',
                            icon: Ph.plus,
                            onPage: true,
                            onTap: () => context.push('/pair').ignore(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A phone and a computer with the same messages on them, and one on its way.
class _Drawing extends StatelessWidget {
  const _Drawing();

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _DrawingPainter(context.yf), size: Size.infinite);
}

class _DrawingPainter extends CustomPainter {
  _DrawingPainter(this.p);
  final YfPalette p;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a field of 350 by 300, which fills the width of a phone. In a wider place all of it is shown.
    final (wide, high) = (size.width / 350, size.height / 300);
    final scale = wide > 1.25 ? high : math.max(wide, high);
    canvas
      ..clipRect(Offset.zero & size)
      ..translate((size.width - 350 * scale) / 2, (size.height - 300 * scale) / 2)
      ..scale(scale);
    final pink = YfBrand.yfme.dark.accent;
    final soft = p.accentSoft;
    final stand = Color.lerp(p.line, p.inkFaint, .4)!;
    void box(double x, double y, double w, double h, double r, Color c) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      Paint()..color = c,
    );
    box(38, 58, 120, 190, 22, p.ink);
    box(46, 66, 104, 174, 16, p.surface);
    box(170, 96, 152, 110, 12, p.ink);
    box(178, 104, 136, 94, 6, p.accent);
    box(224, 206, 44, 14, 0, stand);
    box(204, 220, 84, 8, 4, stand);
    box(56, 80, 66, 34, 10, soft);
    box(74, 122, 66, 46, 10, pink);
    canvas.drawPath(
      Path()
        ..moveTo(100, 134)
        ..relativeLineTo(0, 22)
        ..relativeLineTo(18, -11)
        ..close(),
      Paint()..color = YfBrand.yfme.dark.onAccent,
    );
    box(56, 176, 58, 20, 8, soft);
    box(78, 204, 62, 24, 9, p.accent);
    box(190, 118, 60, 30, 8, soft);
    box(232, 156, 70, 30, 8, p.surface);
    final way = Path()
      ..moveTo(150, 40)
      ..quadraticBezierTo(200, 4, 252, 76);
    for (final m in way.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 14) {
        canvas.drawPath(
          m.extractPath(at, at + 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..color = p.accent,
        );
      }
    }
    canvas.drawCircle(const Offset(150, 40), 16, Paint()..color = YfSwatch.apricot.color);
    box(250, 34, 34, 26, 7, pink);
  }

  @override
  bool shouldRepaint(_DrawingPainter old) => old.p != p;
}
