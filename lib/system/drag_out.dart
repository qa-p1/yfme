import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:path/path.dart' as path;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../core/log.dart';

/// Dragging things out of yfme's window, to the desktop or into another app.
abstract interface class DragsOut {
  /// Whether something from here is being dragged. yfme does not take in what is its own.
  ValueNotifier<bool> get now;

  /// Whether a finger drags too. On computers with a touch screen it scrolls.
  bool get finger;

  /// Hands the files, or the text, to the system while the button is still down. From there on the system moves them. False when it
  /// does not take them.
  Future<bool> start(List<String> paths, {String? text});
}

/// Null on phones, whose screens have no room for two apps, and on iPads, which lift things by themselves: see [liftProvider].
final dragOutProvider = Provider<DragsOut?>(
  (ref) => Platform.isWindows || Platform.isMacOS || Platform.isLinux
      ? SystemDragsOut()
      : Platform.isAndroid && _tablet
      ? TabletDragsOut()
      : null,
);

/// Android calls a screen of this width a tablet, and so does yfme.
bool get _tablet {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  return view != null && view.display.size.shortestSide / view.display.devicePixelRatio >= 600;
}

final liftProvider = Provider<Lift?>((ref) => Platform.isIOS ? Lift() : null);

/// Dragging on tablets, `Drags.kt` and `Drags.swift`.
///
/// **The channel `io.github.qap1.yfme/drag`.** From Dart to the system:
/// - `start {files, text?, title}` → bool, Android: the finger is still down and drags this from now on.
/// - `ready {files, text?, title, x, y, w, h}`, iPad: this lies under the finger, there on the screen. When it is held, iPadOS lifts it.
/// - `none`, iPad: nothing does any more.
///
/// From the system to Dart:
/// - `begun`, iPad: it is being dragged.
/// - `let`, iPad: it was lifted and let go where it was.
/// - `over`: the drag has ended, wherever that was.
///
/// What is dropped into yfme goes the way of everything other apps share, `ShareIn`.
const dragChannel = MethodChannel('io.github.qap1.yfme/drag');

class TabletDragsOut implements DragsOut {
  TabletDragsOut() {
    dragChannel.setMethodCallHandler((c) async {
      if (c.method == 'over') now.value = false;
    });
  }

  @override
  final ValueNotifier<bool> now = ValueNotifier(false);

  @override
  bool get finger => true;

  @override
  Future<bool> start(List<String> paths, {String? text}) async {
    try {
      return now.value =
          await dragChannel.invokeMethod<bool>('start', {
            'files': paths,
            'text': ?text,
            'title': _title(paths, text),
          }) ??
          false;
    } on Object catch (e) {
      Log.error('drag: Android did not take it', e);
      return false;
    }
  }
}

/// What is written on it while it is dragged.
String _title(List<String> paths, String? text) => paths.length > 1
    ? '${paths.length} files'
    : paths.isNotEmpty
    ? path.basename(paths.single)
    : (text ?? '').trim().split('\n').first;

/// iPadOS lifts what is held by itself and asks at once what it is, so yfme says it as soon as a finger comes down.
class Lift {
  Lift() {
    dragChannel.setMethodCallHandler((c) async {
      switch (c.method) {
        case 'begun':
          _begun?.call();
        case 'let':
          _let?.call();
        case 'over':
          _begun = _let = null;
      }
    });
  }

  VoidCallback? _begun;
  VoidCallback? _let;

  Future<void> ready(
    List<String> paths, {
    String? text,
    required Rect at,
    required VoidCallback begun,
    required VoidCallback let,
  }) async {
    _begun = begun;
    _let = let;
    await _tell('ready', {
      'files': paths,
      'text': ?text,
      'title': _title(paths, text),
      'x': at.left,
      'y': at.top,
      'w': at.width,
      'h': at.height,
    });
  }

  Future<void> none() => _tell('none');

  Future<void> _tell(String what, [Map<String, Object?>? about]) async {
    try {
      await dragChannel.invokeMethod<void>(what, about);
    } on Object catch (e) {
      Log.warn('drag: ${e.runtimeType}');
    }
  }
}

class SystemDragsOut implements DragsOut {
  @override
  final ValueNotifier<bool> now = ValueNotifier(false);

  @override
  bool get finger => false;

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

/// Lets a mouse drag things out of the window. On a tablet a finger does it too: it holds the thing, and then moves.
class DragOut extends ConsumerStatefulWidget {
  const DragOut({super.key, required this.things, required this.child, this.onHold});

  /// Which ones, asked when it begins.
  final List<String> Function() things;

