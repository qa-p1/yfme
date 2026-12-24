part of '../note.dart';

/// What the page of a note knows, and what its buttons do. How it looks is in `note.dart`.
abstract class _NoteActions extends ConsumerState<NoteEditor> {
  late final NoteDoc _doc = widget.thing != null
      ? NoteDoc.of(widget.thing!)
      : widget.list
      ? NoteDoc.list()
      : NoteDoc();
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

  /// The keys are at the buttons below. What belongs to the line stays there until they go on.
  bool _tools = false;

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
}
