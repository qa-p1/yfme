import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'pictures.dart';
import 'thing_body.dart' show codeStyle;

/// One piece of a saved page: `h`, `p`, `img`, `quote`, `list`, `code`, `table` or `line`.
@immutable
class PageBlock {
  const PageBlock({
    this.t = 'p',
    this.text = '',
    this.level = 0,
    this.items = const [],
    this.numbers = false,
    this.marks = const [],
    this.root = '',
    this.w = 0,
    this.h = 0,
  });

  factory PageBlock.of(Map<String, Object?> j) => PageBlock(
    t: str(j['t']),
    text: str(j['text']),
    level: whole(j['level']),
    items: listOf(j['items'], str),
    numbers: yes(j['numbers']),
    marks: [
      for (final m in listOf(j['marks'], (x) => x is List ? x : const <Object?>[]))
        if (m.length > 2) (whole(m[0]), whole(m[1]), str(m[2])),
    ],
    root: str(j['root']),
    w: whole(j['w']),
    h: whole(j['h']),
  );

  final String t;
  final String text;
  final int level;
  final List<String> items;
  final bool numbers;

  /// From, to, and what it is: `b`, `i`, `c`, or an address.
  final List<(int, int, String)> marks;
  final String root;
  final int w;
  final int h;

  /// All words in it, for translating.
  String get words => items.isEmpty ? text : items.join('\n');

  /// The same with other words. What was bold or a link in the old ones means nothing in these.
  PageBlock saying(String words) => PageBlock(
    t: t,
    text: items.isEmpty ? words : text,
    level: level,
    items: items.isEmpty ? items : words.split('\n'),
    numbers: numbers,
    root: root,
    w: w,
    h: h,
  );
}

/// A saved page with the kit's own text styles, as a sliver. Words can be marked, and a note can stand below a paragraph.
class PageBlocks extends StatelessWidget {
  const PageBlocks({
    super.key,
    required this.blocks,
    this.marked = const {},
    this.notes = const {},
    this.onMark,
    this.onNote,
    this.onLink,
    this.gap = YfSpace.blocks,
  });

  final List<PageBlock> blocks;

  /// Which letters are marked, by the number of the block.
  final Map<int, List<(int, int)>> marked;

  /// What was written next to a block.
  final Map<int, String> notes;

  /// Letters were marked, or are not any more.
  final void Function(int block, int from, int to, {required bool on})? onMark;
  final ValueChanged<int>? onNote;
  final ValueChanged<Uri>? onLink;
  final double gap;

  @override
  Widget build(BuildContext context) => SliverList.separated(
    itemCount: blocks.length,
    separatorBuilder: (_, _) => SizedBox(height: gap),
    itemBuilder: (context, i) {
      final note = notes[i] ?? '';
      final block = _Block(this, i);
      if (note.isEmpty) return block;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          block,
          _Note(note, onTap: onNote == null ? null : () => onNote!(i)),
        ],
      );
    },
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.onTap});
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => YfCard(
    padding: const EdgeInsets.all(YfSpace.blocks),
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.xs,
      children: [
        Text('My note', style: YfType.caption.copyWith(color: context.yf.inkSoft)),
        Text(text, style: YfType.body.copyWith(color: context.yf.ink)),
      ],
    ),
  );
}

