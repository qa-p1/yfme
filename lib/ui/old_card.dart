import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'kind.dart';
import 'say.dart';
import 'thing_picture.dart';

/// One thing from long ago: of this day, never opened, or pinned once. [answer] is the core's to `old`, with a thing in it.
class OldCard extends StatelessWidget {
  const OldCard(this.answer, {super.key, required this.onOpen, required this.onLetGo});

  final Map<String, Object?> answer;
  final ValueChanged<Thing> onOpen;
  final ValueChanged<Thing> onLetGo;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = Thing.fromJson(object(answer['thing']));
    final years = whole(answer['years']);
    final day = answer['why'] == 'day';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        YfSection(
          day ? 'On this day' : 'From long ago',
          note: day ? '${sayCount(years, 'year')} ago' : sayDate(t.at),
        ),
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              if (pictureOf(t) != null) ExcludeSemantics(child: ThingPicture.of(t, height: 150)),
              Text(
                t.name.isEmpty ? nameOfKind(t.kind) : t.name,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: YfType.strong.copyWith(color: p.ink),
              ),
              Text(_why(t), style: YfType.caption.copyWith(color: p.inkSoft)),
              Row(
                spacing: YfSpace.cards,
                children: [
                  Expanded(
                    child: YfQuietButton(
                      label: 'Open',
                      icon: Ph.arrowSquareOut,
                      onTap: () => onOpen(t),
                    ),
                  ),
                  Expanded(
                    child: YfQuietButton(
                      label: 'Let it go',
                      icon: Ph.trash,
                      onTap: () => onLetGo(t),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _why(Thing t) {
    final host = t.link?.host ?? '';
    final from = host.isEmpty ? 'You kept this' : 'You kept this from $host';
    return t.yes('opened')
        ? '$from${t.pinned ? ' and pinned it' : ''}.'
        : '$from and never opened it again.';
  }
}
