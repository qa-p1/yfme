import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../system/paper_camera.dart';
import '../../ui/pictures.dart';
import 'paper.dart';

/// What the camera sees, with the edges it found.
class LiveStage extends StatelessWidget {
  const LiveStage({
    super.key,
    required this.camera,
    required this.seen,
    required this.light,
    required this.onLight,
  });
  final PaperCamera camera;
  final Corners? seen;
  final bool light;
  final VoidCallback onLight;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final edges = seen;
    return Stack(
      fit: StackFit.expand,
      children: [
        // It fills the frame, and the edges lie on it wherever it is cut off.
        LayoutBuilder(
          builder: (context, box) {
            final shape = camera.shape;
            final wide = box.maxWidth / box.maxHeight > shape;
            final size = wide
                ? Size(box.maxWidth, box.maxWidth / shape)
                : Size(box.maxHeight * shape, box.maxHeight);
            return ClipRect(
              child: OverflowBox(
                minWidth: size.width,
                maxWidth: size.width,
                minHeight: size.height,
                maxHeight: size.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeSemantics(child: camera.view()),
                    if (edges != null) CustomPaint(painter: EdgePainter(edges, p)),
                  ],
                ),
              ),
            );
          },
        ),
        PositionedDirectional(
          start: YfSpace.s,
          bottom: YfSpace.s,
          child: YfPill(
            edges == null ? 'Looking for the paper' : 'Edges found',
            icon: edges == null ? Ph.scan : Ph.check,
            onPicture: true,
          ),
        ),
        PositionedDirectional(
          end: YfSpace.s,
          top: YfSpace.s,
          child: YfIconButton(
            icon: light ? PhFill.lightning : Ph.lightning,
            label: light ? 'Light off' : 'Light on',
            color: p.bg.withValues(alpha: .72),
            onTap: onLight,
          ),
        ),
      ],
    );
  }
}

/// One page that was taken, with its corners to drag.
class ReviewStage extends StatelessWidget {
  const ReviewStage({super.key, required this.page, required this.onChanged, required this.onEnd});
  final TakenPage page;
  final ValueChanged<Corners> onChanged;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final image = Pictures.of(context).at(page.photo);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          // A corner at the very edge of the photo must be in reach.
          padding: const EdgeInsets.all(YfSpace.xl),
          child: Center(
            child: AspectRatio(
              aspectRatio: page.shape,
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  if (image != null)
                    Image(
                      image: ResizeImage.resizeIfNeeded(1600, null, image),
                      fit: BoxFit.fill,
                      excludeFromSemantics: true,
                      gaplessPlayback: true,
                    ),
                  EdgeBox(corners: page.corners, onChanged: onChanged, onEnd: onEnd),
                ],
              ),
            ),
          ),
        ),
        PositionedDirectional(
          start: YfSpace.s,
          bottom: YfSpace.s,
          child: IgnorePointer(
            child: YfPill(
              page.found ? 'Edges found' : 'Drag the corners to the paper',
              icon: page.found ? Ph.check : Ph.cornersOut,
              onPicture: true,
            ),
          ),
        ),
      ],
    );
  }
}
