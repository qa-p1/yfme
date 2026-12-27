import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/say.dart';
import 'pick_thing.dart';

/// Things that hold the same file, each group with the oldest first.
final twiceProvider = FutureProvider.autoDispose<List<List<Thing>>>((ref) async {
  final core = ref.watch(coreProvider);
  final answer = await ref.watch(askProvider(const Ask('twice')).future);
  final out = <List<Thing>>[];
  for (final ids in listOf(answer['groups'], (g) => listOf(g, str))) {
    final things = [for (final id in ids) ?await core.thing(id)];
    // A post that shares one of its pictures with another holds more than that picture: it is not the same.
    if (later(things).isNotEmpty) out.add(things);
  }
  return out;
});

/// What went in more than once, with the way to reduce it to one.
class TwiceRow extends ConsumerWidget {
  const TwiceRow({super.key, required this.count});
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(twiceProvider).value;
    final bytes = groups?.fold(0, (n, g) => n + later(g).fold(0, (n, t) => n + t.size));
    return YfRow(
      icon: Ph.copySimple,
      title: '${sayCount(count, 'thing')} saved twice',
      detail: bytes == null ? 'Look at them' : sizeText(bytes),
      onTap: () => showYfSheet<void>(context, builder: (_) => const TwiceSheet()),
    );
  }
}

class TwiceSheet extends ConsumerWidget {
  const TwiceSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final groups = ref.watch(twiceProvider).value ?? const [];
    final extra = [for (final g in groups) ...later(g).map((t) => t.id)];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Saved twice', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'One of each stays: the one with a note, a pin or a collection, else the oldest. The others can '
          'be brought back for 30 days.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (groups.isEmpty)
          Text('Everything is here once.', style: YfType.strong.copyWith(color: p.ink)),
        for (final g in groups.take(30))
          ThingRow(
            thing: g.first,
            detail: '${g.length} times, ${sizeText(g.first.size)}',
            trailing: YfQuietButton(
              label: 'Keep one',
              expand: false,
              onTap: () => ref.run(Remove([for (final t in later(g)) t.id])),
            ),
          ),
        if (groups.length > 30)
          Text(
            'And ${sayNumber(groups.length - 30)} more',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        if (extra.isNotEmpty)
          YfPrimaryButton(
            label: 'Keep one of each',
            icon: Ph.check,
            onTap: () async {
              final done = await ref.run(Remove(extra));
              if (done == null || !context.mounted) return;
              Navigator.of(context).pop();
              showYfToast(context, '${sayCount(extra.length, 'thing')} went to the Recycle bin');
            },
          ),
      ],
    );
  }
}

/// All but the one that stays: the one the person did something with, or the oldest. Only those whose files that one has
/// too, so that nothing is lost.
List<Thing> later(List<Thing> group) {
  int worth(Thing t) =>
      (t.note.isNotEmpty ? 4 : 0) +
      (t.pinned ? 2 : 0) +
      (t.collections.isNotEmpty || t.tags.isNotEmpty || t.remind != null ? 1 : 0);
  if (group.isEmpty) return const [];
  var best = group.first;
  for (final t in group.skip(1)) {
    if (worth(t) > worth(best)) best = t;
  }
  final has = {for (final f in best.mains) f.root};
  return [
    for (final t in group)
      if (t.id != best.id && t.note.isEmpty && t.mains.every((f) => has.contains(f.root))) t,
  ];
}
