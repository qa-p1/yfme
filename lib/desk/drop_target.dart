import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/drag_out.dart';
import '../system/next_drop.dart';
import '../ui/kind.dart';
import '../ui/amounts.dart';

/// What lies in what was let go: its name, and how much it is.
@immutable
class Heap {
  const Heap({required this.name, this.files = 0, this.bytes = 0, this.more = false});

  final String name;
  final int files;
  final int bytes;

  /// There was more than could be counted in the time.
  final bool more;

  /// `Studio project, 1,204 files, 212 GB`
  String text(MaterialLocalizations l) => [
    name,
    if (files > 1) '${more ? 'more than ' : ''}${l.formatDecimal(files)} files',
    if (bytes > 0) sizeText(bytes),
  ].join(', ');

  /// Counts for as long as [patience] lasts. A link in a folder is not followed.
  static Future<Heap> of(
    List<String> paths, {
    Duration patience = const Duration(milliseconds: 900),
  }) async {
    final name = paths.isEmpty
        ? ''
        : paths.length == 1
        ? p.basename(paths.first)
        : '${p.basename(paths.first)} and ${paths.length - 1} more';
    final clock = Stopwatch()..start();
    var (files, bytes) = (0, 0);
    for (final path in paths) {
      if (!FileSystemEntity.isDirectorySync(path)) {
        files++;
        bytes += (await FileStat.stat(path)).size.clamp(0, 1 << 60);
        continue;
      }
      try {
        await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          files++;
          bytes += (await e.stat()).size.clamp(0, 1 << 60);
          if (clock.elapsed > patience) {
            return Heap(name: name, files: files, bytes: bytes, more: true);
          }
        }
      } on FileSystemException {
        // A folder in it that may not be read. The core says so in the chat.
      }
    }
    return Heap(name: name, files: files, bytes: bytes);
  }
}

/// Over all of yfme on a computer: dragging anything over the window shows where it can go, letting go keeps it.
class DropArea extends ConsumerStatefulWidget {
  const DropArea({super.key, required this.child, this.beside});

  final Widget child;

  /// How much of the left side the sidebar has now, which stays in sight.
  final double Function(BuildContext context)? beside;

  @override
  ConsumerState<DropArea> createState() => _DropAreaState();
}

/// What the system says about a drag over a window that `desktop_drop` does not know.
sealed class Dragged {
  const Dragged();
}

class DraggedOver extends Dragged {
  const DraggedOver(this.at);
  final Offset at;
}

class DraggedAway extends Dragged {
  const DraggedAway();
}

/// It was let go. Files by their paths, or an address, or words.
class DraggedIn extends Dragged {
  const DraggedIn(this.what);
  final List<String> what;
}

/// Null where `desktop_drop` tells it, which is in every window but the small ones of Windows.
final draggedProvider = Provider<Stream<Dragged>?>((ref) => null);

enum _Step { none, over, kept }

class _DropAreaState extends ConsumerState<DropArea> {
  final _view = GlobalKey<_DropViewState>();
  _Step _step = _Step.none;

  /// The device under the pointer; null is every device.
  String? _to;
  Heap? _heap;

