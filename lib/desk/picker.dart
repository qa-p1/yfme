import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/paste.dart';
import '../system/windows.dart';
import '../ui/amounts.dart';
import '../ui/copy_name.dart';
import '../ui/pictures.dart';

const _clips = Query(kinds: {'clip'}, clips: true);

/// How the keys that paste are called here.
String get pasteKeys => defaultTargetPlatform == TargetPlatform.macOS ? 'Command V' : 'Ctrl V';

/// Everything copied, over any app: write to narrow it down, a number or Enter pastes into the app below.
class PickerPage extends ConsumerStatefulWidget {
  const PickerPage({super.key});

  static const width = 560.0;

  @override
  ConsumerState<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends ConsumerState<PickerPage> {
  final _words = TextEditingController();
  final _list = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _key);
  late final SmallWindow? _window = ref.read(smallWindowProvider);
  StreamSubscription<void>? _shown;

  /// The rows as they stand now, for the keys.
  List<Thing> _rows = const [];
  int _at = 0;
  List<String> _picked = const [];
  bool _plain = false;

  /// The arrows were used last, so Space and the numbers mean rows, not letters.
  bool _choosing = false;

  /// Said in place of the list, after the window is gone already.
  String? _said;

  @override
  void initState() {
    super.initState();
    _shown = _window?.shown.listen((_) => _anew());
  }

  @override
  void dispose() {
    _shown?.cancel().ignore();
    _words.dispose();
    _list.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _anew() {
    _words.clear();
    setState(() {
      _at = 0;
      _picked = const [];
      _plain = _choosing = false;
      _said = null;
    });
    if (_list.hasClients) _list.jumpTo(0);
    _focus.requestFocus();
  }

  Future<void> _close() async {
    final w = _window;
    if (w != null) return w.hide();
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go('/chat');
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final free = _words.text.isEmpty || _choosing || _picked.isNotEmpty;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        _close().ignore();
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.pageDown:
        _move(5);
      case LogicalKeyboardKey.pageUp:
        _move(-5);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (e is KeyRepeatEvent) break;
        _picked.isNotEmpty ? _pasteAll() : _paste(_at, plain: keys.isShiftPressed);
      case LogicalKeyboardKey.space when free:
        _pick(_at);
      default:
        final n = _number(e.logicalKey);
        final held = keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed;
        if (n == null || !(free || held)) return KeyEventResult.ignored;
        if (n >= _rows.length) return KeyEventResult.handled;
        _picked.isNotEmpty ? _pick(n) : _paste(n, plain: keys.isShiftPressed);
    }
    return KeyEventResult.handled;
  }

  /// 1 to 9 as a place in the list.
  static int? _number(LogicalKeyboardKey k) {
    for (final first in [LogicalKeyboardKey.digit1, LogicalKeyboardKey.numpad1]) {
      final n = k.keyId - first.keyId;
      if (n >= 0 && n < 9) return n;
    }
    return null;
  }

  void _move(int by) {
    if (_rows.isEmpty) return;
    setState(() {
      _choosing = true;
      _at = (_at + by).clamp(0, _rows.length - 1);
    });
  }

  void _pick(int i) {
    if (i >= _rows.length) return;
    final id = _rows[i].id;
    setState(() {
      _at = i;
      _picked = _picked.contains(id)
          ? [
              for (final p in _picked)
                if (p != id) p,
            ]
          : [..._picked, id];
    });
  }

  Future<void> _paste(int i, {bool plain = false}) async {
    if (i >= _rows.length) return;
    final id = _rows[i].id;
    plain = plain || _plain;
    final w = _window;
    if (w == null) return _copy(id, plain);
    // The app below needs its focus back before the keys come.
    await w.hide();
    if (!mounted) return;
    final Map<String, Object?> got;
    try {
      got = await ref.read(coreProvider).run(PasteThing(id, plain: plain));
    } on Object catch (e) {
      return _say(failureOf(e).text);
    }
    if (got['pasted'] == false) await _say('It is copied. Press $pasteKeys to paste it.');
  }

  /// In yfme's own window there is no app below, so the copy only waits for the next paste.
  Future<void> _copy(String id, bool plain) async {
    final got = await ref.run(CopyThing(id, plain: plain));
    if (got == null || !mounted) return;
    final ok = got['put'] == true || await ref.read(pasteProvider).put(object(got['copy']));
    if (!mounted) return;
    showYfToast(
      context,
      ok ? 'Copied. Press $pasteKeys where you want it.' : 'This device did not take it',
    );
    await _close();
  }

