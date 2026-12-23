import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/collection_look.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import '../ui/waiting.dart';
import 'collection_sheets.dart';
import 'sorted.dart';
import 'tiles.dart';

/// The collections a person made, and those that sort themselves.
class CollectionsPage extends ConsumerWidget {
  const CollectionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final answer = ref.watch(askProvider(const Ask('collections')));
    final all = listOf(answer.value?['collections'], object);
    final text = MediaQuery.textScalerOf(context);

    Future<void> add() async {
      final id = await showYfSheet<String>(context, builder: (_) => const EditCollection());
      if (id != null && context.mounted) context.push('/collections/$id').ignore();
    }

    return LongPage(
      gap: YfSpace.blocks,
      title: 'Collections',
      actions: [YfIconButton(icon: Ph.plus, label: 'New collection', filled: true, onTap: add)],
      head: [
        Text(
          'Same chat, sorted. A thing can be in several.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        if (answer.hasError)
          ListNote(
            icon: Ph.warning,
            title: 'The collections could not be read',
            detail: failureOf(answer.error!).text,
            action: 'Try again',
            onAction: () => ref.invalidate(askProvider(const Ask('collections'))),
          )
        else if (!answer.hasValue)
          const Waiting()
        else if (all.isEmpty)
          ListNote(
            icon: Ph.stack,
            title: 'No collections yet',
            detail: 'Make one for recipes, a trip or things to buy. Then hold a thing in the chat to put it there.',
            action: 'New collection',
            onAction: add,
          ),
      ],
      slivers: [
        TileGrid(
          count: all.length,
          // The words below the pictures grow with the text size.
          height: 153 + text.scale(YfType.strong.fontSize!) * 1.3 + text.scale(13) * 1.5,
          tile: (context, i) => _Card(all[i]),
        ),
      ],
      foot: [if (answer.hasValue) _Sorted(object(answer.value!['sorted']))],
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card(this.c);
  final Map<String, Object?> c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return YfPress(
      onTap: () => context.push('/collections/${c['id']}').ignore(),
      onLongPress: () => showCollectionMenu(context, ref, c),
      radius: YfRadii.card,
      color: p.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(YfSpace.s, YfSpace.s, YfSpace.s, YfSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 124, child: ExcludeSemantics(child: _Pictures(c))),
            const SizedBox(height: 9),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      str(c['name']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    Text(
                      sayCount(whole(c['count']), 'thing'),
                      maxLines: 1,
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The newest three, one large and two small. With fewer the colour and the icon of the collection fill the place.
class _Pictures extends ConsumerWidget {
  const _Pictures(this.c);
  final Map<String, Object?> c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = listOf(c['newest'], str);
    final things = [
      for (final id in ids)
        if (ref.watch(thingProvider(id)).value case final t? when pictureOf(t) != null) t,
    ];
    final swatch = collectionSwatch(str(c['color']));
    Widget at(int i, {double size = 20}) => i < things.length
        ? ThingPicture.of(things[i], radius: 0)
        : ColoredBox(
            color: swatch.color,
            child: Center(
              child: i == things.length
                  ? Icon(collectionIcon(str(c['icon'])), size: size, color: swatch.on)
                  : null,
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.quiet),
      child: things.isEmpty
          ? SizedBox.expand(child: at(0, size: 40))
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.xs,
              children: [
                Expanded(flex: 2, child: at(0)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: YfSpace.xs,
                    children: [
                      Expanded(child: at(1)),
                      Expanded(child: at(2)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// What yfme finds in things by itself.
class _Sorted extends ConsumerWidget {
  const _Sorted(this.n);
  final Map<String, Object?> n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = Clock.now();
    final coming = ref
        .watch(pageProvider(Sorted.tickets.query))
        .things
        .where((t) => DateTime.tryParse(t.fact('date') ?? '')?.isAfter(now) ?? false)
        .length;
    final after = ref.now((s) => codesGo(s.settings));
    final tickets = whole(n['tickets']);
    final codes = whole(n['codes']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        const YfSection('Sorts itself'),
        YfCard(
          child: Column(
            spacing: YfSpace.s,
            children: [
              YfRow(
                icon: Ph.receipt,
                title: 'Receipts',
                detail: _many(whole(n['receipts']), 'with totals'),
                onTap: () => context.push('/collections/receipts').ignore(),
              ),
              YfRow(
                icon: Ph.ticket,
                title: 'Tickets and bookings',
                detail: tickets == 0 && coming == 0
                    ? 'None yet'
                    : coming > 0
                    ? '${sayNumber(coming)} coming up'
                    : '${sayNumber(tickets)}, none coming up',
                // What is over does not stand on that page any more.
                onTap: () =>
                    context.push(coming > 0 ? '/remember' : '/collections/tickets').ignore(),
              ),
              // They go by themselves, so most of the time there is nothing to open.
              YfRow(
                icon: Ph.password,
                title: 'Codes',
                detail: codes == 0 ? after : '${sayNumber(codes)}, ${after.toLowerCase()}',
                trailing: codes == 0 ? const SizedBox.shrink() : null,
                onTap: codes == 0 ? null : () => context.push('/collections/codes').ignore(),
              ),
              YfRow(
                icon: Ph.mapPin,
                title: 'Places',
                detail: _many(whole(n['places']), 'on a map'),
                onTap: () => context.push('/collections/places').ignore(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// When codes go, from the settings.
String codesGo(Map<String, Object?> settings) => switch (whole(settings['codes_after'])) {
  0 => 'Kept until you remove them',
  60 => 'Removed after an hour',
  final m => 'Removed after ${sayLeft(Duration(minutes: m))}',
};

/// `86, with totals`, and before the first one that there is none.
String _many(int n, String what) => n == 0 ? 'None yet' : '${sayNumber(n)}, $what';
