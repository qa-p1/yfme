import 'dart:math';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import '../system/drag_out.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/thing_body.dart';
import '../ui/thing_picture.dart';
import '../ui/thing_words.dart';

/// Opens a thing at a time in it, and what can be done with it.
void openThing(BuildContext context, Thing t, {int? ms}) =>
    context.push(ms == null ? '/thing/${t.id}' : '/thing/${t.id}?ms=$ms').ignore();
void holdThing(BuildContext context, Thing t) => context.push('/hold/${t.id}').ignore();

/// A grid that gives its tiles one height and as many columns as fit, at least [least].
class TileGrid extends StatelessWidget {
  const TileGrid({
    super.key,
    required this.count,
    required this.tile,
    this.height = 250,
    this.gap = YfSpace.cards,
    this.width = 170,
    this.least = 2,
  });

  final int count;
  final IndexedWidgetBuilder tile;
  final double height;
  final double gap;

  /// The narrowest a tile may be on a wide screen.
  final double width;
  final int least;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final w = box.crossAxisExtent;
      final fit = ((w + gap) / (width + gap)).floor();
      final columns = w < 600 ? least : fit;
      return SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns < least ? least : columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent: height,
        ),
        delegate: SliverChildBuilderDelegate(tile, childCount: count),
      );
    },
  );
}

/// A thing as a picture that fills its tile. What has none shows its words.
class PictureTile extends StatelessWidget {
  const PictureTile(
    this.t, {
    super.key,
    this.radius = YfRadii.primary,
    this.named = false,
    this.ms,
  });

  final Thing t;
  final double radius;

  /// Says what it is where several kinds stand together: `Page`, `Photo`.
  final bool named;

  /// Where to begin when it is opened.
  final int? ms;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final film = t.kind == 'reel' || t.kind == 'video';
    final picture = pictureOf(t);
    final length = t.main?.ms;
    final name = t.name.isEmpty ? nameOfKind(t.kind) : t.name;
    final pill = film
        ? (length == null ? null : YfPill(sayLength(length), icon: Ph.play, onPicture: true))
        : named && t.kind == 'link'
        ? const YfPill('Page', icon: Ph.link, onPicture: true)
        : t.mains.length > 1
        ? YfPill('${t.mains.length}', icon: Ph.images, onPicture: true)
        : named && t.kind == 'photo'
        ? const YfPill('Photo', icon: Ph.image, onPicture: true)
        : null;
    return DragOut(
      things: () => [t.id],
      onHold: () => holdThing(context, t),
      child: YfPress(
        onTap: () => openThing(context, t, ms: ms),
        onLongPress: () => holdThing(context, t),
        radius: radius,
        label: '${nameOfKind(t.kind)}: $name${length == null ? '' : ', ${sayLength(length)}'}',
        child: ExcludeSemantics(
          child: picture != null || film
              ? ThingPicture.of(t, radius: radius, pills: [?pill])
              : Container(
                  padding: const EdgeInsets.all(YfSpace.l),
                  color: p.surface,
                  child: LayoutBuilder(
                    builder: (context, box) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: YfSpace.s,
                      children: [
                        Icon(iconOfKind(t.kind), size: _icon, color: p.accentText),
                        Text(
                          name,
                          maxLines: _lines(
                            context,
                            YfType.strong,
                            box.maxHeight - _icon - 2 * YfSpace.s,
                          ).clamp(1, 2),
                          overflow: TextOverflow.ellipsis,
                          style: YfType.strong.copyWith(color: p.ink),
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              // A line that is cut in half says nothing.
                              final n = _lines(context, YfType.caption, box.maxHeight);
                              if (n < 1) return const SizedBox.shrink();
                              return Text(
                                _words,
                                maxLines: min(n, 6),
                                overflow: TextOverflow.ellipsis,
                                style: YfType.caption.copyWith(color: p.inkSoft),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  static const _icon = 26.0;

  /// How many whole lines of [style] fit in [height].
  static int _lines(BuildContext context, TextStyle style, double height) =>
      (height / (MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1.3)))
          .floor();

  String get _words => t.kind == 'note'
      ? noteLines(t).join('\n')
      : isWifi(t)
      ? wifiLine
      : t.title.isNotEmpty && t.words.isNotEmpty
      ? t.words
      : t.size > 0
      ? sayBytes(t.size)
      : t.link?.host ?? '';
}

/// A thing as a line in a card: its sign, its name and one line about it.
class ThingRow extends StatelessWidget {
  const ThingRow(this.t, {super.key, required this.detail, this.icon});

  final Thing t;
  final String detail;

  /// Null shows what sort of file it is.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return DragOut(
      things: () => [t.id],
      onHold: () => holdThing(context, t),
      child: YfPress(
        onTap: () => openThing(context, t),
        onLongPress: () => holdThing(context, t),
        radius: YfRadii.badge,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            spacing: YfSpace.m,
            children: [
              if (icon != null)
                YfBadge(icon!)
              else if (t.kind == 'folder')
                const YfBadge(Ph.folder, size: FileBadge.size, filled: true)
              else
                FileBadge(t.main?.ext ?? ''),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      t.name.isEmpty ? nameOfKind(t.kind) : t.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    if (detail.isNotEmpty)
                      Text(detail, style: YfType.caption.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
