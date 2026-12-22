import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../system/film.dart';
import '../../ui/say.dart';
import '../../ui/thing_picture.dart';

/// The video itself: a tap plays and stops it, a drag along its lower edge goes through it.
class FilmStage extends StatelessWidget {
  const FilmStage({
    super.key,
    required this.t,
    required this.file,
    required this.player,
    required this.now,
    required this.at,
    required this.onPlay,
    required this.onSeek,
    required this.onWhole,
    required this.whole,
    this.pills = const [],
  });

  final Thing t;
  final FileRef file;
  final FilmPlayer player;
  final FilmNow now;

  /// Where it stands, also before it was opened.
  final Duration at;
  final VoidCallback onPlay;
  final ValueChanged<Duration> onSeek;

  /// On the whole screen, or back.
  final VoidCallback onWhole;
  final bool whole;
  final List<Widget> pills;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final length = now.length > Duration.zero ? now.length : Duration(milliseconds: file.ms ?? 0);
    final shape = now.shape ?? file.shape ?? 1;
    // A little is cut off a standing video to fill its place. A wide one shows all of itself.
    final fit = !whole && shape > .5 && shape < 1 ? BoxFit.cover : BoxFit.contain;
    final part = length == Duration.zero ? 0.0 : at.inMilliseconds / length.inMilliseconds;
    final still = t.thumb(file);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: p.bg),
        if (still != null)
          ThingPicture(still, kind: 'video', radius: 0, fit: fit, color: Colors.transparent),
        if (now.open) player.view(fit),
        Semantics(
          button: true,
          label: now.playing ? 'Pause' : 'Play',
          onTap: onPlay,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onPlay,
            onDoubleTap: onWhole,
          ),
        ),
        if (now.playing && now.waiting)
          const Center(child: CircularProgressIndicator(strokeWidth: 3))
        else if (!now.playing)
          const IgnorePointer(child: Center(child: PlaySign(size: 76))),
        PositionedDirectional(
          start: 14,
          end: 14,
          bottom: 20,
          child: Row(
            spacing: 6,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: IgnorePointer(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...pills,
                      if (length > Duration.zero)
                        YfPill(
                          '${sayLength(at.inMilliseconds)} of ${sayLength(length.inMilliseconds)}',
                          onPicture: true,
                        ),
                    ],
                  ),
                ),
              ),
              if (now.open) ...[
                YfIconButton(
                  icon: now.sound ? Ph.speakerHigh : Ph.speakerX,
                  label: now.sound ? 'Sound off' : 'Sound on',
                  color: p.bg.withValues(alpha: .72),
                  onTap: () => player.sound(!now.sound).ignore(),
                ),
                YfIconButton(
                  icon: whole ? Ph.cornersIn : Ph.cornersOut,
                  label: whole ? 'Smaller' : 'Whole screen',
                  color: p.bg.withValues(alpha: .72),
                  onTap: onWhole,
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 20,
          child: _Line(part: part.clamp(0, 1).toDouble(), length: length, onSeek: onSeek),
        ),
      ],
    );
  }
}

/// How far it is, five high at the very edge, and wider to touch.
class _Line extends StatelessWidget {
  const _Line({required this.part, required this.length, required this.onSeek});
  final double part;
  final Duration length;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final now = length * part;
    void step(int s) => onSeek(
      Duration(milliseconds: (now.inMilliseconds + s * 1000).clamp(0, length.inMilliseconds)),
    );
    return Semantics(
      slider: true,
      label: 'Place in the video',
      value: sayLength(now.inMilliseconds),
      increasedValue: sayLength(now.inMilliseconds + 5000),
      decreasedValue: sayLength(now.inMilliseconds - 5000),
      onIncrease: () => step(5),
      onDecrease: () => step(-5),
      child: LayoutBuilder(
        builder: (context, box) {
          void go(Offset at) {
            if (length > Duration.zero) onSeek(length * (at.dx / box.maxWidth).clamp(0, 1));
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => go(d.localPosition),
            onHorizontalDragStart: (d) => go(d.localPosition),
            onHorizontalDragUpdate: (d) => go(d.localPosition),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Stack(
                children: [
                  Container(height: 5, color: p.ink.withValues(alpha: .3)),
                  FractionallySizedBox(
                    widthFactor: part,
                    child: Container(height: 5, color: p.accent),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
