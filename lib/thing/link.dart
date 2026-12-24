import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/maps.dart';
import '../system/open_file.dart';
import '../ui/page_blocks.dart';
import '../ui/say.dart';
import '../ui/slider_row.dart';
import '../ui/thing_picture.dart';
import 'saving.dart';
import 'translate.dart';
import 'why.dart';

/// A page of the web, kept as clean text with its pictures. Words can be marked, and notes stand next to a paragraph.
class LinkPage extends ConsumerStatefulWidget {
  const LinkPage({super.key, required this.thing});

  final String thing;

  @override
  ConsumerState<LinkPage> createState() => _LinkPageState();
}

class _LinkPageState extends ConsumerState<LinkPage> {
  String? _to;

  @override
  void didUpdateWidget(LinkPage old) {
    super.didUpdateWidget(old);
    if (old.thing != widget.thing) _to = null;
  }

  /// `mark/<n>` holds what is marked in the paragraph `n`: `[[from, to]]`.
  Future<void> _mark(Thing t, int n, int from, int to, {required bool on}) async {
    final now = _marks(t)[n] ?? const [];
    final next = on
        ? _joined([...now, (from, to)])
        : [
            for (final m in now)
              // The whole mark goes that was touched. Half of one would be hard to hit.
              if (!(m.$1 < to && from < m.$2)) m,
          ];
    await ref.run(
      SetField(
        t.id,
        'mark/$n',
        next.isEmpty
            ? null
            : [
                for (final m in next) [m.$1, m.$2],
              ],
      ),
    );
  }

  static List<(int, int)> _joined(List<(int, int)> all) {
    final out = <(int, int)>[];
    for (final m in all..sort((a, b) => a.$1 - b.$1)) {
      final last = out.lastOrNull;
      if (last != null && m.$1 <= last.$2) {
        out.last = (last.$1, m.$2 > last.$2 ? m.$2 : last.$2);
      } else {
        out.add(m);
      }
    }
    return out;
  }

  static Map<int, List<(int, int)>> _marks(Thing t) => {
    for (final e in t.f.entries)
      if (e.key.startsWith('mark/') && int.tryParse(e.key.substring(5)) != null)
        int.parse(e.key.substring(5)): [
          for (final m in listOf(e.value, (x) => x is List ? x : const <Object?>[]))
            if (m.length > 1) (whole(m[0]), whole(m[1])),
        ],
  };

  /// `say/<n>` is what was written next to the paragraph `n`.
  static Map<int, String> _notes(Thing t) => {
    for (final e in t.f.entries)
      if (e.key.startsWith('say/') && int.tryParse(e.key.substring(4)) != null)
        int.parse(e.key.substring(4)): str(e.value),
  };

  Future<void> _note(Thing t, int n) async {
    final was = _notes(t)[n] ?? '';
    final now = await showYfSheet<String>(context, builder: (_) => _NoteSheet(was));
    if (now == null || now.trim() == was.trim() || !mounted) return;
    await ref.run(SetField(t.id, 'say/$n', now.trim().isEmpty ? null : now.trim()));
  }

