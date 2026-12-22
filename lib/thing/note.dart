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

/// Something written: a note, a text or a list. What is not written like this, a sum or a reminder, has its own look in
/// [PlainPage].
class NotePage extends ConsumerWidget {
  const NotePage({super.key, this.thing});

  /// Without a thing it is a new one.
  final String? thing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = thing;
    if (id == null) return const NoteEditor();
    final t = ref.watch(thingProvider(id)).value;
    if (t == null) return const YfPage(title: '', children: []);
    return const {'note', 'text', 'list'}.contains(t.kind)
        ? NoteEditor(key: ValueKey(id), thing: t)
        : PlainPage(t, key: ValueKey(id));
  }
}

/// Writing, line by line.
class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.thing});

  /// As it is now. Null for a new note.
  final Thing? thing;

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

class _NoteEditorState extends ConsumerState<NoteEditor> {
  late final NoteDoc _doc = widget.thing == null ? NoteDoc() : NoteDoc.of(widget.thing!);
  late final NoteKeeper _keeper = NoteKeeper(
    ref.read(coreProvider),
    _doc,
    id: widget.thing?.id,
    next: ref.read(nextDropProvider),
    onDropped: (_) {
      if (!mounted) return;
      if (!ref.read(nextDropProvider).isPlain) ref.read(nextDropProvider.notifier).clear();
      setState(() {});
    },
    onFailed: (e) => mounted ? showFailure(context, e) : null,
  );
  late final AppLifecycleListener _life = AppLifecycleListener(
    onHide: () => _keeper.now().ignore(),
    onExitRequested: () async {
      await _keeper.now();
      return AppExitResponse.exit;
    },
  );
  final _fields = <String, _Field>{};
  final _scroll = ScrollController();

  /// The line that was written in last, for the buttons below.
  String? _at;

