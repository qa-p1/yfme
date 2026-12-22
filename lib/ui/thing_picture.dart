import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'kind.dart';
import 'pictures.dart';

/// The small picture of a file in round corners. While it loads there is a quiet field, and when there is none the icon
/// of the kind. [pills] lie on its lower edge, and [play] puts the sign of a video on it.
class ThingPicture extends StatelessWidget {
  const ThingPicture(
    this.file, {
    super.key,
    this.kind = 'file',
    this.width,
    this.height,
    this.radius = YfRadii.primary,
    this.fit = BoxFit.cover,
    this.color,
    this.pills = const [],
    this.play = false,
  });

  /// The picture a list shows for a thing: its small one, or the thing itself when that is a picture.
  factory ThingPicture.of(
    Thing t, {
    Key? key,
    double? width,
    double? height,
    double radius = YfRadii.primary,
    Color? color,
    List<Widget> pills = const [],
    bool play = false,
  }) => ThingPicture(
    pictureOf(t),
    key: key,
    kind: t.kind,
    width: width,
    height: height,
    radius: radius,
    color: color,
    pills: pills,
    play: play,
  );

  final FileRef? file;
  final String kind;
  final double? width;
  final double? height;
  final double radius;
  final BoxFit fit;

  /// What is behind the icon, and there while the picture loads.
  final Color? color;
  final List<Widget> pills;
  final bool play;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final f = file;
    final image = f == null ? null : Pictures.of(context)(f);
    final icon = Center(
      child: LayoutBuilder(
        builder: (_, box) => Icon(
          iconOfKind(kind),
          size: (box.biggest.shortestSide * .42).clamp(18, 56),
          color: p.accentText,
        ),
      ),
    );
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color ?? p.accentSoft,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image == null)
            icon
          else
            Image(
              image: _small(context, image, f!),
              fit: fit,
              excludeFromSemantics: true,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => icon,
              frameBuilder: (_, child, frame, now) => now || context.yfCalm
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: YfMotion.quick,
                      child: child,
                    ),
            ),
          if (play) const Center(child: PlaySign()),
          if (pills.isNotEmpty)
            PositionedDirectional(
              start: YfSpace.s,
              end: YfSpace.s,
              bottom: YfSpace.s,
              child: Wrap(spacing: 6, runSpacing: 6, children: pills),
            ),
        ],
      ),
    );
  }

  /// A photo of the camera is far larger than its place on the screen. Read only as much of it as shows.
  ImageProvider _small(BuildContext context, ImageProvider image, FileRef f) {
    final edge = (width ?? height ?? 0) > (height ?? 0) ? width! : height ?? 0;
    final want = edge * MediaQuery.devicePixelRatioOf(context) * 1.5;
    if (f.role == 'thumb' || want == 0 || (f.w ?? 0) <= want) return image;
    return ResizeImage(image, width: want.round());
  }
}

/// The picture a list shows for [t], or null.
FileRef? pictureOf(Thing t) =>
    t.thumb() ?? t.mains.where((f) => f.mime.startsWith('image/')).firstOrNull;

/// A round, dark triangle: this plays.
class PlaySign extends StatelessWidget {
  const PlaySign({super.key, this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: YfBrand.yfme.dark.bg.withValues(alpha: .72),
        shape: BoxShape.circle,
      ),
      child: Icon(PhFill.play, size: size * .45, color: YfSwatch.night.on),
    ),
  );
}
