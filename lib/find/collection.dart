import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/collection_look.dart';
import '../ui/filter_chips.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import 'collection_sheets.dart';
import 'frame.dart';
import 'sorted.dart';
import 'tiles.dart';

/// A named group of things. Those that sort themselves have pages of their own in `sorted.dart`.
class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key, required this.collection});

  /// An id, or one that sorts itself: `receipts`, `tickets`, `codes`, `places`.
  final String collection;

  @override
  Widget build(BuildContext context) => switch (Sorted.of(collection)) {
    null => _Own(collection, key: ValueKey(collection)),
    Sorted.places => const PlacesPage(),
    final s => SortedPage(s, key: ValueKey(s)),
  };
}

/// How many of each kind are in a collection, and how large they are together.
typedef CollectionSum = ({Map<String, int> kinds, int bytes});

/// Counted here, because the core gives only the number of things. Counted again when that number changes.
final collectionSumProvider = FutureProvider.autoDispose.family<CollectionSum, String>((
  ref,
  id,
) async {
  final core = ref.watch(coreProvider);
  ref.watch(
    askProvider(const Ask('collections')).select(
      (a) => listOf(
        a.value?['collections'],
        object,
      ).where((c) => c['id'] == id).map((c) => c['count']).firstOrNull,
    ),
  );
  final kinds = <String, int>{};
  var bytes = 0;
  String? before;
  do {
    final page = await core.things(Query(collection: id), before: before, limit: 500);
    for (final t in page.things) {
      kinds.update(t.kind, (n) => n + 1, ifAbsent: () => 1);
      bytes += t.size;
    }
    before = page.before;
  } while (before != null && ref.mounted);
  return (kinds: kinds, bytes: bytes);
}, retry: (_, _) => null);

enum _Only { all, fresh, pinned }

class _Own extends ConsumerStatefulWidget {
  const _Own(this.id, {super.key});
  final String id;

  @override
  ConsumerState<_Own> createState() => _OwnState();
}

class _OwnState extends ConsumerState<_Own> {
  _Only _only = _Only.all;

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(askProvider(const Ask('collections')));
    final c = listOf(
      answer.value?['collections'],
      object,
    ).where((c) => c['id'] == widget.id).firstOrNull;
    if (c == null) {
      return FindFrame(
        gap: YfSpace.blocks,
        title: '',
        head: [
          if (answer.hasError)
            ListNote(
              icon: Ph.warning,
              title: 'The collection could not be read',
              detail: failureOf(answer.error!).text,
              action: 'Try again',
              onAction: () => ref.invalidate(askProvider(const Ask('collections'))),
            )
          else if (answer.hasValue)
            ListNote(
              icon: Ph.stack,
              title: 'This collection is gone',
              detail: 'It was removed. What was in it is still in your chat.',
              action: 'All collections',
              onAction: () => context.go('/collections'),
            ),
        ],
        slivers: const [],
      );
    }
    final q = Query(
      collection: widget.id,
      opened: _only == _Only.fresh ? false : null,
      pinned: _only == _Only.pinned ? true : null,
    );
    final list = ref.watch(pageProvider(q));
    final count = whole(c['count']);
    return FindFrame(
      gap: YfSpace.blocks,
      title: str(c['name']),
      actions: [
        YfIconButton(
          icon: Ph.dotsThree,
          label: 'More',
          onTap: () => showCollectionMenu(context, ref, c, open: true),
        ),
      ],
      head: [
        _Head(c),
        if (count > 0)
          FilterChips(scroll: false, [
            for (final (only, icon, label) in const [
              (_Only.all, Ph.sortDescending, 'New first'),
              (_Only.fresh, Ph.eyeClosed, 'Never opened'),
              (_Only.pinned, Ph.pushPin, 'Pinned'),
            ])
              Filter(
                label,
                icon: icon,
                on: _only == only,
                onTap: () => setState(() => _only = only),
              ),
          ]),
        if (list.problem != null)
          ListNote(
            icon: Ph.warning,
            title: 'The things could not be read',
            detail: list.problem!.text,
            action: 'Try again',
            onAction: () => ref.read(pageProvider(q).notifier).again().ignore(),
          )
        else if (list.isEmpty)
          switch (_only) {
            _Only.all => ListNote(
              icon: collectionIcon(str(c['icon'])),
              title: 'Nothing in it yet',
              detail: 'Hold a thing in the chat, then choose “Put in a collection”.',
              action: 'Open the chat',
              onAction: () => context.go('/chat'),
            ),
            _Only.fresh => const ListNote(
              icon: Ph.eye,
              title: 'You opened them all',
              detail: 'Nothing in this collection waits to be opened.',
            ),
            _Only.pinned => const ListNote(
              icon: Ph.pushPin,
              title: 'Nothing is pinned',
              detail: 'Swipe a thing in the chat to the left to pin it.',
            ),
          },
      ],
      onMore: () => ref.read(pageProvider(q).notifier).more().ignore(),
      slivers: [
        TileGrid(
          count: list.things.length,
          height: 190,
          tile: (context, i) => PictureTile(list.things[i], named: true),
        ),
      ],
      foot: [if (list.end || list.isEmpty) CollectionSwitches(c)],
    );
  }
}