  Future<void> _go(Uri to) async {
    try {
      await ref.read(fileOpenerProvider).link(to);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  bool _placing = false;

  /// A link that a map made is a place too: with a pin, and the way there in any maps app.
  Future<void> _asPlace(Thing t) async {
    setState(() => _placing = true);
    try {
      final spot = await ref.read(mapLinksProvider).read(t.link!.url);
      if (!mounted) return;
      final name = spot.name.isEmpty ? 'A place' : spot.name;
      final id = await ref.drop(
        Drop(
          kind: 'place',
          title: name,
          text: spot.address.isEmpty ? null : spot.address,
          more: {
            if (spot.hasPoint)
              'place': Place(lat: spot.lat!, lon: spot.lon!, metres: 30, name: name).toJson(),
          },
        ),
      );
      if (id != null && mounted) context.push('/thing/$id').ignore();
    } on Object catch (e) {
      if (!mounted) return;
      failureOf(e).code == 'not_found'
          ? showYfToast(context, 'The link does not say where the place is')
          : showFailure(context, e);
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thingProvider(widget.thing)).value;
    if (t == null) return const YfPage(title: '', children: []);
    final p = context.yf;
    final read = ref.watch(askProvider(Ask('blocks', {'thing': t.id})));
    var blocks = [for (final b in listOf(read.value?['blocks'], object)) PageBlock.of(b)];
    final to = _to;
    if (to != null) {
      blocks = [
        for (final b in blocks)
          b.t == 'code' || b.words.trim().isEmpty ? b : b.saying(inLanguage(ref, b.words, to)),
      ];
    }
    final page = object(t.f['page']);
    final kept = blocks.isNotEmpty;
    final picture = t.thumb();
    final host = str(page['site']).isNotEmpty ? str(page['site']) : t.link?.host ?? '';
    final minutes = whole(page['minutes']);
    final about = [
      if (str(page['by']).isNotEmpty) str(page['by']),
      if (host.isNotEmpty) host,
      if (minutes > 0) sayCount(minutes, 'minute'),
    ].join(', ');
    const gap = SizedBox(height: YfSpace.blocks);
    final body = <Widget>[
      if (SaveNotice.on(t)) SaveNotice(t),
      if (picture != null && (!kept || blocks.first.t != 'img'))
        ExcludeSemantics(
          child: ThingPicture(picture, kind: 'link', height: 190, radius: YfRadii.picture),
        ),
      Semantics(
        header: true,
        child: Text(
          t.name,
          // Smaller than on a page of yfme itself: names of articles are long.
          style: YfType.display.apply(fontSizeFactor: .77).copyWith(height: 1.05, color: p.ink),
        ),
      ),
      if (about.isNotEmpty) Text(about, style: YfType.caption.copyWith(color: p.inkSoft)),
      if (t.link != null && isMapLink(Uri.tryParse(t.link!.url) ?? Uri()))
        YfCard(
          child: YfRow(
            icon: Ph.mapPin,
            title: 'Keep it as a place',
            detail: _placing ? 'Looking the link up…' : 'With a pin, and the way there in any maps',
            onTap: _placing ? null : () => _asPlace(t).ignore(),
          ),
        ),
      if (t.note.trim().isNotEmpty) WhyCard(t),
      if (t.words.trim().isNotEmpty)
        SelectableText(t.words.trim(), style: YfType.body.copyWith(color: p.ink)),
      if (to != null) TranslateButton(to: to, sample: '', onPick: (x) => setState(() => _to = x)),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: context.yfWide ? 760 : YfSize.pageMax),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  sliver: SliverList.list(
                    children: [
                      YfTopBar(
                        title: '',
                        actions: [
                          if (kept) const YfPill('Saved copy', icon: Ph.check, accent: true),
                          YfIconButton(
                            icon: Ph.textAa,
                            label: 'Text size',
                            onTap: () => _look(t, blocks).ignore(),
                          ),
                          YfIconButton(
                            icon: Ph.dotsThree,
                            label: 'More',
                            onTap: () => context.push('/hold/${t.id}').ignore(),
                          ),
                        ],
                      ),
                      for (final w in body) ...[gap, w],
                      gap,
                    ],
                  ),
                ),
                if (kept)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: _way(
                      str(page['dir']) == 'rtl',
                      PageBlocks(
                        blocks: blocks,
                        // The marks stand on letters of the original.
                        marked: to == null ? _marks(t) : const {},
                        notes: _notes(t),
                        onMark: to != null
                            ? null
                            : (n, a, b, {required on}) => _mark(t, n, a, b, on: on).ignore(),
                        onNote: (n) => _note(t, n).ignore(),
                        onLink: (to) => _go(to).ignore(),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverToBoxAdapter(child: _missing(t, read)),
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    YfSpace.xxl,
                    20,
                    YfSpace.xxl + MediaQuery.paddingOf(context).bottom,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: YfCard.rows(gap: YfSpace.m, [
                      if (kept)
                        const YfRow(
                          icon: Ph.wifiSlash,
                          title: 'Works offline',
                          detail: 'Stays here even if the site goes away',
                        ),
                      YfRow(
                        icon: Ph.arrowSquareOut,
                        title: 'Open the live page',
                        trailing: const SizedBox.shrink(),
                        onTap: () => openOriginal(context, ref, t).ignore(),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A page in Arabic or Hebrew reads from the right, whatever language yfme has.
  Widget _way(bool right, Widget child) =>
      right ? Directionality(textDirection: TextDirection.rtl, child: child) : child;

  /// Why there is no page to read, and what helps.
  Widget _missing(Thing t, AsyncValue<Map<String, Object?>> read) {
    final p = context.yf;
    if (read.isLoading && !read.hasValue || SaveNotice.on(t)) return const SizedBox.shrink();
    final page = t.files.any((f) => f.role == 'page');
    if (read.hasError || page) {
      return YfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            Text(
              'The saved page is not on this device yet. It comes from the one that has it.',
              style: YfType.body.copyWith(color: p.ink),
            ),
            YfQuietButton(
              label: 'Get it',
              icon: Ph.arrowDown,
              onTap: () async {
                if (await ref.run(Get(t.id)) == null || !mounted) return;
                ref.invalidate(askProvider(Ask('blocks', {'thing': t.id})));
              },
            ),
          ],
        ),
      );
    }
    final text = t.text('read').trim();
    if (text.isNotEmpty) {
      return SelectableText(text, style: YfType.body.copyWith(color: p.ink));
    }
    return Text(
      'Only the link is kept. There was no text on the page that could be saved.',
      style: YfType.body.copyWith(color: p.inkSoft),
    );
  }

  Future<void> _look(Thing t, List<PageBlock> blocks) async {
    final sample = blocks.where((b) => b.t == 'p').firstOrNull?.words ?? t.name;
    final translate = await showYfSheet<bool>(
      context,
      builder: (context) => _LookSheet(translated: _to != null, may: blocks.isNotEmpty),
    );
    if (translate != true || !mounted) return;
    if (_to != null) return setState(() => _to = null);
    final to = await pickLanguage(context, sample);
    if (to != null && mounted) setState(() => _to = to);
  }
}

/// How large the letters are, as in Settings, and in which language.
class _LookSheet extends ConsumerStatefulWidget {
  const _LookSheet({required this.translated, required this.may});
  final bool translated;
  final bool may;

  @override
  ConsumerState<_LookSheet> createState() => _LookSheetState();
}

class _LookSheetState extends ConsumerState<_LookSheet> {
  double? _drag;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('Reading', style: YfType.heading.copyWith(color: context.yf.ink)),
      SliderRow(
        label: 'Text size',
        min: 80,
        max: 200,
        value: _drag ?? ref.now((s) => realOr(s.settings['text_size']) ?? 1) * 100,
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) async {
          await ref.run(Setting('text_size', v.round() / 100));
          if (mounted) setState(() => _drag = null);
        },
      ),
      Text(
        'It is the text size of all of yfme.',
        style: YfType.caption.copyWith(color: context.yf.inkSoft),
      ),
      if (widget.may)
        YfRow(
          icon: Ph.translate,
          title: widget.translated ? 'Show the original' : 'Translate the page',
          detail: widget.translated ? null : 'On this device. The original stays.',
          onTap: () => Navigator.of(context).pop(true),
        ),
    ],
  );
}

class _NoteSheet extends StatefulWidget {
  const _NoteSheet(this.was);
  final String was;

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final _text = TextEditingController(text: widget.was);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('My note', style: YfType.heading.copyWith(color: context.yf.ink)),
      TextField(
        controller: _text,
        autofocus: true,
        minLines: 2,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        style: YfType.body.copyWith(color: context.yf.ink),
        decoration: const InputDecoration(hintText: 'What comes to your mind here'),
      ),
      YfPrimaryButton(
        label: 'Keep it',
        icon: Ph.check,
        onTap: () => Navigator.of(context).pop(_text.text),
      ),
      if (widget.was.isNotEmpty)
        YfQuietButton(
          label: 'Take it away',
          icon: Ph.trash,
          danger: true,
          onTap: () => Navigator.of(context).pop(''),
        ),
    ],
  );
}
