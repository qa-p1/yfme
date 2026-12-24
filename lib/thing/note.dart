import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/open_file.dart';
import '../system/passing.dart';
import '../system/pick.dart';
import '../ui/plain_field.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import 'draw/board.dart';
import 'note/blocks.dart';
import 'note/doc.dart';
import 'note/keeper.dart';
import 'note/line_field.dart';
import 'note/plain.dart';
import 'note/toolbar.dart';

part 'note/actions.dart';
part 'note/sheets.dart';

/// Something written: a note, a text or a list. What is not written like this, a sum or a reminder, has its own look in
/// [PlainPage].
class NotePage extends ConsumerWidget {
  const NotePage({super.key, this.thing, this.list = false});

  /// Without a thing it is a new one.
  final String? thing;

  /// The new one is a list to tick off.
  final bool list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = thing;
    if (id == null) return NoteEditor(list: list);
    final t = ref.watch(thingProvider(id)).value;
    if (t == null) return const YfPage(title: '', children: []);
    return const {'note', 'text', 'list'}.contains(t.kind)
        ? NoteEditor(key: ValueKey(id), thing: t)
        : PlainPage(t, key: ValueKey(id));
  }
}

/// Writing, line by line.
class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.thing, this.list = false});

  /// As it is now. Null for a new note.
  final Thing? thing;

  /// A new one is a list.
  final bool list;

  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _Field {
  _Field(Line l) : text = LineController(l);
  final LineController text;
  final focus = FocusNode();

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

class _NoteEditorState extends _NoteActions {
  // ---- the page ----

  @override
  Widget build(BuildContext context) {
    final t =
        widget.thing ?? (_keeper.id == null ? null : ref.watch(thingProvider(_keeper.id!)).value);
    if (widget.thing == null && t != null && _doc.take(t)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _show() : null);
    }
    final opens = momentOr(t?.f['opens']);
    if (!_opened && opens != null && opens.isAfter(Clock.now())) {
      return _Later(opens, onOpen: () => setState(() => _opened = true));
    }
    final link = _link;
    final page = Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: context.yfWide ? 760 : YfSize.pageMax),
                  child: CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                        sliver: _body(context, t),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!_doc.isList)
              Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: context.yfWide ? 760 : YfSize.pageMax),
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onFocusChange: (on) => setState(() => _tools = on),
                    child: NoteToolbar(
                      line: _writing || _tools && _at != null ? _line : null,
                      bold: _isBold,
                      busy: _busy,
                      openLink: link == null
                          ? null
                          : () => _open(Uri.tryParse(link.span.url ?? '') ?? Uri()).ignore(),
                      onBold: _makeBold,
                      onMake: _make,
                      onTable: _table,
                      onDraw: () => _draw().ignore(),
                      onPicture: () => _attach(pictures: true).ignore(),
                      onFile: () => _attach(pictures: false).ignore(),
                      onLink: () => _askLink().ignore(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Actions(
      actions: {
        UndoTextIntent: CallbackAction<UndoTextIntent>(onInvoke: (_) => _undo()),
        RedoTextIntent: CallbackAction<RedoTextIntent>(onInvoke: (_) => _redo()),
      },
      child: CallbackShortcuts(
        bindings: {
          for (final (ctrl, meta) in const [(true, false), (false, true)]) ...{
            SingleActivator(LogicalKeyboardKey.keyB, control: ctrl, meta: meta): _makeBold,
            SingleActivator(LogicalKeyboardKey.keyK, control: ctrl, meta: meta): () =>
                _askLink().ignore(),
            SingleActivator(LogicalKeyboardKey.keyZ, control: ctrl, meta: meta): _undo,
            SingleActivator(LogicalKeyboardKey.keyZ, control: ctrl, meta: meta, shift: true): _redo,
          },
        },
        child: page,
      ),
    );
  }

  Widget _body(BuildContext context, Thing? t) {
    final lines = _doc.lines;
    // Ticks that follow each other stand on one card.
    final groups = <List<int>>[];
    for (var i = 0; i < lines.length; i++) {
      final joins = i > 0 && lines[i].t == 'check' && lines[i - 1].t == 'check';
      joins ? groups.last.add(i) : groups.add([i]);
    }
    final foot = [
      if (_doc.isList) _AddLine(() => _addLine('check')),
      if (_doc.isList && lines.any((l) => l.done))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: YfQuietButton(
            label: 'Take out what is done',
            icon: Ph.broom,
            expand: false,
            onPage: true,
            onTap: () {
              final n = _doc.removeDone();
              _changed();
              showYfToast(
                context,
                'Took out ${sayCount(n, 'line')}',
                action: 'Undo',
                onAction: _undo,
              );
            },
          ),
        ),
    ];
    final plain = _doc.kind == 'text';
    final head = [
      YfTopBar(
        title: '',
        actions: [
          YfIconButton(
            icon: Ph.arrowCounterClockwise,
            label: 'Undo',
            onTap: _doc.canUndo ? _undo : null,
          ),
          if (_doc.canRedo) YfIconButton(icon: Ph.arrowClockwise, label: 'Redo', onTap: _redo),
          if (t != null) ...[
            YfIconButton(
              icon: t.pinned ? PhFill.pushPin : Ph.pushPin,
              label: t.pinned ? 'Unpin' : 'Pin',
              iconColor: t.pinned ? context.yf.accent : null,
              onTap: () => ref.run(SetField(t.id, 'pinned', t.pinned ? null : true)).ignore(),
            ),
            YfIconButton(
              icon: Ph.dotsThree,
              label: 'More',
              onTap: () => context.push('/hold/${t.id}').ignore(),
            ),
          ],
        ],
      ),
      if (!plain || _doc.title.isNotEmpty)
        LineField(
          controller: _field(titleLine).text,
          focus: _field(titleLine).focus,
          style: YfType.display.copyWith(color: context.yf.ink),
          hint: 'Title',
          label: 'Title',
          onEdit: (words, at) => _edit(titleLine, words, at),
          onBack: () {},
          onStep: (down) => _step(titleLine, down),
        ),
    ];
    return SliverList.separated(
      itemCount: head.length + groups.length + foot.length,
      separatorBuilder: (_, i) => SizedBox(
        height: i < head.length ? YfSpace.l : _gap(groups.elementAtOrNull(i - head.length), lines),
      ),
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        final n = i - head.length;
        if (n >= groups.length) return foot[n - groups.length];
        final g = groups[n];
        final first = lines[g.first];
        return KeyedSubtree(
          key: ValueKey(first.id),
          child: first.t == 'check'
              ? YfCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final j in g) _check(context, lines[j])],
                  ),
                )
              : _one(context, first, g.first),
        );
      },
    );
  }

  /// Lines of a list stand closer together than paragraphs.
  double _gap(List<int>? group, List<Line> lines) {
    if (group == null) return YfSpace.l;
    final (a, b) = (lines[group.last], lines.elementAtOrNull(group.last + 1));
    const listed = {'bullet', 'num'};
    return b != null && listed.contains(a.t) && a.t == b.t ? YfSpace.xs : YfSpace.l;
  }

  Widget _text(Line l, {String? hint}) {
    final f = _field(l.id);
    return LineField(
      key: ValueKey('text ${l.id}'),
      controller: f.text,
      focus: f.focus,
      style: lineStyle(context, l),
      hint: hint,
      onEdit: (words, at) => _edit(l.id, words, at),
      onBack: () => _back(l.id),
      onStep: (down) => _step(l.id, down),
      menu: () => [
        ContextMenuButtonItem(
          label: _isBold ? 'Not bold' : 'Bold',
          onPressed: () {
            ContextMenuController.removeAny();
            _makeBold();
          },
        ),
        ContextMenuButtonItem(
          label: 'Link',
          onPressed: () {
            ContextMenuController.removeAny();
            _askLink().ignore();
          },
        ),
      ],
    );
  }

  Widget _check(BuildContext context, Line l) {
    final p = context.yf;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Transform.translate(
          offset: const Offset(-10, 0),
          child: Semantics(
            checked: l.done,
            child: YfPress(
              radius: YfSize.minTap / 2,
              label: l.s.isEmpty ? 'Empty line' : l.s,
              haptic: true,
              onTap: () {
                _doc.tick(l.id);
                _changed();
              },
              child: SizedBox.square(
                dimension: YfSize.minTap,
                child: Icon(
                  l.done ? PhFill.checkCircle : Ph.circle,
                  size: 24,
                  color: l.done ? p.accent : p.inkSoft,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Transform.translate(
            offset: const Offset(-8, 0),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11.5),
              child: _text(l, hint: 'Something to tick off'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _one(BuildContext context, Line l, int i) {
    final p = context.yf;
    Widget marked(Widget sign) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: MediaQuery.textScalerOf(context).scale(26), child: sign),
        Expanded(child: _text(l)),
      ],
    );
    final style = lineStyle(context, l);
    return switch (l.t) {
      'img' || 'draw' => PictureBlock(l, onTap: () => _tapped(l), onHold: () => _held(l).ignore()),
      'file' => FileBlock(l, onTap: () => _tapped(l), onHold: () => _held(l).ignore()),
      'table' => TableBlock(
        l,
        onChange: (rows, {typed = false}) {
          _doc.replace((_doc.line(l.id) ?? l).copyWith(rows: rows), typed: typed);
          _changed();
        },
        onRemove: () {
          _doc.removeLine(l.id);
          _changed();
        },
      ),
      'bullet' => marked(Text('•', style: style)),
      'num' => marked(Text('${_doc.numberOf(i)}.', style: style)),
      'quote' => IntrinsicHeight(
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
            Expanded(child: _text(l)),
          ],
        ),
      ),
      'code' => YfCard(
        padding: const EdgeInsets.all(YfSpace.m),
        radius: YfRadii.chip,
        child: _text(l),
      ),
      _ => _text(l, hint: _doc.lines.length == 1 ? 'Write' : null),
    };
  }
}
