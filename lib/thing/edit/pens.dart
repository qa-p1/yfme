import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import 'frame.dart';

/// What is on a sheet, without a way to draw. [count] changes when something came or went.
class SheetPainter extends CustomPainter {
  const SheetPainter(this.sheet, this.count);
  final PenSheet sheet;
  final int count;

  @override
  void paint(Canvas canvas, Size size) => sheet.paint(canvas, size);

  @override
  bool shouldRepaint(SheetPainter old) => old.sheet != sheet || old.count != count;
}

/// The panel below while drawing on something.
class DrawPanel extends StatelessWidget {
  const DrawPanel({super.key, required this.sheet, this.what = 'the picture'});
  final PenSheet sheet;
  final String what;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: YfSpace.m,
    children: [
      PanelText('Draw on $what with your finger or pen'),
      PenButtons(
        sheet: sheet,
        onPick: (t) => sheet.use(tool: t),
      ),
      PenColors(sheet: sheet, color: context.yf.surface),
    ],
  );
}
