import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../ui/pictures.dart';
import '../ui/thing_picture.dart';

/// Words on a picture and where they stand, each number a part of its width or height.
@immutable
class Mark {
  const Mark(this.text, this.box);

  /// From a line of the core's answer to `boxes`.
  static Mark? of(Map<String, Object?> line) {
    final b = listOf(line['box'], real);
    return b.length == 4 ? Mark(str(line['text']), Rect.fromLTWH(b[0], b[1], b[2], b[3])) : null;
  }

  final String text;
  final Rect box;
}

/// One picture. Two fingers, a double tap or the wheel make it larger, and [marks] stay on their words.
class PhotoView extends StatefulWidget {
  const PhotoView({
    super.key,
    required this.thing,
    required this.file,
    this.whole = false,
    this.marks = const [],
    this.picked = const {},
    this.onMark,
    this.onTap,
    this.onZoom,
  });

  final Thing thing;
  final FileRef file;

  /// Shows all of it with bars beside it, instead of filling the place.
  final bool whole;
  final List<Mark> marks;

  /// The positions in [marks] that were chosen.
  final Set<int> picked;
  final ValueChanged<int>? onMark;
  final VoidCallback? onTap;

  /// Told when it becomes larger than its place, and when it fits again.
  final ValueChanged<bool>? onZoom;

  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> {
  final _zoom = TransformationController();
  bool _large = false;
  Offset _at = Offset.zero;

  /// Known once the picture is there. The marks need it to stand on their words.
  Size? _size;
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
    info.dispose();
    if (mounted && size != _size) setState(() => _size = size);
  }, onError: (_, _) {});

  /// More than a screen shows, so that there is something to see when it is made larger, but never the 200 MB that a
  /// large camera's picture takes in memory.
  static const _most = 3200;
  ImageProvider? _image;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final large = _zoom.value.getMaxScaleOnAxis() > 1.02;
      if (large == _large) return;
      setState(() => _large = large);
      widget.onZoom?.call(large);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void didUpdateWidget(PhotoView old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file) _read();
    if (old.whole != widget.whole) _zoom.value = Matrix4.identity();
  }

  void _read() {
    final source = Pictures.of(context)(widget.file);
    _image = source == null
        ? null
        : ResizeImage(source, width: _most, height: _most, policy: ResizeImagePolicy.fit);
    final stream = _image?.resolve(createLocalImageConfiguration(context));
    if (stream?.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream?..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _zoom.dispose();
    super.dispose();
  }

  void _twice() {
    HapticFeedback.selectionClick().ignore();
    if (_large) {
      _zoom.value = Matrix4.identity();
      return;
    }
    const by = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-_at.dx * (by - 1), -_at.dy * (by - 1), 0, 1)
      ..scaleByDouble(by, by, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final image = _image;
    final small = pictureOf(widget.thing);
    final under = widget.thing.mains.length == 1 && small != null ? small : widget.file;
    return Semantics(
      image: true,
      label: widget.thing.name,
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTapDown: (d) => _at = d.localPosition,
        onDoubleTap: _twice,
        child: InteractiveViewer(
          transformationController: _zoom,
          maxScale: 8,
          panEnabled: _large,
          trackpadScrollCausesScale: false,
          child: size == null || image == null
              // The small picture is there at once and shows while the large one is read, or when it never comes.
              ? ThingPicture(
                  under,
                  kind: 'photo',
                  radius: 0,
                  fit: widget.whole ? BoxFit.contain : BoxFit.cover,
                )
              : SizedBox.expand(
                  child: FittedBox(
                    fit: widget.whole ? BoxFit.contain : BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox.fromSize(
                      size: size,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image(image: image, fit: BoxFit.fill, excludeFromSemantics: true),
                          for (final (i, m) in widget.marks.indexed) _mark(i, m, size),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _mark(int i, Mark m, Size size) {
    // A little air around the words. In parts of the picture, so it is the same on a small and a large one.
    final air = size.shortestSide * .014;
    final r = Rect.fromLTWH(
      m.box.left * size.width,
      m.box.top * size.height,
      m.box.width * size.width,
      m.box.height * size.height,
    ).inflate(air);
    final on = widget.picked.contains(i);
    final tap = widget.onMark;
    return Positioned.fromRect(
      rect: r,
      child: Semantics(
        button: tap != null,
        selected: on,
        label: m.text,
        child: GestureDetector(
          onTap: tap == null ? null : () => tap(i),
          child: CustomPaint(painter: _Marker(air, on: on)),
        ),
      ),
    );
  }
}

/// A marker pen: the words stay dark under it.
class _Marker extends CustomPainter {
  const _Marker(this.air, {required this.on});
  final double air;
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = YfBrand.yfme.light;
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(air * 2));
    canvas.drawRRect(
      shape,
      Paint()
        ..color = on ? YfBrand.yfme.dark.accent : pen.accentSoft
        ..blendMode = BlendMode.multiply,
    );
    if (!on) return;
    canvas.drawRRect(
      shape,
      Paint()
        ..color = pen.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = air / 2,
    );
  }

  @override
  bool shouldRepaint(_Marker old) => old.on != on || old.air != air;
}

/// Lets a mouse drag from one picture to the next, as a finger does.
class AnyDrag extends MaterialScrollBehavior {
  const AnyDrag();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
