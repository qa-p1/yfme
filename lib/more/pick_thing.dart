import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/kind.dart';
import '../ui/pictures.dart';

/// Lets the person pick one of their things: the newest, or what a word finds.
Future<Thing?> pickThing(BuildContext context, String title) =>
    showYfSheet<Thing>(context, builder: (_) => _Pick(title: title));

class _Pick extends ConsumerStatefulWidget {
  const _Pick({required this.title});
  final String title;

  @override
  ConsumerState<_Pick> createState() => _PickState();
}

class _PickState extends ConsumerState<_Pick> {
  String _words = '';

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final List<Thing> things;
    final bool ready;
    if (_words.trim().isEmpty) {
      final page = ref.watch(pageProvider(const Query()));
      (things, ready) = (page.things.take(20).toList(), page.ready);
    } else {
      final found = ref.watch(findProvider((text: _words, q: const Query())));
      things = [for (final h in (found.value?.words ?? const <Hit>[]).take(20)) h.thing];
      ready = found.hasValue || found.hasError;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        Text(widget.title, style: YfType.heading.copyWith(color: p.ink)),
        TextField(
          style: YfType.body.copyWith(color: p.ink),
          decoration: const InputDecoration(
            hintText: 'Search your chat',
            prefixIcon: Icon(Ph.magnifyingGlass, size: 20),
          ),
          onChanged: (v) => setState(() => _words = v),
        ),
        if (ready && things.isEmpty)
          Padding(
            padding: const EdgeInsets.all(YfSpace.m),
            child: Text(
              _words.trim().isEmpty ? 'Your chat is empty.' : 'Nothing found.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          ),
        for (final t in things) ThingRow(thing: t, onTap: () => Navigator.of(context).pop(t)),
      ],
    );
  }
}

/// One thing as a line: a small picture or its icon, its name and when it came.
class ThingRow extends StatelessWidget {
  const ThingRow({super.key, required this.thing, this.detail, this.trailing, this.onTap});
  final Thing thing;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final small = thing.thumb();
    final picture = small == null ? null : Pictures.of(context)(small);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        spacing: YfSpace.m,
        children: [
          if (picture == null)
            YfBadge(iconOfKind(thing.kind))
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(YfRadii.badge),
              child: Image(
                image: picture,
                width: YfSize.badge,
                height: YfSize.badge,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => YfBadge(iconOfKind(thing.kind)),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Text(
                  thing.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                Text(detail ?? agoText(thing.at), style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return YfPress(onTap: onTap, radius: YfRadii.badge, child: row);
  }
}
