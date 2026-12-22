import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/passing.dart';
import '../../system/pdf_book.dart';
import '../../system/pick.dart';
import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import '../../ui/say.dart';
import 'frame.dart';
import 'pages_panel.dart';
import 'pens.dart';
import 'signature.dart';

/// Edits a PDF: signs it, draws on it, puts its pages in another order, takes pages out and adds others.
class PdfEdit extends ConsumerStatefulWidget {
  const PdfEdit({
    super.key,
    required this.thing,
    required this.file,
    required this.index,
    this.tool,
    this.above,
  });
  final Thing thing;
  final FileRef file;

  /// Which of the thing's files it is.
  final int index;
  final String? tool;
  final Widget Function(bool changed)? above;

  @override
  ConsumerState<PdfEdit> createState() => _PdfEditState();
}

class _PdfEditState extends ConsumerState<PdfEdit> {
  static const _tools = [
    EditTool.sign,
    EditTool.draw,
    EditTool.pages,
    EditTool.join,
    EditTool.pictures,
  ];
  late EditTool _tool = EditTool.of(widget.tool, _tools) ?? EditTool.sign;

  PdfBook? _book;
  AppFailure? _bad;

  /// The pages that stay, in their order, by their old numbers from 1.
  List<int> _order = const [];
  final _before = <List<int>>[];
  int _at = 0;

  /// What is drawn on each page, by its old number.
  final _sheets = <int, PenSheet>{};
  Placed? _placed;

