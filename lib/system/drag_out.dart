import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../core/log.dart';

/// Dragging things out of yfme's window, to the desktop or into another app.
abstract interface class DragsOut {
  /// Whether something from here is being dragged. yfme does not take in what is its own.
  ValueNotifier<bool> get now;

  /// Hands the files, or the text, to the system while the button is still down. From there on the system moves them. False when it
  /// does not take them.
  Future<bool> start(List<String> paths, {String? text});
}

/// Null on phones and tablets, whose systems do not offer it to yfme.
final dragOutProvider = Provider<DragsOut?>(
  (ref) => Platform.isWindows || Platform.isMacOS || Platform.isLinux ? SystemDragsOut() : null,
);

class SystemDragsOut implements DragsOut {
  @override
  final ValueNotifier<bool> now = ValueNotifier(false);

  native.DragSource? _source;
  Timer? _over;

  @override
  Future<bool> start(List<String> paths, {String? text}) async {
    try {
      final window = native.WindowManager.instance.getCurrent();
      final source = _source ??= _made();
      if (window == null || source == null) return false;
      source
        ..filePaths = paths
        ..text = text
        // What is in yfme stays there.
        ..dragOperation = native.DragOperation.copy;
      _over?.cancel();
      now.value = true;
      if (source.startDragging(window)) return true;
    } on Object catch (e) {
      Log.error('drag: the system did not take it', e);
    }
    now.value = false;
    return false;
  }

  native.DragSource? _made() {
    if (!native.DragSource.isSupported()) return null;
    return native.DragSource.create()?..addListener((e) {
      if (e is! native.DragSourceEndedEvent) return;
      // Some systems say that it ended before they say where it was let go.
      _over = Timer(const Duration(milliseconds: 400), () => now.value = false);
    });
  }
}

/// Lets a mouse drag things out of the window. A finger or a pen scrolls, as everywhere.
class DragOut extends ConsumerStatefulWidget {
  const DragOut({super.key, required this.things, required this.child});

  /// Which ones, asked when it begins.
  final List<String> Function() things;
  final Widget child;

  @override
  ConsumerState<DragOut> createState() => _DragOutState();
}

class _DragOutState extends ConsumerState<DragOut> {
  /// How long something may take to come here while the button is held.
  static const _patience = Duration(seconds: 20);
  static const _step = Duration(milliseconds: 250);

  /// Counts the drags, so that one that was let go does not go on.
  int _drag = 0;

  bool _held(int drag) => mounted && _drag == drag;

  void _let() => _drag++;

  Future<void> _begin(int pointer) async {
    final out = ref.read(dragOutProvider);
    if (out == null) return;
    final drag = ++_drag;
    final core = ref.read(coreProvider);
    try {
      final all = [for (final id in widget.things()) ?await core.thing(id)];
      if (!await _here(core, all, drag)) return;
      final paths = <String>[];
      String? text;
      for (final t in all) {
        final copy = await core.ask(Ask('copy', {'thing': t.id}));
        final files = listOf(copy['files'], str);
        final picture = str(copy['picture']);
        paths.addAll(files.isEmpty && picture.isNotEmpty ? [picture] : files);
        final words = str(copy['text']);
        if (words.isNotEmpty) text = text == null ? words : '$text\n$words';
      }
      if (paths.isEmpty && text == null || !_held(drag)) return;
      // An app that takes both would get everything twice.
      if (await out.start(paths, text: paths.isEmpty ? text : null)) {
        // The system has the mouse now, and yfme may never hear that the button was let go.
        GestureBinding.instance.cancelPointer(pointer);
      }
    } on Object catch (e) {
      if (mounted) showYfToast(context, failureOf(e).text);
    }
  }

  /// True as soon as all of them are here. What is not is fetched, also when it is let go meanwhile.
  Future<bool> _here(CoreApi core, List<Thing> all, int drag) async {
    final away = {
      for (final t in all)
        if (t.mains.isNotEmpty && !t.isHere) t.id,
    };
    if (away.isEmpty) return _held(drag);
    for (final id in away) {
      // It said why itself.
      if (await ref.run(Get(id)) == null) return false;
    }
    if (!mounted) return false;
    showYfToast(
      context,
      away.length == 1
          ? 'It comes here first. Hold it, or drag it again in a moment.'
          : 'They come here first. Hold them, or drag them again in a moment.',
    );
    for (var waited = Duration.zero; waited < _patience; waited += _step) {
      await Future<void>.delayed(_step);
      if (!_held(drag)) return false;
      for (final id in [...away]) {
        if ((await core.thing(id))?.isHere ?? false) away.remove(id);
      }
      if (away.isEmpty) return _held(drag);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ref.watch(dragOutProvider) == null
      ? widget.child
      : RawGestureDetector(
          excludeFromSemantics: true,
          gestures: {
            _MousePull: GestureRecognizerFactoryWithHandlers<_MousePull>(_MousePull.new, (g) {
              g
                ..onStart = ((_) => _begin(g.pointer).ignore())
                ..onEnd = ((_) => _let())
                ..onCancel = _let;
            }),
          },
          child: widget.child,
        );
}

/// A pull with the first button of a mouse. It has to go further than a hand shakes when it clicks.
class _MousePull extends PanGestureRecognizer {
  _MousePull()
    : super(
        supportedDevices: const {PointerDeviceKind.mouse},
        allowedButtonsFilter: (b) => b == kPrimaryMouseButton,
      );

  static const _far = 8.0;
  int pointer = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    pointer = event.pointer;
    super.addAllowedPointer(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > _far;
}
