import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide SearchBar;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/filter_chips.dart';
import '../ui/hit_row.dart';
import '../ui/kind.dart';
import '../ui/kind_chips.dart';
import '../ui/long_page.dart';
import '../ui/say.dart';
import '../ui/search_bar.dart';
import '../ui/thing_card.dart';
import 'tiles.dart';

/// Search: results while typing, best first, each with the reason why.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.text});

  /// What is searched for at once.
  final String? text;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _text = TextEditingController(text: widget.text ?? '');

  /// The filters that were tapped. What was written as a sentence is in the answer.
  Query _q = const Query();

  /// The last answer stays until the next one is there, so that nothing flickers.
  Found? _found;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _write(String text) {
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  /// Remembers a search that led somewhere, newest first.
  void _remember() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final old = listOf(ref.read(coreProvider).now.settings['searches'], str);
    if (old.firstOrNull == text) return;
    ref.run(Setting('searches', [text, ...old.where((s) => s != text)].take(8).toList())).ignore();
  }

  void _open(Hit h) {
    _remember();
    openThing(context, h.thing, ms: h.ms);
  }

  Future<void> _drop() async {
    final id = await ref.drop(Drop(text: _text.text));
    if (id == null || !mounted) return;
    showYfToast(context, 'It is in your chat');
    _write('');
  }

  @override
  Widget build(BuildContext context) {
    final text = _text.text;
    final asked = text.trim().isNotEmpty || !_q.isEmpty;
    final answer = asked ? ref.watch(findProvider((text: text, q: _q))) : null;
    if (answer?.value != null) _found = answer!.value;
    if (!asked) _found = null;
    final found = _found;
    final p = context.yf;
    // Only filters, no words: the things themselves, as the chat has them.
    final list = asked && text.trim().isEmpty ? ref.watch(pageProvider(_q)) : null;
    final words = list != null
        ? [for (final t in list.things) Hit(thing: t)]
        : found?.words ?? const <Hit>[];
    final meaning = list != null ? const <Hit>[] : found?.meaning ?? const <Hit>[];
    final nothing = list != null
        ? list.isEmpty
        : found != null && words.isEmpty && meaning.isEmpty && !(answer?.isLoading ?? false);
    final problem = answer?.hasError ?? false ? failureOf(answer!.error!) : list?.problem;

    return LongPage(
      top: Row(
        children: [
          if (Navigator.of(context).canPop())
            Transform.translate(
              offset: const Offset(-10, 0),
              child: YfIconButton(
                icon: Ph.arrowLeft,
                label: 'Back',
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
          Expanded(
            child: Transform.translate(
              offset: Offset(Navigator.of(context).canPop() ? -6 : 0, 0),
              child: SearchBar(
                controller: _text,
                hint: 'Search everything',
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _remember(),
                onClear: () => _write(''),
              ),
            ),
          ),
        ],
      ),
      head: [
        Bleed(child: FilterChips(_filters(found))),
        if (problem != null)
          ListNote(icon: Ph.warning, title: 'The search did not work', detail: problem.text)
        else if (nothing)
          ListNote(
            icon: Ph.magnifyingGlass,
            title: 'Nothing found',
            detail: text.trim().isEmpty
                ? 'Nothing in your chat is like that.'
                : 'Nothing says “${text.trim()}”, and nothing is about it.',
            action: text.trim().isEmpty ? null : 'Drop it in the chat',
            onAction: _drop,
          )
        else if (list == null && found != null)
          Text(
            '${sayNumber(words.length + meaning.length)} found in '
            // Nothing takes no time at all.
            '${(max(found.ms, 10) / 1000).toStringAsFixed(2)} seconds',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
      ],
      onMore: list == null ? null : () => ref.read(pageProvider(_q).notifier).more().ignore(),
      slivers: [
        if (words.isNotEmpty)
          RowsCard(
            count: words.length,
            row: (context, i) => HitRow(
              words[i],
              searched: found?.text ?? '',
              onTap: () => _open(words[i]),
              onHold: () => holdThing(context, words[i].thing),
            ),
          ),
      ],
      foot: [
        if (meaning.isNotEmpty) ...[
          const YfSection('Means the same'),
          YfCard(
            padding: const EdgeInsets.all(YfSpace.blocks),
            child: Column(
              spacing: YfSpace.m,
              children: [
                for (final h in meaning)
                  HitRow(
                    h,
                    searched: found?.text ?? '',
                    onTap: () => _open(h),
                    onHold: () => holdThing(context, h.thing),
                  ),
              ],
            ),
          ),
        ],
        if (list == null) _Try(onPick: _write),
      ],
    );
  }

  /// The shelves, and what was understood: a sentence like "pdf from last week" shows as chips that can be taken off.
  List<Filter> _filters(Found? found) {
    final all = found?.understood ?? _q;
    final core = ref.watch(coreProvider);
    final now = Clock.now();
    final month = DateTime(now.year, now.month);
    final shelf = Shelf.of(all.kinds);
    final devices = ref.now(
      (s) => CardDevices([
        for (final d in s.devices)
          if (d.hasScreen) d,
      ]),
    );

    /// Takes the words that were understood out of the text, and keeps the rest of what they said.
    void set(Query q) {
      if (found != null && found.understood != _q) _write(found.text);
      setState(() => _q = q);
    }

    final collections = all.collection == null
        ? const <Map<String, Object?>>[]
        : listOf(ref.watch(askProvider(const Ask('collections'))).value?['collections'], object);
    final thisMonth = all.since == month && all.until == null;
    return [
      Filter('All', icon: Ph.magnifyingGlass, on: all.isEmpty, onTap: () => set(const Query())),
      if (all.kinds.isNotEmpty && !const [Shelf.reels, Shelf.photos, Shelf.files].contains(shelf))
        Filter(
          shelf?.label ?? all.kinds.map(nameOfKind).join(', '),
          icon: shelf?.icon ?? iconOfKind(all.kinds.first),
          on: true,
          close: true,
          onTap: () => set(all.copyWith(kinds: const {})),
        ),
      if (all.ext != null)
        Filter(
          all.ext!.toUpperCase(),
          icon: Ph.file,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(ext: null)),
        ),
      if (all.opened == false)
        Filter(
          'Never opened',
          icon: Ph.eyeClosed,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(opened: null)),
        ),
      if (all.pinned ?? false)
        Filter(
          'Pinned',
          icon: Ph.pushPin,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(pinned: null)),
        ),
      if (all.collection != null)
        Filter(
          str(collections.where((c) => c['id'] == all.collection).firstOrNull?['name']),
          icon: Ph.stack,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(collection: null)),
        ),
      if ((all.since != null || all.until != null) && !thisMonth)
        Filter(
          _span(all),
          icon: Ph.calendarDots,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(since: null, until: null)),
        ),
      for (final s in const [Shelf.reels, Shelf.photos, Shelf.files])
        Filter(
          s.label,
          icon: s.icon,
          on: shelf == s,
          onTap: () => set(all.copyWith(kinds: shelf == s ? const {} : s.kinds)),
        ),
      Filter(
        'This month',
        icon: Ph.calendarDots,
        on: thisMonth,
        onTap: () => set(all.copyWith(since: thisMonth ? null : month, until: null)),
      ),
      for (final d in devices.all)
        Filter(
          'From ${d.name}',
          icon: iconOfDevice(d.kind),
          on: all.from == d.id,
          onTap: () => set(all.copyWith(from: all.from == d.id ? null : d.id)),
        ),
      if (all.from != null && devices.all.every((d) => d.id != all.from))
        Filter(
          'From ${core.now.nameOf(all.from)}',
          icon: Ph.devices,
          on: true,
          close: true,
          onTap: () => set(all.copyWith(from: null)),
        ),
    ];
  }

  /// `1 to 7 March`, `Since 1 March`.
  static String _span(Query q) {
    final (a, b) = (q.since, q.until?.subtract(const Duration(seconds: 1)));
    if (a == null) return 'Until ${sayDate(b!)}';
    if (b == null) return 'Since ${sayDate(a)}';
    if (a.year == b.year && a.month == b.month) {
      return a.day == b.day ? sayDate(a) : '${a.day} to ${sayDate(b)}';
    }
    return '${sayDate(a)} to ${sayDate(b)}';
  }
}

/// Searches of before, or what one could ask.
class _Try extends ConsumerWidget {
  const _Try({required this.onPick});
  final ValueChanged<String> onPick;

  static const _ideas = ['pdf from last week', 'things I never opened', 'this month'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final before = ref.now((s) => listOf(s.settings['searches'], str).join('\n'));
    final all = before.isEmpty ? _ideas : before.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: YfSpace.xs,
      children: [
        const YfSection('Try'),
        Wrap(
          spacing: YfSpace.s,
          children: [
            for (final s in all)
              YfPress(
                onTap: () => onPick(s),
                radius: YfRadii.pill,
                // The pill is small, what can be hit is not.
                child: SizedBox(
                  height: YfSize.minTap,
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: YfSpace.xs),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(YfRadii.pill),
                      ),
                      child: Text(
                        s,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.small.copyWith(color: p.ink),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
