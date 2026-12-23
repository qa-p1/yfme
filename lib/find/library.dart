import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide SearchBar;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/filter_chips.dart';
import '../ui/kind_chips.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import '../ui/search_bar.dart';
import '../ui/thing_card.dart';
import '../ui/thing_picture.dart';
import '../ui/waiting.dart';
import 'tiles.dart';

/// How a list can be sorted, by the name the core knows.
const sorts = {
  '': ('New first', Ph.sortDescending),
  'old': ('Old first', Ph.sortAscending),
  'size': ('Large first', Ph.arrowsOut),
  'name': ('By name', Ph.textAa),
};

const _shelves = [Shelf.reels, Shelf.photos, Shelf.files, Shelf.links, Shelf.voice];

/// All of one sort of thing, each laid out for its kind. On a computer it can be searched by what is in the pictures.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, this.tab});

  /// `reels`, `photos`, `files`, `links` or `voice`.
  final String? tab;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

/// The filters of the wide library.
enum _Only { month, phone, words, fresh }

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final _text = TextEditingController();
  late Shelf _shelf = widget.tab == null ? _first() : _of(widget.tab);
  final _only = <_Only>{};
  String _sort = '';
  Found? _found;

  /// Without an address, the first shelf with something on it.
  Shelf _first() {
    final counts = ref.read(coreProvider).now.counts;
    return _shelves.where((s) => s.kinds.any((k) => counts.of(k) > 0)).firstOrNull ?? Shelf.reels;
  }

  static Shelf _of(String? tab) => _shelves.where((s) => s.name == tab).firstOrNull ?? Shelf.reels;

  @override
  void didUpdateWidget(LibraryPage old) {
    super.didUpdateWidget(old);
    // The sidebar only changes the address.
    if (old.tab != widget.tab) {
      _shelf = _of(widget.tab);
      _found = null;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickSort() async {
    final got = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Text('Sort', style: YfType.heading.copyWith(color: context.yf.ink)),
          for (final MapEntry(key: name, value: (label, icon)) in sorts.entries)
            YfRow(
              icon: icon,
              title: label,
              trailing: name == _sort
                  ? Icon(PhFill.checkCircle, size: 22, color: context.yf.accent)
                  : const SizedBox.shrink(),
              onTap: () => Navigator.of(context).pop(name),
            ),
        ],
      ),
    );
    if (got != null && mounted) setState(() => _sort = got);
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.yfWide;
    final now = Clock.now();
    final phone = ref.now((s) => s.devices.where((d) => d.phone).firstOrNull?.id);
    final q = Query(
      kinds: _shelf.kinds,
      sort: _sort,
      since: _only.contains(_Only.month) ? DateTime(now.year, now.month) : null,
      from: _only.contains(_Only.phone) ? phone : null,
      opened: _only.contains(_Only.fresh) ? false : null,
      words: _only.contains(_Only.words),
    );
    final sort = YfIconButton(
      icon: sorts[_sort]!.$2,
      label: 'Sort, now ${sorts[_sort]!.$1.toLowerCase()}',
      onTap: _pickSort,
    );
    final chips = KindChips.shelves(
      of: _shelves,
      value: _shelf,
      onChanged: (s) => setState(() => _shelf = s),
    );
    final text = wide ? _text.text.trim() : '';
    if (text.isNotEmpty) return _search(context, text, q);

    final list = ref.watch(pageProvider(q));
    final things = list.things;
    return LongPage(
      title: wide ? null : 'Library',
      actions: [
        sort,
        YfIconButton(
          icon: Ph.magnifyingGlass,
          label: 'Search',
          onTap: () => context.push('/search').ignore(),
        ),
      ],
      top: wide ? _bar() : null,
      head: [
        if (wide)
          Row(
            children: [
              Expanded(child: _filters(phone)),
              sort,
            ],
          )
        else
          Bleed(child: chips),
        if (things.isNotEmpty) _Count(_shelf, things, plain: _only.isEmpty),
      ],
      onMore: () => ref.read(pageProvider(q).notifier).more().ignore(),
      slivers: [
        if (list.problem != null && things.isEmpty)
          SliverToBoxAdapter(
            child: ListNote(
              icon: Ph.warning,
              title: 'The library could not be read',
              detail: list.problem!.text,
              action: 'Try again',
              onAction: () => ref.read(pageProvider(q).notifier).again().ignore(),
            ),
          )
        else if (list.ready && things.isEmpty && (list.end || _only.isEmpty))
          SliverToBoxAdapter(
            child: ListNote(
              icon: _shelf.icon,
              title: _only.isEmpty ? 'No ${_shelf.label.toLowerCase()} yet' : 'Nothing like that',
              detail: _only.isEmpty
                  ? 'What you drop in the chat stands here too.'
                  : 'Take a filter off to see more.',
              action: _only.isEmpty ? 'Drop something' : null,
              onAction: () => context.push('/drop').ignore(),
            ),
          )
        else if (!list.ready)
          const SliverToBoxAdapter(child: Waiting())
        else
          ..._things(things),
      ],
    );
  }

  Widget _bar() => SearchBar(
    controller: _text,
    icon: true,
    autofocus: false,
    hint: 'Search ${_shelf.label.toLowerCase()}, even by what is in them',
    onChanged: (_) => setState(() {}),
    onClear: () => setState(_text.clear),
  );

  Widget _filters(String? phone) {
    Filter only(_Only x, String label) => Filter(
      label,
      on: _only.contains(x),
      onTap: () => setState(() => _only.contains(x) ? _only.remove(x) : _only.add(x)),
    );
    return FilterChips([
      Filter('Any time', on: _only.isEmpty, onTap: () => setState(_only.clear)),
      only(_Only.month, 'This month'),
      if (phone != null) only(_Only.phone, 'From my phone'),
      only(_Only.words, 'With words'),
      only(_Only.fresh, 'Never opened'),
    ], scroll: false);
  }

  /// What was found, the sure ones first. What only might fit stands below.
  Widget _search(BuildContext context, String text, Query q) {
    final p = context.yf;
    final phone = ref.now((s) => s.devices.where((d) => d.phone).firstOrNull?.id);
    final answer = ref.watch(findProvider((text: text, q: q)));
    if (answer.hasValue) _found = answer.value;
    final found = _found;
    bool fits(Hit h) =>
        !_only.contains(_Only.words) || h.thing.said.isNotEmpty || h.thing.text('read').isNotEmpty;
    final sure = [
      ...?found?.words.where(fits),
      ...?found?.meaning.where((h) => h.field != 'maybe').where(fits),
    ];
    final maybe = [...?found?.meaning.where((h) => h.field == 'maybe').where(fits)];
    final byPicture = sure.isNotEmpty && sure.every((h) => h.field == 'picture');
    return LongPage(
      top: _bar(),
      head: [
        _filters(phone),
        if (answer.hasError)
          ListNote(
            icon: Ph.warning,
            title: 'The search did not work',
            detail: failureOf(answer.error!).text,
          )
        else if (found != null && sure.isEmpty && maybe.isEmpty && !answer.isLoading)
          ListNote(
            icon: Ph.magnifyingGlass,
            title: 'Nothing found here',
            detail: 'Search everything to look on the other shelves too.',
            action: 'Search everything',
            onAction: () => context
                .push(Uri(path: '/search', queryParameters: {'q': text}).toString())
                .ignore(),
          )
        else if (sure.isNotEmpty)
          Text(
            byPicture ? 'Found by what’s in the picture' : '${sayNumber(sure.length)} found',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
      ],
      slivers: [
        _grid(sure),
        if (maybe.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: YfSpace.m),
              child: YfSection('Might fit too'),
            ),
          ),
          _grid(maybe),
        ],
      ],
    );
  }

  Widget _grid(List<Hit> hits) => TileGrid(
    count: hits.length,
    gap: YfSpace.m,
    tile: (_, i) => PictureTile(hits[i].thing, ms: hits[i].ms),
  );

  List<Widget> _things(List<Thing> things) {
    final wide = context.yfWide;
    switch (_shelf) {
      case Shelf.photos:
        return [
          TileGrid(
            count: things.length,
            height: wide ? 150 : 118,
            width: 118,
            least: 3,
            gap: 6,
            tile: (_, i) => PictureTile(things[i], radius: YfRadii.badge),
          ),
        ];
      case Shelf.files:
        final devices = ref.now((s) => CardDevices([...s.all]));
        return [
          RowsCard(
            count: things.length,
            row: (_, i) => ThingRow(things[i], detail: fileLine(things[i], devices)),
          ),
        ];
      case Shelf.links:
        // The newest one large, with its picture.
        final first = things.firstOrNull;
        final large = !wide && first != null && pictureOf(first) != null;
        final rest = large ? things.skip(1).toList() : things;
        return [
          if (large)
            SliverPadding(
              padding: const EdgeInsets.only(bottom: YfSpace.m),
              sliver: SliverToBoxAdapter(child: _LargeLink(first)),
            ),
          if (rest.isNotEmpty)
            RowsCard(
              count: rest.length,
              row: (_, i) => ThingRow(rest[i], icon: Ph.link, detail: rest[i].link?.host ?? ''),
            ),
        ];
      case Shelf.voice:
        return [
          RowsCard(
            count: things.length,
            row: (_, i) {
              final t = things[i];
              return ThingRow(
                t,
                icon: t.kind == 'sound' ? Ph.musicNotes : Ph.play,
                detail: '${sayLength(t.main?.ms ?? 0)}, ${sayAgo(t.at)}',
              );
            },
          ),
        ];
      default:
        return [
          TileGrid(
            count: things.length,
            gap: wide ? YfSpace.m : YfSpace.cards,
            tile: (_, i) => PictureTile(things[i]),
          ),
        ];
    }
  }
}

