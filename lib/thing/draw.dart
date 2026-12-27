import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/passing.dart';
import '../system/plain_picture.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import 'draw/board.dart';
import 'draw/to_text.dart';
import 'photo_view.dart' show Mark;

/// A drawing: a new one, or one that is changed. Its lines lie in a file beside its picture.
class DrawPage extends ConsumerStatefulWidget {
  const DrawPage({super.key, this.thing});

  /// Without a thing it is a new one.
  final String? thing;

  @override
  ConsumerState<DrawPage> createState() => _DrawPageState();
}

class _DrawPageState extends ConsumerState<DrawPage> {
  late String? _id = widget.thing;
  final _title = TextEditingController();
  final _name = FocusNode();
  String _named = '';

  /// Null while it is read.
  PenSheet? _sheet;

  /// The picture below, when there are no lines that made it.
  FileRef? _under;

  /// The files that are on the page now.
  String _root = '';
  AppFailure? _problem;

  /// What is on the sheet was kept already.
  List<PenItem>? _kept;
  bool _busy = false;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => _name.hasFocus ? null : _rename().ignore());
    if (_id == null) _begin(PenSheet());
  }

  @override
  void didUpdateWidget(DrawPage old) {
    super.didUpdateWidget(old);
    if (old.thing == widget.thing) return;
    _id = widget.thing;
    _root = '';
    _title.clear();
    _named = '';
    _under = null;
    _begin(_id == null ? PenSheet() : null);
  }

  @override
  void dispose() {
    _title.dispose();
    _name.dispose();
    _sheet?.dispose();
    super.dispose();
  }

  void _begin(PenSheet? sheet) {
    _sheet?.dispose();
    _sheet = sheet?..addListener(_drawn);
    _kept = sheet?.items;
  }

  void _drawn() => setState(() {});

  bool get _changed => _sheet != null && !identical(_sheet!.items, _kept);

  /// What another device changed comes in, unless something was drawn here since.
  void _read(Thing t) {
    if (!_name.hasFocus && t.title != _named) _title.text = _named = t.title;
    final picture = t.mains.where((f) => f.mime.startsWith('image/')).firstOrNull;
    final root = _rootOf(t);
    if (root == _root || _busy || _changed) return;
    _root = root;
    _load(t, picture, root).ignore();
  }

  static String _rootOf(Thing t) =>
      '${t.mains.where((f) => f.mime.startsWith('image/')).firstOrNull?.root} ${_linesOf(t)?.root}';

  static FileRef? _linesOf(Thing t) =>
      t.files.where((f) => f.role != 'main' && f.name.endsWith('.json')).firstOrNull;

  Future<void> _load(Thing t, FileRef? picture, String root) async {
    final lines = _linesOf(t);
    PenSheet? sheet;
    AppFailure? problem;
    if (lines != null) {
      try {
        sheet = await readSheet(ref.read(coreProvider), ref.read(passingProvider), lines.toJson());
      } on Object catch (e) {
        problem = failureOf(e);
      }
    }
    // Whoever drew on in the meantime keeps that.
    if (!mounted || root != _root || _changed) return;
    final (w, h) = (picture?.w ?? 0, picture?.h ?? 0);
    setState(() {
      _problem = problem;
      _under = lines == null ? picture : null;
      _begin(problem != null ? null : sheet ?? PenSheet(shape: w > 0 && h > 0 ? w / h : null));
    });
  }

  Future<void> _rename() async {
    final (id, name) = (_id, _title.text.trim());
    if (id == null || name == _named) return;
    _named = name;
    await ref.run(SetField(id, 'title', name.isEmpty ? null : name));
  }

  // ---- keeping ----

  String get _fileName {
    final t = _title.text.trim().replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), ' ');
    return '${t.isEmpty ? 'Drawing ${sayDate(Clock.now())}' : t}.png';
  }

  /// Keeps it. True when it is safe in the chat.
  Future<bool> _save() async {
    final sheet = _sheet!;
    final core = ref.read(coreProvider);
    final passing = ref.read(passingProvider);
    setState(() => _busy = true);
    try {
      final items = sheet.items;
      final id = _id;
      final under = _under;
      if (id != null && under != null) {
        // The new lines become a part of the picture, which is a new version of it.
        final over = await passing.write(await ref.read(overPictureProvider)(sheet), 'over.png');
        final plain = await ref.read(plainPictureProvider)(
          core.file(under.root, under.name),
          under,
        );
        final made = await core.ask(
          Ask('edit_picture', {
            'thing': id,
            'path': ?plain,
            'steps': [
              {'do': 'stamp', 'path': over, 'x': 0, 'y': 0, 'w': 1},
            ],
            'type': 'png',
          }),
        );
        await core.run(KeepEdit(id, str(made['path']), _fileName, version: true));
        // It is read again from the new picture.
        if (mounted) _kept = items;
        return true;
      }
      final png = await passing.write(await ref.read(sheetPictureProvider)(sheet), 'Drawing.png');
      final lines = DropFile(
        path: await passing.write(sheetBytes(sheet), 'lines.json'),
        name: 'lines.json',
        role: 'part',
        take: true,
      );
      if (!mounted) return false;
      if (id == null) {
        final name = _title.text.trim();
        final made = await ref.dropNext(
          Drop(
            kind: 'drawing',
            title: name.isEmpty ? null : name,
            files: [
              DropFile(path: png, name: _fileName, role: 'main', take: true),
              lines,
            ],
          ),
        );
        if (made == null || !mounted) return false;
        _id = made;
        _named = name;
      } else {
        await _rename();
        await core.run(KeepEdit(id, png, _fileName, version: true));
        await core.run(Attach(id, [lines]));
      }
      // What was just written does not have to be read again.
      final now = await core.thing(_id!);
      if (now != null) _root = _rootOf(now);
      if (mounted) _kept = items;
      return true;
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep() async {
    if (_changed && !await _save() || !mounted) return;
    await _rename();
    if (!mounted) return;
    final id = _id;
    final router = GoRouter.of(context);
    final goes = Navigator.of(context).canPop();
    showYfToast(
      context,
      'The drawing is in your chat',
      action: goes && widget.thing == null ? 'Open' : null,
      onAction: goes && widget.thing == null ? () => router.push('/thing/$id').ignore() : null,
    );
    if (goes) _go();
  }

  void _go() {
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop().ignore();
    });
  }

  /// The core reads pictures of the chat, so the drawing is kept first.
  Future<void> _words() async {
    if ((_changed || _id == null) && !await _save() || !mounted) return;
    final got = await showYfSheet<(List<Mark>, String)>(
      context,
      builder: (_) => WordsSheet(thing: _id!, canPut: _under == null),
    );
    final sheet = _sheet;
    if (got != null && mounted && sheet != null) textInPlace(sheet, got.$1, got.$2);
  }

  // ---- the page ----

  @override
  Widget build(BuildContext context) {
    final id = _id;
    if (id != null) {
      final t = ref.watch(thingProvider(id));
      if (t.value case final t?) {
        _read(t);
      } else if (t.hasValue) {
        return const YfPage(
          title: '',
          children: [
            YfEmpty(
              icon: Ph.trash,
              title: 'It is not there any more',
              detail: 'It may lie in the Recycle bin, where things stay for 30 days.',
            ),
          ],
        );
      }
    }
    final sheet = _sheet;
    if (sheet == null) {
      final problem = _problem;
      return YfPage(
        title: _title.text.isEmpty ? 'Drawing' : _title.text,
        children: [
          if (problem != null)
            YfEmpty(
              icon: Ph.scribbleLoop,
              title: 'The drawing is not here yet',
              detail: problem.text,
              action: YfQuietButton(
                label: 'Try again',
                expand: false,
                onPage: true,
                onTap: () => setState(() {
                  _problem = null;
                  _root = '';
                }),
              ),
            ),
        ],
      );
    }
    final under = _under;
    return PopScope(
      canPop: _left || !_changed && !_busy,
      onPopInvokedWithResult: (gone, _) async {
        if (gone) return _rename();
        if (_busy) return;
        if (await askLeave(context) && mounted) _go();
      },
      child: PenBoard(
        sheet: sheet,
        under: under == null
            ? null
            : ThingPicture(under, kind: 'drawing', radius: 0, fit: BoxFit.fill, width: 1600),
        title: _titleField(context),
        busy: _busy,
        onKeep: sheet.isEmpty && !_changed && under == null ? null : () => _keep().ignore(),
        onWords: _busy || sheet.isEmpty && under == null ? null : () => _words().ignore(),
        words: true,
        onMore: id == null ? null : () => context.push('/hold/$id').ignore(),
      ),
    );
  }

  Widget _titleField(BuildContext context) => TextField(
    controller: _title,
    focusNode: _name,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: TextInputAction.done,
    style: YfType.title.copyWith(color: context.yf.ink),
    decoration: InputDecoration(
      hintText: 'Drawing',
      hintStyle: YfType.title.copyWith(color: context.yf.inkSoft),
      semanticCounterText: '',
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: YfSpace.m),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
    ),
  );
}
