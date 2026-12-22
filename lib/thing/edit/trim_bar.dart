import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../ui/pictures.dart';
import '../../ui/say.dart';
import 'frame.dart';

/// The whole video in small pictures, with a frame around what stays. Its two ends are dragged.
class TrimBar extends StatefulWidget {
  const TrimBar({
    super.key,
    required this.length,
    required this.from,
    required this.to,
    required this.onChanged,
    required this.child,
    this.at,
  });
  final Duration length;
  final Duration from;
  final Duration to;

  /// [moved] is the end that was moved, to show its picture.
  final void Function(Duration from, Duration to, Duration moved) onChanged;

  /// The small pictures, or the waves of a sound.
  final Widget child;

  /// Where it plays now.
  final Duration? at;

  /// Shorter than this is no video.
  static const least = Duration(milliseconds: 500);

  @override
  State<TrimBar> createState() => _TrimBarState();
}

class _TrimBarState extends State<TrimBar> {
  int? _pointer;
  bool _end = false;

  /// How far the finger is from the end it holds.
  double _off = 0;

  int get _all => widget.length.inMicroseconds < 1 ? 1 : widget.length.inMicroseconds;
  double _part(Duration d) => (d.inMicroseconds / _all).clamp(0, 1);

  void _set(bool end, Duration to) {
    final least = widget.length < TrimBar.least * 2 ? widget.length ~/ 2 : TrimBar.least;
    Duration between(Duration d, Duration a, Duration b) => d < a
        ? a
        : d > b
        ? b
        : d;
    final (from, till) = end
        ? (widget.from, between(to, widget.from + least, widget.length))
        : (between(to, Duration.zero, widget.to - least), widget.to);
    widget.onChanged(from, till, end ? till : from);
  }

  Widget _handle(bool end) {
    final now = end ? widget.to : widget.from;
    const step = Duration(seconds: 1);
    return Expanded(
      child: Semantics(
        label: end ? 'End' : 'Start',
        slider: true,
        value: sayLength(now.inMilliseconds),
        increasedValue: sayLength((now + step).inMilliseconds),
        decreasedValue: sayLength((now - step).inMilliseconds),
        onIncrease: () => _set(end, now + step),
        onDecrease: () => _set(end, now - step),
        child: const SizedBox.expand(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final (a, b) = (_part(widget.from), _part(widget.to));
    return SizedBox(
      height: 58,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth;
          return HoldsPage(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                if (_pointer != null) return;
                _pointer = e.pointer;
                final x = e.localPosition.dx;
                // The nearer end, and beyond an end always that one.
                _end = (x - b * wide).abs() < (x - a * wide).abs() || x > b * wide;
                if (x < a * wide) _end = false;
                final off = (_end ? b : a) * wide - x;
                _off = off.abs() < 30 ? off : 0;
                if (_off == 0) _go(x, wide);
              },
              onPointerMove: (e) {
                if (e.pointer == _pointer) _go(e.localPosition.dx, wide);
              },
              onPointerUp: _up,
              onPointerCancel: _up,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(YfRadii.badge),
                      child: ColoredBox(color: p.raised, child: widget.child),
                    ),
                  ),
                  if (widget.at case final at?)
                    Positioned(
                      left: _part(at) * wide - 1,
                      top: 6,
                      bottom: 6,
                      width: 2,
                      child: ColoredBox(color: p.ink),
                    ),
                  Positioned(
                    left: a * wide,
                    width: ((b - a) * wide).clamp(8, wide),
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: p.accent, width: 4),
                        borderRadius: BorderRadius.circular(YfRadii.badge),
                      ),
                    ),
                  ),
                  Positioned.fill(child: Row(children: [_handle(false), _handle(true)])),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _go(double x, double wide) => _set(_end, widget.length * ((x + _off) / wide).clamp(0, 1));

  void _up(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }
}

/// The bar with its times below it. [onChanged] says with `show` which picture is to be seen, when an end was moved.
class TrimPanel extends StatelessWidget {
  const TrimPanel({
    super.key,
    required this.length,
    required this.from,
    required this.to,
    required this.onChanged,
    required this.child,
    this.at,
  });
  final Duration length;
  final Duration from;
  final Duration to;
  final Duration? at;
  final void Function(Duration from, Duration to, {Duration? show}) onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final now = at;
    Widget time(Duration d) =>
        Text(sayLength(d.inMilliseconds), style: YfType.number.copyWith(color: p.ink));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        TrimBar(
          length: length,
          from: from,
          to: to,
          at: now,
          onChanged: (a, b, moved) => onChanged(a, b, show: moved),
          child: child,
        ),
        Row(
          spacing: YfSpace.s,
          children: [
            time(from),
            Expanded(
              child: Text(
                '${sayLength((to - from).inMilliseconds)} kept',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
            time(to),
          ],
        ),
        // On a long one a finger is minutes wide, so an end can also be put where it plays.
        if (now != null && length > const Duration(minutes: 3))
          Row(
            spacing: YfSpace.cards,
            children: [
              Expanded(
                child: YfQuietButton(
                  label: 'Start here',
                  onTap: now < to - TrimBar.least ? () => onChanged(now, to) : null,
                ),
              ),
              Expanded(
                child: YfQuietButton(
                  label: 'End here',
                  onTap: now > from + TrimBar.least ? () => onChanged(from, now) : null,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Small pictures of a video side by side.
class FilmStrip extends StatelessWidget {
  const FilmStrip(this.pictures, {super.key});
  final List<String> pictures;

  /// So many are asked for.
  static const count = 7;

  @override
  Widget build(BuildContext context) {
    final source = Pictures.of(context);
    return ExcludeSemantics(
      child: Row(
        spacing: 1,
        children: [
          for (final file in pictures)
            Expanded(
              child: switch (source.at(file)) {
                final image? => Image(
                  image: image,
                  height: 58,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.expand(),
                ),
                null => const SizedBox.expand(),
              },
            ),
        ],
      ),
    );
  }
}
