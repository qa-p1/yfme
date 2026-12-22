import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/map_tiles.dart';
import '../system/open_file.dart';
import '../system/paste.dart';
import '../ui/long_page.dart';
import '../ui/place_map.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import 'collections.dart';
import 'tiles.dart';

/// The collections nobody made: what yfme read out of things.
enum Sorted {
  receipts(
    'Receipts',
    Ph.receipt,
    'total',
    'Photos and files that have a total come here by themselves.',
  ),
  tickets(
    'Tickets and bookings',
    Ph.ticket,
    'seat',
    'Tickets with a seat or a train come here by themselves.',
  ),
  codes('Codes', Ph.password, 'code', 'Codes that were sent to you come here, and go again soon.'),
  places('Places', Ph.mapPin, null, 'Drop where you are, and it stands on the map here.');

  const Sorted(this.title, this.icon, this.fact, this.none);
  final String title;
  final IconData icon;
  final String? fact;

  /// How something comes here.
  final String none;

  Query get query => fact == null ? const Query(kinds: {'place'}) : Query(fact: fact);

  static Sorted? of(String name) => values.where((s) => s.name == name).firstOrNull;
}

Widget _none(Sorted s, Paged list, VoidCallback again) => list.problem != null
    ? ListNote(
        icon: Ph.warning,
        title: 'They could not be read',
        detail: list.problem!.text,
        action: 'Try again',
        onAction: again,
      )
    : ListNote(icon: s.icon, title: 'None yet', detail: s.none);

/// Receipts, tickets and codes, as lines with what was read.
class SortedPage extends ConsumerWidget {
  const SortedPage(this.sorted, {super.key});
  final Sorted sorted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(pageProvider(sorted.query));
    final pages = ref.read(pageProvider(sorted.query).notifier);
    return LongPage(
      gap: YfSpace.blocks,
      title: sorted.title,
      head: [
        if (sorted == Sorted.codes && list.things.isNotEmpty)
          Text(
            ref.now((s) => codesGo(s.settings)),
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
        if (list.problem != null || list.isEmpty) _none(sorted, list, () => pages.again().ignore()),
      ],
      onMore: () => pages.more().ignore(),
      slivers: [
        if (list.things.isNotEmpty)
          RowsCard(count: list.things.length, row: (context, i) => _Line(list.things[i], sorted)),
      ],
    );
  }
}

class _Line extends ConsumerWidget {
  const _Line(this.t, this.sorted);
  final Thing t;
  final Sorted sorted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final at = DateTime.tryParse(t.fact('date') ?? '');
    final code = t.fact('code');
    final seat = t.fact('seat');
    final (name, detail, end) = switch (sorted) {
      Sorted.receipts => (
        t.fact('shop') ?? (t.name.isEmpty ? 'Receipt' : t.name),
        sayDate(at ?? t.at),
        t.fact('total') ?? '',
      ),
      Sorted.tickets => (
        t.name,
        [
          // A date without a time is midnight, which no ticket means.
          if (at != null) at.hour + at.minute == 0 ? sayDate(at) : '${sayDate(at)}, ${sayTime(at)}',
          if (seat != null) 'seat $seat',
        ].join(', '),
        '',
      ),
      _ => (code ?? t.name, '${t.name == code ? '' : '${t.name}, '}${sayTime(t.at)}', ''),
    };

    Future<void> copy() async {
      final ok = await ref.read(pasteProvider).put({'kind': 'text', 'text': code});
      if (context.mounted) showYfToast(context, ok ? 'Copied' : 'It could not be copied');
    }

    return YfPress(
      onTap: sorted == Sorted.codes ? copy : () => openThing(context, t),
      onLongPress: () => holdThing(context, t),
      radius: YfRadii.badge,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          spacing: YfSpace.m,
          children: [
            if (pictureOf(t) != null)
              ExcludeSemantics(
                child: ThingPicture.of(
                  t,
                  width: YfSize.minTap,
                  height: YfSize.minTap,
                  radius: YfRadii.badge,
                ),
              )
            else
              YfBadge(sorted.icon, size: YfSize.minTap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.strong.copyWith(color: p.ink),
                  ),
                  Text(detail, style: YfType.caption.copyWith(color: p.inkSoft)),
                ],
              ),
            ),
            if (end.isNotEmpty) Text(end, style: YfType.strong.copyWith(color: p.ink)),
            if (sorted == Sorted.codes)
              Icon(Ph.copy, size: 20, color: p.inkSoft, semanticLabel: 'Copy'),
          ],
        ),
      ),
    );
  }
}

/// Every place that was dropped, on a map and below it as lines.
class PlacesPage extends ConsumerWidget {
  const PlacesPage({super.key});

  /// More pins than this would hide the map.
  static const _most = 500;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = Sorted.places.query;
    final list = ref.watch(pageProvider(q));
    final pages = ref.read(pageProvider(q).notifier);
    final things = [
      for (final t in list.things)
        if (t.place != null) t,
    ];
    // The map shows all of them at once, not only those whose lines were scrolled to.
    if (list.ready && !list.end && !list.loading && list.problem == null && things.length < _most) {
      WidgetsBinding.instance.addPostFrameCallback((_) => pages.more().ignore());
    }
    return LongPage(
      gap: YfSpace.blocks,
      title: 'Places',
      head: [
        if (list.problem != null || list.isEmpty)
          _none(Sorted.places, list, () => pages.again().ignore())
        else if (things.isNotEmpty)
          PlaceMap(
            places: [for (final t in things.take(_most)) _named(t)],
            tiles: ref.watch(mapTilesProvider),
            height: context.yfWide ? 420 : 300,
            onTap: (i) => context.push('/thing/${things[i].id}').ignore(),
            onCredit: () => ref
                .read(fileOpenerProvider)
                .link(Uri.https('www.openstreetmap.org', 'copyright'))
                .ignore(),
          ),
      ],
      onMore: () => pages.more().ignore(),
      slivers: [
        if (things.isNotEmpty)
          RowsCard(
            count: things.length,
            row: (context, i) => ThingRow(things[i], icon: Ph.mapPin, detail: sayAgo(things[i].at)),
          ),
      ],
    );
  }

  static Place _named(Thing t) => t.title.isEmpty ? t.place! : t.place!.copyWith(name: t.title);
}
