import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/kind.dart';
import 'tiles.dart';

/// New things that a collection would take, until three were taken. After that they go in by themselves.
class CollectionFits extends ConsumerWidget {
  const CollectionFits(this.collection, {super.key});
  final String collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(askProvider(Ask('fits', {'collection': collection}))).value;
    final all = listOf(answer?['things'], (j) => Thing.fromJson(object(j)));
    if (all.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: YfSpace.blocks),
      child: YfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: YfSpace.s,
          children: [
            Text('Do these belong here?', style: YfType.heading.copyWith(color: context.yf.ink)),
            for (final t in all.take(3))
              YfRow(
                key: ValueKey(t.id),
                icon: iconOfKind(t.kind),
                title: t.name,
                onTap: () => openThing(context, t),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    YfIconButton(
                      icon: Ph.x,
                      label: 'Leave ${t.name} out',
                      onTap: () => ref.run(SetFields(t.id, const {'fits': false})).ignore(),
                    ),
                    YfIconButton(
                      icon: Ph.check,
                      label: 'Put ${t.name} in',
                      onTap: () => ref.run(SetFields(t.id, {'in/$collection': true})).ignore(),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