/// `2.1 MB, on 4 devices`, `640 MB, on Desk PC`.
String fileLine(Thing t, CardDevices devices) {
  final where = t.devices > 1
      ? 'on ${t.devices} devices'
      : t.isHere
      ? 'only here'
      : devices.name(t.by).isEmpty
      ? 'on another device'
      : 'on ${devices.name(t.by)}';
  return [if (t.size > 0) sayBytes(t.size), where].join(', ');
}

/// How many there are, and what is good to know about them.
class _Count extends ConsumerWidget {
  const _Count(this.shelf, this.things, {required this.plain});
  final Shelf shelf;
  final List<Thing> things;

  /// Without a filter the core knows the number.
  final bool plain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.now((s) => shelf.kinds.fold(0, (n, k) => n + s.counts.of(k)));
    final n = plain ? all : things.length;
    final text = switch (shelf) {
      Shelf.reels => sayCount(n, 'reel or video', 'reels and videos'),
      Shelf.photos => sayCount(n, 'photo'),
      Shelf.files => _files(ref, n),
      Shelf.links =>
        sayCount(n, 'page') + (things.every((t) => t.f['page'] is Map) ? ', readable offline' : ''),
      _ =>
        sayCount(n, 'voice note') +
            (things.every((t) => t.said.isNotEmpty) ? ', all with words' : ''),
    };
    return Text(
      plain ? text : '$text, as far as it is read',
      style: YfType.caption.copyWith(color: context.yf.inkSoft),
    );
  }

  /// How large they are together, wherever they lie, where the core knows it.
  String _files(WidgetRef ref, int n) {
    final storage = ref.watch(askProvider(const Ask('storage'))).value ?? const {};
    final kinds = object(storage['all_kinds']);
    final all = Shelf.files.kinds.fold(0, (n, k) => n + whole(kinds[k]));
    return [sayCount(n, 'file'), if (all > 0 && plain) sayBytes(all)].join(', ');
  }
}

class _LargeLink extends StatelessWidget {
  const _LargeLink(this.t);
  final Thing t;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: () => openThing(context, t),
      onLongPress: () => holdThing(context, t),
      radius: YfRadii.card,
      color: p.surface,
      child: Padding(
        padding: const EdgeInsets.all(YfSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: YfSpace.m,
          children: [
            ThingPicture.of(t, height: 130, width: double.infinity),
            Text(t.name, style: YfType.strong.copyWith(color: p.ink)),
            Text(t.link?.host ?? '', style: YfType.caption.copyWith(color: p.inkSoft)),
          ],
        ),
      ),
    );
  }
}
