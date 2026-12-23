import 'dart:async';
import 'dart:ffi' show DynamicLibrary, DynamicLibraryExtension, Void;
import 'dart:io';
import 'dart:ui' show AppExitType, PlatformDispatcher;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart' show calcWindowPosition;
import 'package:window_manager/window_manager.dart';

import '../core/log.dart';
import '../system/windows.dart';

const _toMain = WindowMethodChannel('yfme/windows', mode: ChannelMode.unidirectional);

/// Which small window this engine is for, or null in yfme's own.
Future<SystemSmall?> smallWindowHere() async {
  if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) return null;
  try {
    final own = await WindowController.fromCurrentEngine();
    final which = Small.values.where((s) => s.name == own.arguments).firstOrNull;
    if (which == null) return null;
    final small = SystemSmall(which);
    await own.setWindowMethodHandler((call) async {
      if (call.method == 'shown') small.came('${call.arguments ?? ''}');
    });
    // It may be wanted already. What was said before this engine listened is lost.
    final what = await _toMain.invokeMethod<String>('what', [which.name]);
    if (what != null && what.isNotEmpty) small.came(what);
    return small;
  } on Object catch (e) {
    Log.error('windows: which one this is', e);
    return null;
  }
}

/// A small window, from inside. Its place and size are looked after by yfme's own window.
class SystemSmall implements SmallWindow {
  SystemSmall(this.which);
  final Small which;
  final _shown = StreamController<String>.broadcast();

  /// What it is for now. The page may stand later than this is said, and a new one may come before the old one goes.
  String? _now;

  void came(String what) {
    _now = what;
    _shown.add(what);
  }

  @override
  late final Stream<String> shown = Stream.multi((to) {
    final now = _now;
    if (now != null) to.add(now);
    final sub = _shown.stream.listen(to.add);
    to.onCancel = sub.cancel;
  }, isBroadcast: true);

  Future<void> _say(String what, [String? more]) async {
    try {
      await _toMain.invokeMethod<void>(what, [which.name, ?more]);
    } on Object catch (e) {
      Log.error('windows: $what', e);
    }
  }

  @override
  Future<void> hide() {
    _now = null;
    return _say('hide');
  }

  @override
  Future<void> peek() => _say('peek');
  @override
  Future<void> open(String address) => _say('open', address);
}

/// On X11 the window that was drawn last leaves its GLX context on the thread, on purpose. A new engine wants an EGL one
/// there, and as long as the other is current it is refused: then the new window stays empty for good. GTK takes its own
/// back by itself when it draws the next time.
void _freeThread() {
  if (!Platform.isLinux) return;
  try {
    DynamicLibrary.process().lookupFunction<Void Function(), void Function()>(
      'gdk_gl_context_clear_current',
    )();
  } on Object catch (e) {
    Log.error('windows: the thread is not free', e);
  }
}

class _Made {
  _Made(this.engine, this.window);
  final WindowController engine;
  final Window window;
}

/// The windows of Windows, macOS and Linux. Each small one has an engine of its own; its frame is handled from here.
class SystemDeskWindows implements DeskWindows {
  /// Must be made before there is a second window, so that it finds yfme's own.
  SystemDeskWindows() {
    _main?.addListener((e) {
      if (e is WindowCloseRequestedEvent) {
        e.request.cancel();
        _closing.add(null);
      }
    });
    _toMain.setMethodCallHandler(_asked).ignore();
  }

  final Window? _main =
      WindowManager.instance.getCurrent() ?? WindowManager.instance.getAll().firstOrNull;
  final _closing = StreamController<void>.broadcast();
  final _wanted = StreamController<String>.broadcast();
  final _made = <Small, Future<_Made?>>{};
  final _up = <Small>{};

  /// What each was shown for last.
  final _what = <Small, String>{};

  @override
  Stream<void> get closing => _closing.stream;
  @override
  Stream<String> get wanted => _wanted.stream;

  Future<Object?> _asked(MethodCall call) async {
    final args = (call.arguments as List).cast<String>();
    final w = Small.values.byName(args.first);
    switch (call.method) {
      case 'what':
        return _what[w];
      case 'hide':
        await hide(w);
      case 'peek':
        (await _made[w])?.window.showInactive();
      case 'open':
        await hide(w);
        _wanted.add(args[1]);
    }
    return null;
  }