class _Block extends StatelessWidget {
  const _Block(this.page, this.i);
  final PageBlocks page;
  final int i;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final b = page.blocks[i];
    final body = YfType.body.copyWith(fontSize: YfType.number.fontSize, height: 1.5, color: p.ink);
    switch (b.t) {
      case 'h':
        return Semantics(
          header: true,
          child: _Words(
            page,
            i,
            (b.level <= 1
                    ? YfType.headline
                    : b.level == 2
                    ? YfType.heading
                    : YfType.title)
                .copyWith(color: p.ink),
          ),
        );
      case 'img':
        final image = Pictures.of(context)(
          FileRef(role: 'part', root: b.root, name: 'page.jpg', mime: 'image/jpeg'),
        );
        if (image == null) return const SizedBox.shrink();
        final shape = b.w > 0 && b.h > 0 ? b.w / b.h : null;
        Widget picture = Image(
          image: image,
          fit: BoxFit.cover,
          semanticLabel: b.text.isEmpty ? 'Picture' : b.text,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Container(
            height: 80,
            alignment: Alignment.center,
            color: p.raised,
            child: Icon(Ph.imageBroken, color: p.inkSoft),
          ),
        );
        if (shape != null) picture = AspectRatio(aspectRatio: shape.clamp(.3, 6), child: picture);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.s,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(YfRadii.card), child: picture),
            if (b.text.isNotEmpty) Text(b.text, style: YfType.caption.copyWith(color: p.inkSoft)),
          ],
        );
      case 'quote':
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              Container(
                width: YfSpace.xs,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(YfRadii.pill),
                ),
              ),
              Expanded(child: _Words(page, i, body.copyWith(color: p.inkSoft))),
            ],
          ),
        );
      case 'code':
        return YfCard(
          radius: YfRadii.chip,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(b.text, style: codeStyle(context)),
          ),
        );
      case 'list':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.xs,
          children: [
            for (final (n, item) in b.items.indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(26),
                    child: Text(b.numbers ? '${n + 1}.' : '•', style: body),
                  ),
                  Expanded(child: SelectableText(item, style: body)),
                ],
              ),
          ],
        );
      case 'table':
        final rows = [for (final r in b.items) r.split('\t')];
        final wide = rows.fold(1, (n, r) => r.length > n ? r.length : n);
        return Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(YfRadii.chip),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.symmetric(inside: BorderSide(color: p.line)),
              children: [
                for (final (n, r) in rows.indexed)
                  TableRow(
                    children: [
                      for (var c = 0; c < wide; c++)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Padding(
                            padding: const EdgeInsets.all(YfSpace.cards),
                            child: Text(
                              r.elementAtOrNull(c) ?? '',
                              style: (n == 0 ? YfType.strong : YfType.body).copyWith(color: p.ink),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      case 'line':
        return Divider(color: p.line, height: YfSpace.xl);
      default:
        return _Words(page, i, body);
    }
  }
}

/// The words of a paragraph, to be marked.
class _Words extends StatefulWidget {
  const _Words(this.page, this.i, this.style);
  final PageBlocks page;
  final int i;
  final TextStyle style;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  final _links = <TapGestureRecognizer>[];

  void _forget() {
    for (final l in _links) {
      l.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  List<(int, int)> get _marked => widget.page.marked[widget.i] ?? const [];

  @override
  Widget build(BuildContext context) {
    _forget();
    final (page, i) = (widget.page, widget.i);
    return SelectableText.rich(
      _span(context),
      style: widget.style,
      contextMenuBuilder: (context, field) {
        final s = field.textEditingValue.selection;
        final (a, b) = (s.isValid ? s.start : 0, s.isValid ? s.end : 0);
        final on = _marked.any((m) => m.$1 < b && a < m.$2);
        void done(VoidCallback act) {
          field.hideToolbar();
          act();
        }

        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: field.contextMenuAnchors,
          buttonItems: [
            if (page.onMark != null && a < b)
              ContextMenuButtonItem(
                label: on ? 'Take the mark off' : 'Mark',
                onPressed: () => done(() => page.onMark!(i, a, b, on: !on)),
              ),
            if (page.onNote != null)
              ContextMenuButtonItem(
                label: (page.notes[i] ?? '').isEmpty ? 'Write a note' : 'Change the note',
                onPressed: () => done(() => page.onNote!(i)),
              ),
            ...field.contextMenuButtonItems,
          ],
        );
      },
    );
  }

  TextSpan _span(BuildContext context) {
    final p = context.yf;
    final b = widget.page.blocks[widget.i];
    final text = b.text;
    int at(int x) => x.clamp(0, text.length);
    final cuts = {
      0,
      text.length,
      for (final m in b.marks) ...[at(m.$1), at(m.$2)],
      for (final m in _marked) ...[at(m.$1), at(m.$2)],
    }.toList()..sort();
    return TextSpan(
      children: [
        for (var n = 1; n < cuts.length; n++)
          () {
            final from = cuts[n - 1];
            final here = [
              for (final m in b.marks)
                if (m.$1 <= from && from < m.$2) m.$3,
            ];
            final link = here.where((m) => m.length > 1).firstOrNull;
            var style = const TextStyle();
            if (here.contains('b')) style = widget.style.weight(700);
            if (here.contains('c')) style = codeStyle(context);
            TapGestureRecognizer? tap;
            final to = link == null ? null : Uri.tryParse(link);
            if (to != null && widget.page.onLink != null) {
              tap = TapGestureRecognizer()..onTap = () => widget.page.onLink!(to);
              _links.add(tap);
            }
            return TextSpan(
              text: text.substring(from, cuts[n]),
              recognizer: tap,
              mouseCursor: tap == null ? null : SystemMouseCursors.click,
              style: style.copyWith(
                fontStyle: here.contains('i') ? FontStyle.italic : null,
                color: link == null ? null : p.accentText,
                decoration: link == null ? null : TextDecoration.underline,
                decorationColor: link == null ? null : p.accentText,
                backgroundColor: _marked.any((m) => m.$1 <= from && from < m.$2)
                    ? p.accentSoft
                    : null,
              ),
            );
          }(),
      ],
    );
  }
}