  Future<void> _pasteAll() async {
    final ids = _picked;
    if (ids.length == 1) return _paste(_rows.indexWhere((t) => t.id == ids.first));
    final w = _window;
    if (w == null) {
      if (await ref.run(PasteInOrder(ids)) == null || !mounted) return;
      showYfToast(context, 'The first is ready. Each paste gives the next one.');
      return _close();
    }
    try {
      await ref.read(coreProvider).run(PasteInOrder(ids));
    } on Object catch (e) {
      return _say(failureOf(e).text);
    }
    await _say('The first is ready. Each paste gives the next one.');
  }

  /// Shows one sentence for a moment, over the app that has the focus again.
  Future<void> _say(String text) async {
    final w = _window;
    if (!mounted || w == null) return;
    setState(() => _said = text);
    await w.hide();
    await w.peek();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    // It may have been opened again meanwhile.
    if (mounted && _said == text) await w.hide();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    // A click on a row or a pill leaves the cursor where it is, for the keys go to where one writes.
    final card = TextFieldTapRegion(
      child: Container(
        padding: const EdgeInsets.all(YfSpace.m),
        decoration: _window != null
            ? null
            : BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(YfRadii.sheet)),
        child: _said == null ? _body(context) : _Said(_said!),
      ),
    );
    if (_window != null) return Scaffold(backgroundColor: p.surface, body: card);
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _close,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  YfSpace.l,
                  min(150, max(YfSpace.l, (box.maxHeight - 414) / 2)),
                  YfSpace.l,
                  YfSpace.l,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: PickerPage.width, maxHeight: 414),
                  child: GestureDetector(excludeFromSemantics: true, onTap: () {}, child: card),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final p = context.yf;
    final words = _words.text.trim();
    final AppFailure? problem;
    final bool ready;
    if (words.isEmpty) {
      final page = ref.watch(pageProvider(_clips));
      _rows = page.things;
      ready = page.ready;
      problem = page.problem;
    } else {
      final found = ref.watch(findProvider((text: words, q: _clips)));
      _rows = [for (final h in found.value?.words ?? const <Hit>[]) h.thing];
      ready = found.hasValue || found.hasError;
      problem = found.hasError ? failureOf(found.error!) : null;
    }
    _at = _rows.isEmpty ? 0 : min(_at, _rows.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _words,
                focusNode: _focus,
                autofocus: true,
                style: YfType.body.copyWith(color: p.ink),
                decoration: InputDecoration(
                  hintText: 'Find something you copied',
                  hintStyle: YfType.body.copyWith(color: p.inkSoft),
                  prefixIcon: Icon(Ph.magnifyingGlass, size: 20, color: p.inkSoft),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (_) => setState(() {
                  _at = 0;
                  _choosing = false;
                }),
              ),
            ),
            _PlainPill(on: _plain, onTap: () => setState(() => _plain = !_plain)),
            const SizedBox(width: YfSpace.m),
          ],
        ),
        Expanded(
          child: problem != null && _rows.isEmpty
              ? _Nothing(
                  title: 'The copies could not be read',
                  detail: problem.text,
                  action: 'Try again',
                  onTap: () => words.isEmpty
                      ? ref.read(pageProvider(_clips).notifier).again()
                      : ref.invalidate(findProvider((text: words, q: _clips))),
                )
              : ready && _rows.isEmpty
              ? _empty(words)
              : ListView.builder(
                  controller: _list,
                  itemCount: _rows.length,
                  itemBuilder: (context, i) => _Row(
                    key: ValueKey(_rows[i].id),
                    copy: _rows[i],
                    number: i < 9 ? i + 1 : null,
                    selected: i == _at,
                    place: _picked.indexOf(_rows[i].id),
                    onTap: () => _picked.isNotEmpty
                        ? _pick(i)
                        : _paste(i, plain: HardwareKeyboard.instance.isShiftPressed),
                    onPick: () => _pick(i),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(YfSpace.m, YfSpace.cards, YfSpace.m, 6),
          child: _picked.length > 1
              ? Row(
                  spacing: YfSpace.s,
                  children: [
                    Expanded(child: _foot(context, 'Each paste gives the next one')),
                    YfQuietButton(
                      label: 'Paste ${_picked.length} in order',
                      expand: false,
                      onTap: _pasteAll,
                    ),
                  ],
                )
              : _foot(
                  context,
                  _picked.isEmpty
                      ? 'Enter to paste, Shift Enter without styling, Space to pick several'
                      : 'Space picks the next one, Enter pastes',
                ),
        ),
      ],
    );
  }

  Widget _foot(BuildContext context, String text) =>
      Text(text, style: YfType.caption.copyWith(color: context.yf.inkSoft));

  Widget _empty(String words) {
    if (words.isNotEmpty) {
      return const _Nothing(
        title: 'Nothing like that',
        detail: 'Copies go after some time. What you pin stays.',
      );
    }
    if (ref.now((s) => s.settings['clip_watch'] == false)) {
      return _Nothing(
        title: 'Copies made here are not kept',
        detail: 'Keep them, and find them here and on your other devices.',
        action: 'Keep what I copy',
        onTap: () => ref.run(const Setting('clip_watch', true)),
      );
    }
    return const _Nothing(
      title: 'Nothing copied yet',
      detail: 'Copy something on any of your devices. It waits here.',
    );
  }
}