  @override
  Future<bool> prepare(Small w) async => await (_made[w] ??= _make(w)) != null;

  /// The window system tells engines and frames apart in different ways, so the new frame is the one that was not there
  /// before. Only one is made at a time.
  Future<_Made?> _make(Small w) async {
    await Future.wait([
      for (final e in _made.entries)
        if (e.key != w) e.value,
    ]);
    try {
      final before = {for (final x in WindowManager.instance.getAll()) x.id};
      _freeThread();
      final engine = await WindowController.create(
        WindowConfiguration(hiddenAtLaunch: true, arguments: w.name),
      );
      Window? found;
      for (var i = 0; i < 40 && found == null; i++) {
        found = WindowManager.instance.getAll().where((x) => !before.contains(x.id)).firstOrNull;
        if (found == null) await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (found == null) {
        Log.warn('windows: the frame of ${w.name} was not found');
        return null;
      }
      final frame = found
        ..title = 'yfme'
        ..setFrameless(true)
        ..isResizable = false
        ..isAlwaysOnTop = true
        ..isVisibleInTaskbar = false
        ..isVisibleOnAllWorkspaces = true
        ..hasShadow = w != Small.shot
        ..setCornerPreference(
          w == Small.shot ? WindowCornerPreference.doNotRound : WindowCornerPreference.round,
        );
      if (w != Small.shot) frame.setSize(w.size.toNative(), false);
      frame.addListener((e) {
        // A click elsewhere is done with the picker. The chat stays, so that things can be dragged onto it.
        if (e is WindowBlurredEvent && w == Small.picker && _up.contains(w)) hide(w).ignore();
        if (e is WindowCloseRequestedEvent) {
          e.request.cancel();
          hide(w).ignore();
        }
      });
      return _Made(engine, frame);
    } on Object catch (e) {
      Log.error('windows: ${w.name}', e);
      return null;
    }
  }

  @override
  bool isShown(Small w) => _up.contains(w);

  @override
  Future<void> show(Small w, [String what = '']) async {
    _what[w] = what;
    if (!await prepare(w)) return;
    final m = (await _made[w])!;
    // Its page begins anew while nobody sees it yet. A page that is still starting is new anyway.
    await _tell(m, what);
    final void Function() place;
    if (w == Small.shot) {
      final at = (await _usable()).toNative();
      place = () => m.window.bounds = at;
    } else {
      final at = await calcWindowPosition(w.size, switch (w) {
        Small.popup => Alignment.bottomRight,
        _ => const Alignment(0, -.45),
      });
      final edge = w == Small.popup ? const Offset(-16, -16) : Offset.zero;
      place = () => m.window.position = (at + edge).toNative();
    }
    place();
    _up.add(w);
    m.window
      ..show()
      ..focus();
    // Some window systems forget the place of a window that was never there before.
    if (w != Small.shot) place();
  }

  Future<void> _tell(_Made m, String what) async {
    // The first time its engine may need a moment before it listens.
    for (var i = 0; i < 40; i++) {
      try {
        await m.engine.invokeMethod<void>('shown', what);
        return;
      } on Object {
        if (what.isEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  @override
  Future<void> hide(Small w) async {
    final m = await _made[w];
    if (m == null) return;
    _up.remove(w);
    // On macOS only this gives the app below its focus back.
    m.window
      ..blur()
      ..hide();
  }

  @override
  bool get mainShown => _main?.isVisible ?? true;

  @override
  void showMain() {
    final m = _main;
    if (m == null) return;
    if (m.isMinimized) m.restore();
    m
      ..show()
      ..focus();
  }

  @override
  void hideMain() => _main?.hide();

  /// Where windows may be on the screen with the pointer.
  static Future<Rect> _usable() async => Rect.fromPoints(
    await calcWindowPosition(Size.zero, Alignment.topLeft),
    await calcWindowPosition(Size.zero, Alignment.bottomRight),
  );

  @override
  Future<Rect> screen() async {
    final r = await _usable();
    final s = PlatformDispatcher.instance.views.first.devicePixelRatio;
    return Rect.fromLTRB(r.left * s, r.top * s, r.right * s, r.bottom * s);
  }

  @override
  Future<void> end() => ServicesBinding.instance.exitApplication(AppExitType.required);
}
