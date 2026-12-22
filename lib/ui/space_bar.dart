import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';

/// What `storage` answers, in the four parts that add up to all that is used here.
List<(String, int, Color)> spaceParts(Map<String, Object?> storage, YfPalette p) {
  final kinds = object(storage['kinds']);
  int of(List<String> names) => names.fold(0, (n, k) => n + whole(object(kinds[k])['bytes']));
  final films = of(const ['reel', 'video']);
  final photos = of(const ['photo', 'scan']);
  final files = of(const ['file', 'folder']);
  return [
    ('Videos and reels', films, p.accent),
    ('Photos', photos, Color.lerp(p.accent, YfSwatch.apricot.color, .55)!),
    ('Files', files, YfSwatch.plum.color),
    // Voice, pages, words and the chat itself.
    ('The rest', max(0, whole(storage['used']) - films - photos - files), YfSwatch.apricot.color),
  ];
}

/// The parts beside each other, and what is free at the end.
class SpaceBar extends StatelessWidget {
  const SpaceBar({super.key, required this.storage});
  final Map<String, Object?> storage;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final used = whole(storage['used']);
    // The empty end is what is free, but never so long that the parts cannot be told apart.
    final rest = min(whole(storage['disk_free']), used == 0 ? 1 : used ~/ 3);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: SizedBox(
          height: 22,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 3,
            children: [
              for (final (n, colour) in [
                for (final (_, n, c) in spaceParts(storage, p)) (n, c),
                (rest, p.line),
              ])
                if (n > 0)
                  Expanded(
                    flex: max(20, n * 1000 ~/ max(1, used)),
                    child: ColoredBox(color: colour),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