  /// Esc was pressed, and what is dragged is over the window still.
  bool _left = false;
  Timer? _away;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    _drags = ref
        .read(draggedProvider)
        ?.listen(
          (d) => switch (d) {
            DraggedOver(:final at) => _over(at),
            DraggedAway() => _exited(),
            DraggedIn(:final what) => _done(what).ignore(),
          },
        );
  }

  StreamSubscription<Dragged>? _drags;

  void _exited() {
    _left = false;
    if (_step == _Step.over) _hide();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    _drags?.cancel().ignore();
    _away?.cancel();
    super.dispose();
  }

  bool _key(KeyEvent e) {
    if (_step == _Step.none || e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    _left = _step == _Step.over;
    _hide();
    return true;
  }

  void _hide() {
    _away?.cancel();
    if (mounted) setState(() => _step = _Step.none);
  }

  /// It is yfme's own, on its way out.
  bool get _own => ref.read(dragOutProvider)?.now.value ?? false;

  void _over(Offset at) {
    if (_left || _own) return;
    _away?.cancel();
    final to = _view.currentState?.deviceAt(at);
    if (_step == _Step.over && to == _to) return;
    setState(() {
      _step = _Step.over;
      _to = to;
    });
  }

  Future<void> _done(List<String> what) async {
    if (_own) return;
    if (_left) {
      _left = false;
      return;
    }
    final to = _to;
    final words = [
      for (final f in what)
        if (_address(f) || !p.isAbsolute(f)) f,
    ];
    final paths = [
      for (final f in what)
        if (!_address(f) && p.isAbsolute(f)) f,
    ];
    if (words.isEmpty && paths.isEmpty) {
      showYfToast(context, 'yfme got nothing from that app. Copy it and paste it here.');
      return _hide();
    }
    final folders = paths.where(FileSystemEntity.isDirectorySync).toList();
    final files = [
      for (final f in paths)
        if (!folders.contains(f)) DropFile(path: f),
    ];
    final drops = [
      for (final f in folders) Drop(files: [DropFile(path: f, folder: true)]),
      if (files.isNotEmpty) Drop(files: files),
      for (final w in words) Drop(text: w),
    ];
    setState(() {
      _step = _Step.kept;
      _to = to;
      _heap = Heap(name: words.isNotEmpty && paths.isEmpty ? words.join(', ') : '');
    });
    final counting = paths.isEmpty ? null : Heap.of(paths);
    final next = ref.read(nextDropProvider);
    for (final (i, d) in drops.indexed) {
      final String? id;
      if (to != null) {
        id = await ref.drop(d.copyWith(to: to));
      } else if (i == drops.length - 1 || next.hide && !ref.read(coreProvider).now.lock.open) {
        // This one takes back what was chosen on Drop, or says that it is locked.
        id = await ref.dropNext(d);
      } else {
        id = await ref.drop(next.on(d));
      }
      if (!mounted) return;
      // It said why itself.
      if (id == null) return _hide();
    }
    if (counting != null) {
      final heap = await counting;
      if (!mounted) return;
      setState(() => _heap = heap);
    }
    _away?.cancel();
    _away = Timer(const Duration(milliseconds: 1600), _hide);
  }

  static bool _address(String s) =>
      RegExp(r'^[a-z][a-z0-9+.-]+://', caseSensitive: false).hasMatch(s);

  @override
  Widget build(BuildContext context) {
    final can = ref.now((s) => s.me.computer && s.setUp);
    final own = ref.watch(draggedProvider) != null;
    return DropTarget(
      enable: can && !own,
      onDragEntered: (d) {
        _left = false;
        _over(d.globalPosition);
      },
      onDragUpdated: (d) => _over(d.globalPosition),
      // Letting go says this first, and that it was let go right after.
      onDragExited: (_) {
        if (_step == _Step.over) _hide();
      },
      onDragDone: (d) => _done([
        for (final f in d.files)
          if (f.path.isNotEmpty) f.path,
      ]).ignore(),
      child: Stack(
        children: [
          widget.child,
          if (_step != _Step.none)
            Positioned.fill(
              left: widget.beside?.call(context) ?? 0,
              child: DropView(
                key: _view,
                to: _to,
                kept: _step == _Step.kept,
                heap: _step == _Step.kept ? _heap : null,
                onTap: _step == _Step.kept ? _hide : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// Where what is dragged can go, and after letting go what it was.
class DropView extends ConsumerStatefulWidget {
  const DropView({super.key, this.to, this.heap, this.kept = false, this.onTap});

  final String? to;
  final Heap? heap;
  final bool kept;
  final VoidCallback? onTap;

  @override
  ConsumerState<DropView> createState() => _DropViewState();
}

class _DropViewState extends ConsumerState<DropView> {
  final _keys = <String, GlobalKey>{};

  /// The device whose button is at this place of the window.
  String? deviceAt(Offset at) {
    for (final MapEntry(key: id, value: k) in _keys.entries) {
      final box = k.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.size.contains(box.globalToLocal(at))) return id;
    }
    return null;
  }

  static String _your(String name) => 'your ${name.replaceFirst(RegExp('^(My|This) '), '')}';

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    final devices = ref.now((s) => s.devices);
    // Everything goes to a Home device without a screen anyway, so it is not offered alone.
    final each = devices.where((d) => d.hasScreen).take(4).toList();
    _keys.removeWhere((id, _) => !each.any((d) => d.id == id));
    final to = devices.where((d) => d.id == widget.to).firstOrNull;
    final narrow = MediaQuery.sizeOf(context).width < YfSize.pageMax;
    final big = narrow ? YfType.display : YfType.big;
    final heap = widget.heap?.text(MaterialLocalizations.of(context)) ?? '';
    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        color: c.bg,
        child: InkWell(
          onTap: widget.onTap,
          excludeFromSemantics: true,
          child: Padding(
            padding: narrow
                ? const EdgeInsets.all(YfSpace.m)
                : const EdgeInsets.fromLTRB(24, 24, 26, 24),
            child: CustomPaint(
              foregroundPainter: _Dashes(c.accent),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(_Dashes.radius),
                ),
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(YfSpace.xxl),
                    child: Column(
                      spacing: YfSpace.l + 2,
                      children: [
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(_Dashes.radius),
                          ),
                          child: Icon(
                            widget.kept ? Ph.check : Ph.arrowDown,
                            size: 48,
                            color: c.onAccent,
                          ),
                        ),
                        Text(
                          widget.kept ? 'It is in your chat' : 'Let go to keep it',
                          textAlign: TextAlign.center,
                          style: big.copyWith(color: c.ink),
                        ),
                        Text(
                          widget.kept ? heap : 'Files, pictures or whole folders',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.title.copyWith(color: c.ink),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Text(
                            _where(devices, to),
                            textAlign: TextAlign.center,
                            style: YfType.body.copyWith(color: c.inkSoft),
                          ),
                        ),
                        if (!widget.kept && each.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: YfSpace.blocks),
                            child: Wrap(
                              spacing: YfSpace.m,
                              runSpacing: YfSpace.m,
                              alignment: WrapAlignment.center,
                              children: [
                                _Goal(icon: Ph.devices, text: 'Every device', on: to == null),
                                for (final d in each)
                                  _Goal(
                                    key: _keys[d.id] ??= GlobalKey(),
                                    icon: d.phone
                                        ? Ph.deviceMobile
                                        : d.computer
                                        ? Ph.monitor
                                        : Ph.deviceTablet,
                                    text:
                                        'Only ${d.name.replaceFirst(RegExp('^(My|This) '), 'my ')}',
                                    on: to?.id == d.id,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What happens then, by who is there now.
  static String _where(List<Device> devices, Device? to) {
    if (to != null) {
      return to.connected
          ? 'It goes only to ${_your(to.name)}, right away.'
          : 'It goes only to ${_your(to.name)}, as soon as it is connected.';
    }
    if (devices.isEmpty) return 'It stays on this computer. Add a device to have it there too.';
    final near = devices.where((d) => d.connected && !d.home).toList()
      ..sort((a, b) => (b.phone ? 1 : 0) - (a.phone ? 1 : 0));
    final home = devices.where((d) => d.home).firstOrNull;
    return [
      near.isEmpty
          ? 'It shows on your other devices as soon as they are connected.'
          : 'It starts showing on ${_your(near.first.name)} right away.',
      if (home != null) 'The files go to ${_your(home.name)} in the background.',
    ].join(' ');
  }
}

/// A place to let go. It takes no taps: the pointer holds what is dragged.
class _Goal extends StatelessWidget {
  const _Goal({super.key, required this.icon, required this.text, required this.on});
  final IconData icon;
  final String text;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final fg = on ? p.onAccent : p.ink;
    return Container(
      constraints: const BoxConstraints(minHeight: YfSize.quiet),
      padding: const EdgeInsets.symmetric(horizontal: YfSpace.l, vertical: YfSpace.s),
      decoration: BoxDecoration(
        color: on ? p.accent : p.surface,
        borderRadius: BorderRadius.circular(YfRadii.quiet),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: YfSpace.s,
        children: [
          Icon(icon, size: 18, color: fg),
          Flexible(
            child: Text(text, style: YfType.strong.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);
  final Color color;

  static const radius = 32.0;
  static const _width = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width;
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(_width / 2),
          const Radius.circular(radius - _width / 2),
        ),
      );
    for (final m in edge.computeMetrics()) {
      // Whole dashes only, so that the ends meet.
      final n = max(1, (m.length / 14).round());
      final step = m.length / n;
      for (var i = 0; i < n; i++) {
        canvas.drawPath(m.extractPath(i * step, i * step + step * .58), line);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}