/// The newest picture, with how much there is.
class _Head extends ConsumerWidget {
  const _Head(this.c);
  final Map<String, Object?> c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = listOf(c['newest'], str).firstOrNull;
    final t = first == null ? null : ref.watch(thingProvider(first)).value;
    final file = t == null ? null : pictureOf(t);
    final swatch = collectionSwatch(str(c['color']));
    final sum = ref.watch(collectionSumProvider(str(c['id']))).value;
    final night = YfBrand.yfme.dark;
    final ink = file == null ? swatch.on : night.ink;
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 210),
        child: Stack(
          alignment: AlignmentDirectional.bottomStart,
          children: [
            Positioned.fill(
              child: file != null
                  ? ExcludeSemantics(child: ThingPicture(file, kind: t!.kind, radius: 0))
                  : ColoredBox(
                      color: swatch.color,
                      child: Align(
                        alignment: const Alignment(.85, -.6),
                        child: Icon(collectionIcon(str(c['icon'])), size: 72, color: swatch.on),
                      ),
                    ),
            ),
            if (file != null)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [.3, 1],
                      colors: [night.bg.withValues(alpha: 0), night.bg.withValues(alpha: .85)],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(YfRadii.primary, YfSpace.xxl, YfRadii.primary, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${sayCount(whole(c['count']), 'thing')}${_for[c['icon']] ?? ''}',
                    style: YfType.headline.copyWith(color: ink),
                  ),
                  // The line is there from the start, so nothing moves when the kinds are counted.
                  Text(
                    sum == null ? '' : sayKinds(sum.kinds),
                    style: YfType.caption.copyWith(color: ink),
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

/// What the things of a collection are for, as far as its icon tells.
const _for = {
  'cookingPot': ' to cook',
  'shoppingBag': ' to buy',
  'book': ' to read',
  'musicNotes': ' to hear',
};

/// `29 reels, 12 pages, 6 photos`: the three most frequent kinds.
String sayKinds(Map<String, int> kinds) {
  final all = kinds.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final rest = all.skip(3).fold<int>(0, (n, e) => n + e.value);
  return [
    for (final MapEntry(key: kind, value: n) in all.take(3))
      switch (kind) {
        'link' => sayCount(n, 'page'),
        'voice' => sayCount(n, 'voice note'),
        'event' || 'reel' || 'video' || 'photo' || 'file' || 'folder' => sayCount(n, kind),
        'note' || 'drawing' || 'place' || 'code' || 'contact' => sayCount(n, kind),
        _ => sayCount(n, 'other thing'),
      },
    if (rest > 0) '${sayNumber(rest)} more',
  ].join(', ');
}

/// What the collection does by itself.
class CollectionSwitches extends ConsumerWidget {
  const CollectionSwitches(this.c, {super.key});
  final Map<String, Object?> c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = str(c['id']);
    final me = ref.now((s) => s.me);
    final bytes = ref.watch(collectionSumProvider(id)).value?.bytes;
    final keep = 'keep_here/${me.id}';
    final here = me.phone
        ? 'this phone'
        : me.computer
        ? 'this computer'
        : 'this tablet';
    final name = str(c['name']);
    // "Put new recipes here" reads well, "Put new cabin trip here" does not.
    final many = RegExp(r'^\p{L}+s$', unicode: true).hasMatch(name);

    Future<void> auto(bool on) async {
      if (await ref.run(SaveCollection({'auto': on}, id: id)) == null || !context.mounted) return;
      if (on && !ref.read(coreProvider).now.on('meaning')) {
        showYfToast(
          context,
          'It needs “Find by meaning”, which is off here.',
          action: 'Settings',
          onAction: () => context.push('/settings').ignore(),
        );
      }
    }

    return YfCard(
      child: Column(
        spacing: 6,
        children: [
          YfSwitchRow(
            icon: Ph.magicWand,
            title: many ? 'Put new ${name.toLowerCase()} here' : 'Put new ones here',
            detail: c['icon'] == 'cookingPot'
                ? 'Reels and pages about cooking'
                : 'Things like those that are in it',
            value: yes(c['auto']),
            onChanged: auto,
          ),
          YfSwitchRow(
            icon: Ph.downloadSimple,
            title: 'Keep all of it on $here',
            detail: bytes == null ? '' : sayBytes(bytes),
            value: yes(c[keep]),
            onChanged: (on) => ref.run(SaveCollection({keep: on ? true : null}, id: id)).ignore(),
          ),
        ],
      ),
    );
  }
}