  /// What holding it does. An iPad that lifts it takes the finger away from yfme, and this is done when it was only held.
  final VoidCallback? onHold;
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

  /// The files of [all], or their words. An app that takes both would get everything twice.
  Future<(List<String>, String?)?> _of(CoreApi core, List<Thing> all) async {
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
    if (paths.isEmpty && text == null) return null;
    return (paths, paths.isEmpty ? text : null);
  }

  Future<List<Thing>> _things(CoreApi core) async => [
    for (final id in widget.things()) ?await core.thing(id),
  ];

  Future<void> _begin(int pointer) async {
    final out = ref.read(dragOutProvider);
    if (out == null) return;
    final drag = ++_drag;
    final core = ref.read(coreProvider);
    try {
      final all = await _things(core);
      if (!await _here(core, all, drag)) return;
      final what = await _of(core, all);
      if (what == null || !_held(drag)) return;
      if (await out.start(what.$1, text: what.$2)) {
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

  /// Where the finger was when it had held the thing long enough.
  Offset? _from;
  Timer? _still;

  void _taken(LongPressStartDetails d) {
    Feedback.forLongPress(context).ignore();
    _from = d.globalPosition;
    // Opening a page takes the finger away from this one, so there is a moment to move on before that.
    _still = Timer(const Duration(milliseconds: 600), _hold);
  }

  void _moved(LongPressMoveUpdateDetails d, int pointer) {
    final from = _from;
    if (from == null || (d.globalPosition - from).distance <= kTouchSlop) return;
    _still?.cancel();
    _from = null;
    _begin(pointer).ignore();
  }

  /// It was held and did not move.
  void _hold() {
    _still?.cancel();
    if (_from == null) return;
    _from = null;
    widget.onHold?.call();
  }

  void _lost() {
    _still?.cancel();
    _from = null;
    _let();
  }

  /// Holding a thing opened what can be done with it, and then the finger moved on.
  void _closeHold() {
    final router = mounted ? GoRouter.maybeOf(context) : null;
    if (router == null || !router.canPop()) return;
    final at = router.routerDelegate.currentConfiguration.last.matchedLocation;
    if (at.startsWith('/hold/')) router.pop();
  }

  /// Only what is here already: iPadOS does not wait for the rest.
  Future<void> _ready(Lift lift) async {
    final drag = ++_drag;
    final core = ref.read(coreProvider);
    final all = await _things(core);
    if (all.any((t) => t.mains.isNotEmpty && !t.isHere)) return;
    final what = await _of(core, all);
    if (what == null || !_held(drag) || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    await lift.ready(
      what.$1,
      text: what.$2,
      at: box.localToGlobal(Offset.zero) & box.size,
      begun: _closeHold,
      // The long press of yfme came through already, or it did not.
      let: () {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) widget.onHold?.call();
      },
    );
  }

  @override
  void dispose() {
    _still?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final out = ref.watch(dragOutProvider);
    final lift = ref.watch(liftProvider);
    if (lift != null) {
      return Listener(
        onPointerDown: (e) => e.kind == PointerDeviceKind.touch ? _ready(lift).ignore() : null,
        onPointerUp: (_) {
          _let();
          lift.none().ignore();
        },
        // Holding opened a page, or iPadOS lifts the thing right now.
        onPointerCancel: (_) => _let(),
        child: widget.child,
      );
    }
    if (out == null) return widget.child;
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _MousePull: GestureRecognizerFactoryWithHandlers<_MousePull>(_MousePull.new, (g) {
          g
            ..onStart = ((_) => _begin(g.pointer).ignore())
            ..onEnd = ((_) => _let())
            ..onCancel = _let;
        }),
        if (out.finger)
          _FingerHold: GestureRecognizerFactoryWithHandlers<_FingerHold>(_FingerHold.new, (g) {
            g
              ..onLongPressStart = _taken
              ..onLongPressMoveUpdate = ((d) => _moved(d, g.pointer))
              ..onLongPressEnd = (_) {
                _hold();
                _let();
              }
              ..onLongPressCancel = _lost;
          }),
      },
      child: widget.child,
    );
  }
}

/// A finger that holds a thing. A moment shorter than what it lies on, which would open what can be done with it.
class _FingerHold extends LongPressGestureRecognizer {
  _FingerHold()
    : super(
        duration: kLongPressTimeout - const Duration(milliseconds: 50),
        supportedDevices: const {PointerDeviceKind.touch},
      );

  int pointer = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    pointer = event.pointer;
    super.addAllowedPointer(event);
  }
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