  /// The next letters are bold, or not, whatever stands before them.
  bool? _bold;
  bool _busy = false;
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    // Made now, because they may not ask for anything any more when the page goes.
    _keeper;
    _life;
    if (widget.thing == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _go((line: _doc.lines.first.id, at: 0)));
    }
  }

  @override
  void didUpdateWidget(NoteEditor old) {
    super.didUpdateWidget(old);
    final t = widget.thing;
    if (t != null && _doc.take(t)) _show();
  }

  @override
  void dispose() {
    _keeper.close();
    _life.dispose();
    _scroll.dispose();
    for (final f in _fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  _Field _field(String id) => _fields.putIfAbsent(id, () {
    final f = _Field(_doc.line(id)!);
    f.focus.addListener(() {
      if (!mounted) return;
      setState(() {
        if (f.focus.hasFocus) _at = id;
        _bold = null;
      });
    });
    return f;
  });

  bool get _writing => _fields.values.any((f) => f.focus.hasFocus);

  /// Brings every field to what the note says now.
  void _show([Spot? spot]) {
    for (final id in _fields.keys.toList()) {
      final l = _doc.line(id);
      if (l == null) {
        final f = _fields.remove(id)!;
        // It may still be on the screen until the next frame.
        WidgetsBinding.instance.addPostFrameCallback((_) => f.dispose());
      } else {
        _fields[id]!.text.show(l, cursor: spot?.line == id ? spot!.at : null);
      }
    }
    setState(() {});
    if (spot != null) _go(spot);
  }

  /// Puts the cursor somewhere, once its line is there.
  void _go(Spot spot) {
    if (!mounted || _doc.line(spot.line) == null) return;
    final f = _field(spot.line);
    f.text.selection = TextSelection.collapsed(offset: spot.at.clamp(0, f.text.words.length) + 1);
    f.focus.requestFocus();
  }

  void _changed([Spot? spot]) {
    _show(spot);
    _keeper.soon();
  }

  void _edit(String id, String words, int cursor) {
    final spot = _doc.type(id, words, cursor: cursor, asBold: _bold);
    if (spot != null) {
      _changed(spot);
    } else {
      final f = _fields[id];
      final l = _doc.line(id);
      if (f != null && l != null) f.text.show(l);
      setState(() {});
      _keeper.soon();
    }
  }

  void _back(String id) {
    final spot = _doc.joinBack(id);
    if (spot != null) _changed(spot);
  }

  void _step(String id, bool down) {
    final all = [
      titleLine,
      for (final l in _doc.lines)
        if (!l.block) l.id,
    ];
    final next = all.elementAtOrNull(all.indexOf(id) + (down ? 1 : -1));
    if (all.indexOf(id) == 0 && !down || next == null) return;
    final column = _fields[id]?.text.at.start ?? 0;
    _go((line: next, at: column));
  }

  void _undo() => _changed(_doc.undo());
  void _redo() => _changed(_doc.redo());

  // ---- the buttons below ----

  /// The line the buttons are for. Without one, the last that can be written in.
  Line? get _line {
    final l = _at == null || _at == titleLine ? null : _doc.line(_at!);
    if (l != null && !l.block) return l;
    return _doc.lines.where((l) => !l.block).lastOrNull;
  }

  bool get _isBold {
    final l = _line;
    if (l == null) return false;
    final at = _fields[l.id]?.text.at ?? const TextRange.collapsed(0);
    return _bold ?? _doc.isBold(l.id, at.start, at.end);
  }

  void _makeBold() {
    final l = _line;
    if (l == null) return;
    final f = _field(l.id);
    final at = f.text.at;
    if (at.isCollapsed) {
      final next = !_isBold;
      if (!f.focus.hasFocus) _go((line: l.id, at: at.start));
      setState(() => _bold = next);
      return;
    }
    _doc.setBold(l.id, at.start, at.end, on: !_isBold);
    _changed();
  }

  void _make(String t) {
    final l = _line;
    if (l == null || _doc.isList) return _addLine(t);
    // On words it makes them one of a list. Without a line in use, it begins a new one below.
    if (!_writing && l.s.isNotEmpty) return _addLine(t);
    _doc.make(l.id, t);
    final at = _fields[l.id]?.text.at.start ?? 0;
    _changed((line: l.id, at: at));
  }

  void _addLine(String t) => _changed((line: _doc.add(_writing ? _at : null, t: t), at: 0));

  void _table() {
    final id = _doc.add(_place, t: 'table', rows: TableBlock.empty);
    _changed();
    _reveal(id);
  }

  String? get _place => _at == titleLine ? null : _at;

  void _reveal(String id) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients && _doc.lines.lastOrNull?.id != null) {
      final i = _doc.indexOf(id);
      if (i >= _doc.lines.length - 2) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  Future<void> _attach({required bool pictures}) async {
    final place = _place;
    setState(() => _busy = true);
    try {
      final picker = ref.read(pickerProvider);
      final files = pictures ? await picker.photos() : await picker.files();
      if (files.isEmpty) return;
      final all = await _keeper.attach(ref.read(passingProvider), files);
      if (!mounted) return;
      var after = place;
      for (final f in all) {
        final picture = str(f['mime']).startsWith('image/');
        after = _doc.add(after, t: picture ? 'img' : 'file', file: f);
      }
      _changed();
      await _keeper.now();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A drawing of its own page. [old] is one that is changed.
  Future<void> _draw([Line? old]) async {
    final place = _place;
    final passing = ref.read(passingProvider);
    var sheet = PenSheet();
    final lines = object(old?.more['lines']);
    try {
      if (lines.isNotEmpty) sheet = await readSheet(ref.read(coreProvider), passing, lines);
      if (!mounted) return;
      final done = await Navigator.of(context)
          .push<PenSheet>(MaterialPageRoute(builder: (_) => DrawInNote(sheet)));
      if (done == null || done.isEmpty || !mounted) return;
      setState(() => _busy = true);
      final png = await passing.write(await ref.read(sheetPictureProvider)(done), 'Drawing.png');
      final pens = await passing.write(sheetBytes(done), 'lines.json');
      final got = await _keeper.attach(passing, [
        DropFile(path: png, name: 'Drawing.png', take: true),
        DropFile(path: pens, name: 'lines.json', take: true),
      ]);
      if (!mounted) return;
      final file = {...got.first, 'w': 1600, 'h': (1600 / (done.shape ?? 1)).round()};
      final id = old?.id ?? _doc.add(place, t: 'draw', file: file);
      final now = _doc.line(id);
      if (now != null) _doc.replace(now.withMore({'lines': got.last}).copyWith(file: file));
      _changed();
      await _keeper.now();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- links, pictures and files ----

  ({Line line, Span span})? get _link {
    final l = _line;
    if (l == null || !_writing) return null;
    final at = _fields[l.id]?.text.at.start ?? -1;
    for (final s in [
      ...l.links,
      for (final m in webAddress.allMatches(l.s)) Span(m.start, m.end, m[0]),
    ]) {
      if (s.a <= at && at <= s.b) return (line: l, span: s);
    }
    return null;
  }

  Future<void> _open(Uri to) async {
    try {
      await ref.read(fileOpenerProvider).link(to);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  Future<void> _askLink() async {
    final l = _line;
    if (l == null) return;
    final old = _link;
    final marked = _field(l.id).text.at;
    final at = old != null && marked.isCollapsed
        ? TextRange(start: old.span.a, end: old.span.b)
        : marked;
    final got = await showYfSheet<(String, String)>(
      context,
      builder: (_) => _LinkSheet(words: at.textInside(l.s), url: old?.span.url ?? ''),
    );
    if (got == null || !mounted) return;
    final now = _doc.line(l.id);
    if (now == null || at.end > now.s.length) return;
    final (words, url) = got;
    if (url.isEmpty) {
      _doc.setLink(l.id, at.start, at.end, null);
    } else {
      final text = words.trim().isEmpty ? url : words.trim();
      if (text != at.textInside(now.s)) {
        _doc.type(l.id, now.s.replaceRange(at.start, at.end, text));
      }
      _doc.setLink(l.id, at.start, at.start + text.length, url);
    }
    _changed((line: l.id, at: at.start + (words.trim().isEmpty ? url : words.trim()).length));
  }

  void _tapped(Line l) {
    final f = l.ref;
    if (l.t == 'draw' && l.more['lines'] != null) {
      _draw(l).ignore();
    } else if (f != null && l.t != 'file') {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => _PictureAlone(f)))
          .ignore();
    } else if (f != null) {
      _open(ref.read(coreProvider).file(f.root, f.name)).ignore();
    }
  }

  Future<void> _held(Line l) async {
    final what = switch (l.t) {
      'file' => l.ref?.name ?? 'File',
      'draw' => 'Drawing',
      _ => 'Picture',
    };
    final i = _doc.indexOf(l.id);
    final act = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          Text(what, style: YfType.heading.copyWith(color: context.yf.ink)),
          for (final (icon, text, act) in [
            (Ph.arrowSquareOut, l.t == 'draw' ? 'Change it' : 'Open', 'open'),
            if (i > 0) (Ph.arrowUp, 'Move it up', 'up'),
            if (i < _doc.lines.length - 1) (Ph.arrowDown, 'Move it down', 'down'),
            (Ph.trash, 'Take it out of the note', 'out'),
          ])
            YfRow(icon: icon, title: text, onTap: () => Navigator.of(context).pop(act)),
        ],
      ),
    );
    if (!mounted) return;
    switch (act) {
      case 'open':
        _tapped(l);
      case 'up' || 'down':
        _doc.move(l.id, act == 'up' ? -1 : 1);
        _changed();
      case 'out':
        _doc.removeLine(l.id);
        _changed();
    }
  }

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
                  child: NoteToolbar(
                    line: _writing ? _line : null,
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

/// The end of a list: one more line.
class _AddLine extends StatelessWidget {
  const _AddLine(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      YfQuietButton(label: 'Add a line', icon: Ph.plus, onPage: true, onTap: onTap);
}

/// A note that waits for its day.
class _Later extends StatelessWidget {
  const _Later(this.day, {required this.onOpen});
  final DateTime day;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => YfPage(
    title: '',
    children: [
      const SizedBox(height: YfSpace.xxl),
      YfEmpty(
        icon: Ph.envelopeSimple,
        title: 'It opens on ${sayDate(day, year: true)}',
        detail: 'You wrote this for later.',
        action: YfQuietButton(
          label: 'Read it now',
          icon: Ph.envelopeSimpleOpen,
          expand: false,
          onPage: true,
          onTap: onOpen,
        ),
      ),
    ],
  );
}

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.words, required this.url});
  final String words;
  final String url;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _words = TextEditingController(text: widget.words);
  late final _url = TextEditingController(text: widget.url);
  String? _wrong;

  @override
  void dispose() {
    _words.dispose();
    _url.dispose();
    super.dispose();
  }

  void _done() {
    var url = _url.text.trim();
    if (!url.contains(':') && url.contains('.')) url = 'https://$url';
    final at = Uri.tryParse(url);
    if (at == null || !const {'http', 'https', 'mailto', 'tel'}.contains(at.scheme)) {
      setState(() => _wrong = 'Write an address, like walks.example');
      return;
    }
    Navigator.of(context).pop((_words.text, url));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('Link', style: YfType.heading.copyWith(color: context.yf.ink)),
      PlainField(controller: _words, label: 'Words'),
      PlainField(
        controller: _url,
        label: 'Address',
        error: _wrong,
        keyboard: TextInputType.url,
        autofocus: true,
        onSubmitted: _done,
      ),
      YfPrimaryButton(label: 'Put it in', icon: Ph.check, onTap: _done),
      if (widget.url.isNotEmpty)
        YfQuietButton(
          label: 'Only words again',
          icon: Ph.linkBreak,
          onTap: () => Navigator.of(context).pop((widget.words, '')),
        ),
    ],
  );
}

/// A picture of a note on the whole screen.
class _PictureAlone extends StatelessWidget {
  const _PictureAlone(this.file);
  final FileRef file;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        InteractiveViewer(
          maxScale: 8,
          child: Semantics(
            label: file.name,
            image: true,
            child: ThingPicture(
              file.copyWith(mime: ''),
              kind: 'photo',
              radius: 0,
              fit: BoxFit.contain,
              color: context.yf.bg,
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Padding(
              padding: const EdgeInsets.all(YfSpace.cards),
              child: YfIconButton(
                icon: Ph.x,
                label: 'Close',
                color: context.yf.surface,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
