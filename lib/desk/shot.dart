import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/screenshot.dart';
import '../system/windows.dart';

/// The picture of the screen over the screen itself: dragging over it keeps that part. Enter keeps all of it, Esc nothing.
class ShotPage extends ConsumerStatefulWidget {
  const ShotPage({super.key, this.picture});

  /// The file. A window that waits for the next one gets it when it is shown.
  final String? picture;

  @override
  ConsumerState<ShotPage> createState() => _ShotPageState();
}

class _ShotPageState extends ConsumerState<ShotPage> {
  late final SmallWindow? _window = ref.read(smallWindowProvider);
  late String? _picture = widget.picture;
  StreamSubscription<String>? _shown;
  Offset? _from;
  Offset? _to;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _shown = _window?.shown.listen((picture) {
      setState(() {
        _picture = picture;
        _from = _to = null;
        _busy = false;
      });
    });
  }

  @override
  void dispose() {
    _shown?.cancel().ignore();
    super.dispose();
  }

  Future<void> _close({bool keep = false}) async {
    final old = _picture;
    if (!keep && old != null) File(old).delete().ignore();
    final w = _window;
    if (w != null) {
      await w.hide();
      if (mounted) setState(() => _picture = null);
      return;
    }
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go('/chat');
  }

  Future<void> _keep(Size seen, {bool all = false}) async {
    final picture = _picture;
    if (picture == null || _busy) return;
    final rect = _from == null || _to == null ? null : Rect.fromPoints(_from!, _to!);
    // A click, or a hand that shook, is no area.
    if (!all && (rect == null || rect.width < 6 || rect.height < 6)) {
      return setState(() => _from = _to = null);
    }
    setState(() => _busy = true);
    try {
      var file = picture;
      if (!all) {
        final buffer = await ui.ImmutableBuffer.fromUint8List(await File(picture).readAsBytes());
        final about = await ui.ImageDescriptor.encoded(buffer);
        final (sx, sy) = (about.width / seen.width, about.height / seen.height);
        about.dispose();
        buffer.dispose();
        file = await ref
            .read(screenshotsProvider)
            .cut(
              picture,
              Rect.fromLTRB(rect!.left * sx, rect.top * sy, rect.right * sx, rect.bottom * sy),
            );
      }
      await ref.read(coreProvider).drop(shotDrop(file));
      await _close(keep: all);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final picture = _picture;
    return Scaffold(
      backgroundColor: p.bg,
      body: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          final rect = _from == null || _to == null ? null : Rect.fromPoints(_from!, _to!);
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _close,
              const SingleActivator(LogicalKeyboardKey.enter): () => _keep(size, all: true),
            },
            child: Focus(
              autofocus: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanDown: (d) => setState(() => _from = _to = d.localPosition),
                  onPanUpdate: (d) => setState(() => _to = d.localPosition),
                  onPanEnd: (_) => _keep(size),
                  onPanCancel: () => setState(() => _from = _to = null),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (picture != null)
                        Image.file(
                          File(picture),
                          fit: BoxFit.fill,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      CustomPaint(painter: _Dark(rect, p.bg.withValues(alpha: .5), p.accent)),
                      if (rect == null)
                        Align(
                          alignment: const Alignment(0, .8),
                          child: Container(
                            margin: const EdgeInsets.all(YfSpace.l),
                            padding: const EdgeInsets.fromLTRB(
                              YfSpace.xl,
                              YfSpace.s,
                              YfSpace.s,
                              YfSpace.s,
                            ),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(YfRadii.card),
                            ),
                            child: Wrap(
                              spacing: YfSpace.m,
                              runSpacing: YfSpace.s,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Drag over what you want to keep',
                                  style: YfType.strong.copyWith(color: p.ink),
                                ),
                                YfQuietButton(
                                  label: 'Everything',
                                  icon: Ph.monitor,
                                  expand: false,
                                  onPage: true,
                                  onTap: _busy ? null : () => _keep(size, all: true),
                                ),
                                YfIconButton(icon: Ph.x, label: 'Leave it', onTap: _close),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A screenshot on its way into the chat. The core takes the file over.
Drop shotDrop(String file) => Drop(
  title: 'Screenshot',
  files: [DropFile(path: file, take: true)],
);

/// Darkens all but the chosen part.
class _Dark extends CustomPainter {
  const _Dark(this.light, this.dark, this.edge);
  final Rect? light;
  final Color dark;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final r = light;
    canvas.drawPath(
      r == null ? all : Path.combine(PathOperation.difference, all, Path()..addRect(r)),
      Paint()..color = dark,
    );
    if (r == null) return;
    canvas.drawRect(
      r,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Dark old) => old.light != light || old.dark != dark;
}
