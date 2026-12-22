import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../more/unlock_view.dart';
import '../system/unlock.dart';
import '../ui/night.dart';

/// Pages that show nothing of the chat, so they work while yfme is locked: sharing into it from another app, and the ones
/// before there is a chat.
const _throughTheLock = {'/share', '/welcome', '/pair'};

/// The lock over all of yfme. It comes down when yfme starts and when it was not used for as long as Settings says. The page
/// below stays where it was, unseen and out of reach. What is dropped on the window or shared into yfme is still taken.
class AppLock extends ConsumerStatefulWidget {
  const AppLock({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<AppLock> createState() => _AppLockState();
}

class _AppLockState extends ConsumerState<AppLock> {
  late final AppLifecycleListener _life;
  Timer? _due;
  Timer? _rest;

  /// When yfme was last in front, or touched.
  DateTime _used = Clock.now();

  /// The shortest rest that locks a window that is still in front: nobody wants to be locked out while reading.
  static const _reading = Duration(minutes: 5);

  CoreState get _now => ref.read(coreProvider).now;
  Locker get _locker => ref.read(lockerProvider.notifier);
  Duration get _after => Duration(seconds: whole(_now.settings['lock_after']));

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: _changed);
    widget.router.routerDelegate.addListener(_moved);
    HardwareKeyboard.instance.addHandler(_key);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    if (_now.me.computer) {
      _rest = Timer.periodic(const Duration(seconds: 30), (_) {
        if (Clock.now().difference(_used) >= (_after > _reading ? _after : _reading)) {
          _locker.cover();
        }
      });
    }
  }

  @override
  void dispose() {
    _life.dispose();
    widget.router.routerDelegate.removeListener(_moved);
    HardwareKeyboard.instance.removeHandler(_key);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _due?.cancel();
    _rest?.cancel();
    super.dispose();
  }

  bool _key(KeyEvent e) {
    _used = Clock.now();
    return false;
  }

  void _pointer(PointerEvent e) => _used = Clock.now();

  void _changed(AppLifecycleState s) {
    // The window that asks for the finger takes the front too.
    if (_locker.asking) return;
    final front = s == AppLifecycleState.resumed;
    // On a phone "inactive" is only a call, or the panel from the top; on a computer another window is in front.
    if (!front && s == AppLifecycleState.inactive && !_now.me.computer) return;
    if (front) {
      _due?.cancel();
      _due = null;
      if (Clock.now().difference(_used) >= _after && _left) _locker.cover();
      _left = false;
      _used = Clock.now();
    } else if (!_left) {
      _left = true;
      _used = Clock.now();
      if (_after == Duration.zero) return _locker.cover();
      // A phone may stop the clock behind this. Then coming back finds out.
      _due = Timer(_after, _locker.cover);
    }
  }

  bool _left = false;

  String _at = '';

  void _moved() {
    final at = widget.router.routerDelegate.currentConfiguration.uri.path;
    if (at == _at) return;
    _at = at;
    // The first page is found while the app is being built.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked =
        ref.watch(lockerProvider.select((s) => s.covered)) &&
        !_throughTheLock.contains(_at) &&
        !ref.watch(loudProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept, so that what a person was writing is still there.
        Offstage(
          offstage: locked,
          child: ExcludeFocus(
            excluding: locked,
            child: TickerMode(enabled: !locked, child: widget.child),
          ),
        ),
        if (locked) const LockPage(),
      ],
    );
  }
}

/// Something is on the screen that has to be seen while yfme is locked too: another device rings this one.
final loudProvider = NotifierProvider<Loud, bool>(Loud.new);

class Loud extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool on) => state = on;
}

/// What is seen while all of yfme is locked.
class LockPage extends ConsumerWidget {
  const LockPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Night(
    child: Builder(
      // It stands above the navigator, so it brings what a field to write in needs, and messages below do not show here.
      builder: (context) => Overlay.wrap(
        child: ScaffoldMessenger(
          child: Scaffold(
            body: SafeArea(
              child: UnlockView(
                top: const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: YfWordmark('yfme'),
                ),
                text: ref.now((s) => s.me.computer)
                    ? 'yfme is locked. What you drop on it is still kept.'
                    : 'yfme is locked. What you share to it is still kept.',
                why: 'Open yfme',
                onOpen: ref.read(lockerProvider.notifier).uncover,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