class _PlainPill extends StatelessWidget {
  const _PlainPill({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = on ? p.onAccent : p.ink;
    return Tooltip(
      message: 'Paste without styling',
      excludeFromSemantics: true,
      child: YfPress(
        onTap: onTap,
        radius: YfRadii.pill,
        selected: on,
        child: SizedBox(
          height: YfSize.minTap,
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: YfSpace.xs),
              decoration: BoxDecoration(
                color: on ? p.accent : p.raised,
                borderRadius: BorderRadius.circular(YfRadii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: YfSpace.xs,
                children: [
                  Icon(Ph.textT, size: 14, color: fg),
                  Text('Plain text', style: YfType.small.copyWith(color: fg)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends ConsumerStatefulWidget {
  const _Row({
    super.key,
    required this.copy,
    required this.number,
    required this.selected,
    required this.place,
    required this.onTap,
    required this.onPick,
  });

  final Thing copy;
  final int? number;
  final bool selected;

  /// Which one it is among those picked, or -1.
  final int place;
  final VoidCallback onTap;
  final VoidCallback onPick;

  @override
  ConsumerState<_Row> createState() => _RowState();
}

class _RowState extends ConsumerState<_Row> {
  static String _from(CoreState s, Thing t) {
    if (t.pinned) return t.note.isEmpty ? 'Pinned' : 'Pinned, ${t.note}';
    final ago = agoText(t.at);
    final name = s.nameOf(t.by).replaceFirst(RegExp('^(My|This) '), 'my ');
    final where = t.by == s.me.id || name.isEmpty ? 'Here' : 'From $name';
    return '$where, ${ago == 'now' ? 'just now' : ago}';
  }

  @override
  void didUpdateWidget(_Row old) {
    super.didUpdateWidget(old);
    if (!widget.selected || old.selected) return;
    // The keys walk through the list, so the list follows them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final a in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: a).ignore();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final t = widget.copy;
    final fg = widget.selected ? p.onAccent : p.ink;
    final soft = fg.withValues(alpha: .85);
    final file = t.thumb() ?? t.main;
    final image = t.text('clip') != 'picture' || file == null ? null : Pictures.of(context)(file);
    final icon = Icon(
      t.pinned
          ? Ph.pushPin
          : switch (t.text('clip')) {
              'picture' => Ph.image,
              'files' => t.mains.any((f) => f.tree) ? Ph.folder : Ph.file,
              'link' => Ph.link,
              'code' => Ph.code,
              _ => Ph.textAa,
            },
      size: 24,
      color: fg,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: YfSpace.xs),
      child: YfPress(
        onTap: widget.onTap,
        onLongPress: widget.onPick,
        radius: YfRadii.quiet,
        selected: widget.selected || widget.place >= 0,
        color: widget.selected ? p.accent : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.m, vertical: YfSpace.s),
            child: Row(
              spacing: YfSpace.m,
              children: [
                if (image == null)
                  icon
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(YfRadii.pill),
                    child: Image(
                      image: image,
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => icon,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        copyName(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: fg),
                      ),
                      Text(
                        ref.now((s) => _from(s, t)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.caption.copyWith(color: soft),
                      ),
                    ],
                  ),
                ),
                if (widget.place >= 0)
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: widget.selected ? p.onAccent : p.accent,
                    child: Text(
                      '${widget.place + 1}',
                      textScaler: TextScaler.noScaling,
                      style: YfType.numberSmall.copyWith(
                        color: widget.selected ? p.accent : p.onAccent,
                      ),
                    ),
                  )
                else if (widget.number case final n?)
                  Text('$n', style: YfType.caption.copyWith(color: soft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({required this.title, required this.detail, this.action, this.onTap});
  final String title;
  final String detail;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(vertical: YfSpace.xl),
    child: YfEmpty(
      icon: Ph.clipboardText,
      title: title,
      detail: detail,
      action: action == null
          ? null
          : YfQuietButton(label: action!, expand: false, onPage: true, onTap: onTap),
    ),
  );
}

class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: YfSpace.m,
        children: [
          Icon(Ph.clipboardText, size: 40, color: context.yf.accent),
          Text(
            text,
            textAlign: TextAlign.center,
            style: YfType.title.copyWith(color: context.yf.ink),
          ),
        ],
      ),
    ),
  );
}
