import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'say.dart';
import 'thing_picture.dart';

/// One result of a search: its picture, its name, and why it was found, with the found words marked.
class HitRow extends StatelessWidget {
  const HitRow(this.hit, {super.key, required this.onTap, this.onHold, this.searched = ''});

  final Hit hit;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  /// The words that were looked for, for what only means the same.
  final String searched;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = hit.thing;
    final (icon, start, end) = whyFound(hit, searched);
    final soft = YfType.caption.copyWith(color: p.inkSoft);
    return YfPress(
      onTap: onTap,
      onLongPress: onHold,
      radius: YfRadii.primary,
      child: Row(
        spacing: YfSpace.m,
        children: [
          ThingPicture.of(t, width: 72, height: 72, radius: YfRadii.quiet),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  t.name.isEmpty ? 'Without a name' : t.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                Row(
                  spacing: 5,
                  children: [
                    Icon(icon, size: 15, color: p.inkSoft),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '$start${hit.before}'),
                            if (hit.match.isNotEmpty)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: _Mark(hit.match),
                              ),
                            TextSpan(text: '${hit.after}$end'),
                          ],
                        ),
                        semanticsLabel: '$start${hit.before}${hit.match}${hit.after}$end',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: soft,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The icon and the words around a hit: `Said at 0:06: “` … `”`.
(IconData, String, String) whyFound(Hit hit, [String searched = '']) {
  final t = hit.thing;
  return switch (hit.field) {
    'said' when hit.ms != null => (Ph.speakerHigh, 'Said at ${sayLength(hit.ms!)}: “', '”'),
    'said' => (Ph.speakerHigh, 'Said: “', '”'),
    'read' => switch (t.kind) {
      'link' => (Ph.link, 'In the page: “', '”'),
      'photo' || 'scan' || 'drawing' => (Ph.textAa, 'In the photo: “', '”'),
      _ => (Ph.textAa, 'In the file: “', '”'),
    },
    'caption' => (Ph.closedCaptioning, 'In the caption: “', '”'),
    'note' => (Ph.note, 'Your note: “', '”'),
    'text' => (Ph.note, '', ''),
    'meaning' => (
      Ph.sparkle,
      searched.isEmpty ? 'It means the same' : 'Never says $searched, but it’s about it',
      '',
    ),
    'picture' || 'maybe' => (Ph.sparkle, 'Found by what’s in the picture', ''),
    'title' => (Ph.textT, '', ''),
    _ => (Ph.clock, sayDay(t.at), ''),
  };
}

class _Mark extends StatelessWidget {
  const _Mark(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(YfSpace.xs),
      ),
      child: Text(
        text,
        // The text around it scales it already.
        textScaler: TextScaler.noScaling,
        style: YfType.caption.copyWith(color: p.accentText),
      ),
    );
  }
}