  /// Other files whose pages come after these.
  final _more = <DropFile>[];
  Making? _making;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _open().ignore();
  }

  @override
  void dispose() {
    _book?.close();
    for (final s in _sheets.values) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final core = ref.read(coreProvider);
      final book = await ref.read(pdfBookProvider)(core.file(widget.file.root, widget.file.name));
      if (!mounted) return book.close();
      setState(() {
        _book = book;
        _order = [for (var i = 1; i <= book.pages; i++) i];
      });
    } on Object catch (e) {
      if (mounted) setState(() => _bad = failureOf(e));
    }
  }

  int get _page => _order[_at.clamp(0, _order.length - 1)];
  double get _shape => _book?.shape(_page) ?? 210 / 297;

  PenSheet get _sheet => _sheets.putIfAbsent(
    _page,
    () =>
        PenSheet(shape: _shape, color: hexOf(YfSwatch.cobalt.color))
          ..addListener(() => mounted ? setState(() {}) : null),
  );

  bool get _reordered =>
      _book != null && !listEquals(_order, [for (var i = 1; i <= _book!.pages; i++) i]);
  bool get _drawn => _placed != null || _sheets.values.any((s) => !s.isEmpty);
  bool get _changed => _drawn || _reordered || _more.isNotEmpty;

  void _put() {
    final placed = _placed;
    if (placed == null) return;
    _placed = null;
    for (final l in placed.lines(_shape)) {
      _sheet.add(l);
    }
  }

  void _go(int to) => setState(() {
    _put();
    _at = to.clamp(0, _order.length - 1);
  });

  void _arrange(List<int> next) => setState(() {
    _put();
    _before.add(_order);
    final page = _page;
    _order = next;
    final now = next.indexOf(page);
    _at = now < 0 ? _at.clamp(0, next.length - 1) : now;
  });

  VoidCallback? get _undo {
    if (_book == null) return null;
    if (_placed != null) return () => setState(() => _placed = null);
    return switch (_tool) {
      EditTool.sign || EditTool.draw when _sheets[_page]?.canUndo ?? false => _sheet.undo,
      EditTool.pages when _before.isNotEmpty => () => setState(() {
        _order = _before.removeLast();
        _at = _at.clamp(0, _order.length - 1);
      }),
      EditTool.join when _more.isNotEmpty => () => setState(_more.removeLast),
      _ => null,
    };
  }

  Future<void> _add() async {
    try {
      final got = await ref.read(pickerProvider).files();
      if (!mounted) return;
      final fits = [
        for (final f in got)
          if (_joins.hasMatch(f.name ?? f.path ?? '')) f,
      ];
      setState(() => _more.addAll(fits));
      if (fits.length < got.length) {
        showYfToast(context, 'Only PDFs and pictures can be added');
      }
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  static final _joins = RegExp(r'\.(pdf|jpe?g|png|webp|gif|bmp|tiff?)$', caseSensitive: false);

  // ---- saving ----

  /// The PDF with every change: its path, size and pages.
  Future<Map<String, Object?>> _make() async {
    final core = ref.read(coreProvider);
    Map<String, Object?>? now;
    var from = <String, Object?>{
      'things': [widget.thing.id],
    };
    if (widget.index > 0) {
      // The core takes the first file of a thing, so another one is handed over by itself.
      final passing = ref.read(passingProvider);
      final bytes = await passing.read(core.file(widget.file.root, widget.file.name));
      from = {
        'paths': [await passing.write(bytes, 'pages.pdf')],
      };
    }
    Future<void> ask(Map<String, Object?> what, {List<String> after = const []}) async {
      now = await core.ask(
        Ask('pdf', {
          ...what,
          if (after.isEmpty) ...from else 'paths': [...listOf(from['paths'], str), ...after],
          if (after.isNotEmpty && from['things'] != null) 'things': from['things'],
        }),
      );
      from = {
        'paths': [str(now!['path'])],
      };
    }

    const wide = 1654;
    final stamps = [
      for (final MapEntry(key: page, value: sheet) in _sheets.entries)
        if (!sheet.isEmpty && _order.contains(page))
          {
            'page': page,
            'x': 0,
            'y': 0,
            'w': 1,
            'width': wide,
            'height': (wide / _book!.shape(page)).round(),
            'lines': [for (final l in sheet.lines) l.toJson()],
          },
    ];
    if (stamps.isNotEmpty) await ask({'do': 'stamp', 'stamps': stamps});
    if (_reordered) await ask({'do': 'order', 'pages': _order});
    if (_more.isNotEmpty) {
      // The files of a thing come after the paths, so this one has to be a path by now.
      if (now == null) await ask({'do': 'order', 'pages': _order});
      await ask({'do': 'join'}, after: [for (final f in _more) ?f.path]);
    }
    return now!;
  }

  Future<void> _save() async {
    if (_making != null) return;
    setState(() {
      _put();
      _making = const Making();
    });
    try {
      final made = await _make();
      if (!mounted) return;
      setState(() => _making = null);
      final path = str(made['path']);
      final kept = await keepMade(context, ref, widget.thing, (
        path: path,
        name: nameLike(widget.file.name, path),
        before: widget.file.size,
        size: whole(made['size']),
      ), inPlace: widget.thing.mains.length == 1);
      if (kept && mounted) _gone();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _making = null);
    }
  }

  void _gone() {
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop().ignore();
    });
  }

  /// Every page as a picture, all of them one new thing.
  Future<void> _pictures() async {
    if (_making != null) return;
    var stopped = false;
    void step(int n) =>
        setState(() => _making = Making(part: n / _order.length, stop: () => stopped = true));
    final passing = ref.read(passingProvider);
    PdfBook? made;
    setState(_put);
    step(0);
    try {
      var (book, pages) = (_book!, _order);
      if (_changed) {
        final path = str((await _make())['path']);
        made = book = await ref.read(pdfBookProvider)(
          path.startsWith('fake:') ? Uri.parse(path) : Uri.file(path),
        );
        pages = [for (var i = 1; i <= made.pages; i++) i];
      }
      final name = nameLike(widget.file.name, '.png').replaceFirst(RegExp(r'\.png$'), '');
      final files = <DropFile>[];
      for (final (i, page) in pages.indexed) {
        if (stopped || !mounted) return;
        final file = '$name ${i + 1}.png';
        files.add(
          DropFile(
            path: await passing.write(await book.picture(page), file),
            name: file,
            role: 'main',
            take: true,
          ),
        );
        if (mounted) step(i + 1);
      }
      if (stopped || !mounted) return;
      final id = await ref.drop(
        Drop(title: name, hidden: widget.thing.yes('hidden'), files: files),
      );
      if (id != null && mounted) sayKept(context, id);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      made?.close();
      if (mounted) setState(() => _making = null);
    }
  }

  // ---- the page ----

  @override
  Widget build(BuildContext context) => EditFrame(
    stage: _stage(context),
    above: widget.above?.call(_changed),
    tools: _tools,
    tool: _tool,
    onTool: (t) => setState(() {
      if (t != EditTool.sign) _put();
      _tool = t;
    }),
    panel: _panel(context),
    changed: _changed && !_left && _book != null,
    onSave: () => _save().ignore(),
    onUndo: _undo,
    making: _making,
  );

  Widget _stage(BuildContext context) {
    final book = _book;
    if (book == null) {
      return EditStage(
        child: Center(
          child: Icon(
            _bad?.code == 'locked' ? Ph.lockKey : Ph.filePdf,
            size: 56,
            color: context.yf.inkSoft,
          ),
        ),
      );
    }
    final several = _order.length > 1;
    return EditStage(
      shape: _shape,
      over: _tool == EditTool.draw
          ? HoldsPage(
              child: PenCanvas(
                key: ValueKey(_page),
                sheet: _sheet,
                dots: false,
                fill: false,
                radius: 0,
                label: 'Draw on page ${_at + 1}',
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                if (_sheets[_page] case final s?)
                  CustomPaint(painter: SheetPainter(s, s.items.length)),
                if (_placed case final placed?)
                  PlaceBox(
                    value: placed,
                    shape: _shape,
                    onChanged: (x) => setState(() => _placed = x),
                  ),
              ],
            ),
      extra: [
        if (several)
          Positioned(
            left: YfSpace.s,
            right: YfSpace.s,
            bottom: YfSpace.s,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _turn(context, Ph.caretLeft, 'Page before', _at - 1),
                Flexible(child: YfPill('Page ${_at + 1} of ${_order.length}', onPicture: true)),
                _turn(context, Ph.caretRight, 'Next page', _at + 1),
              ],
            ),
          ),
      ],
      child: KeyedSubtree(key: ValueKey(_page), child: book.view(_page)),
    );
  }

  Widget _turn(BuildContext context, IconData icon, String label, int to) => YfIconButton(
    icon: icon,
    label: label,
    color: context.yf.bg.withValues(alpha: .72),
    onTap: to < 0 || to >= _order.length ? null : () => _go(to),
  );

  Widget _panel(BuildContext context) {
    final book = _book;
    if (book == null) {
      return PanelText(switch (_bad?.code) {
        null => 'Opening it',
        'locked' => 'It has a password, so it can be read but not changed here.',
        _ => _bad!.text,
      });
    }
    return switch (_tool) {
      EditTool.sign => SignPanel(
        placed: _placed,
        onPlaced: (x) => setState(() => _placed = x.inside(_shape)),
      ),
      EditTool.draw => DrawPanel(sheet: _sheet, what: 'the page'),
      EditTool.pages => PagesPanel(
        book: book,
        order: _order,
        at: _at,
        onGo: _go,
        onOrder: _arrange,
      ),
      EditTool.join => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          const PanelText('Another PDF, or pictures as pages. They come after the last page.'),
          for (final f in _more)
            YfRow(
              icon: Ph.filePlus,
              title: f.name ?? (f.path ?? '').split(RegExp(r'[/\\]')).last,
              trailing: YfIconButton(
                icon: Ph.x,
                label: 'Take it out again',
                onTap: () => setState(() => _more.remove(f)),
              ),
            ),
          YfQuietButton(label: 'Choose files', icon: Ph.plus, onTap: () => _add().ignore()),
        ],
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          PanelText(
            _order.length == 1
                ? 'The page becomes a picture in your chat.'
                : '${sayCount(_order.length, 'page')} become pictures, together in your chat.',
          ),
          YfQuietButton(label: 'Make pictures', icon: Ph.images, onTap: () => _pictures().ignore()),
        ],
      ),
    };
  }
}
