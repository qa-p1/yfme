import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../core/log.dart';
import '../desk/shot.dart';
import '../system/screenshot.dart';
import '../system/windows.dart';
import '../ui/kind.dart';

/// What yfme is on a computer besides its window: the tray, the small windows and their shortcuts, and the way out.
class DeskShell extends ConsumerStatefulWidget {
  const DeskShell({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<DeskShell> createState() => _DeskShellState();
}

class _DeskShellState extends ConsumerState<DeskShell> {
  late final DeskWindows? _windows = ref.read(deskWindowsProvider);
  late final Tray? _tray = ref.read(trayProvider);
  late final CoreApi _core = ref.read(coreProvider);
  final _subs = <StreamSubscription<Object?>>[];
  AppLifecycleListener? _life;
  Timer? _soon;
  bool _inTray = false;

  /// Asking something about leaving, so that a second press does not ask it twice.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    final w = _windows;
    if (w == null) return;
    _subs
      ..add(_core.events.listen(_on))
      ..add(w.closing.listen((_) => _close().ignore()))
      ..add(w.wanted.listen(_go))
      ..add(_core.states.listen(_screen));
    _life = AppLifecycleListener(
      onExitRequested: () async {
        // Command Q means it; elsewhere this is only the window's own cross.
        (defaultTargetPlatform == TargetPlatform.macOS ? _quit() : _close()).ignore();
        return AppExitResponse.cancel;
      },
    );
    _inTray =
        _tray?.show([
          ('Open yfme', _main),
          ('Open the chat', () => _small(Small.popup).ignore()),
          ('Paste anything', () => _small(Small.picker).ignore()),
          ('Screenshot to yfme', () => _shoot().ignore()),
          null,
          ('Quit yfme', () => _quit().ignore()),
        ], onTap: _main) ??
        false;
    // After the first pages are read, so that starting is not slower for it.
    _soon = Timer(const Duration(seconds: 2), () async {
      await w.prepare(Small.picker);
      await w.prepare(Small.popup);
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel().ignore();
    }
    _life?.dispose();
    _soon?.cancel();
    if (_inTray) _tray?.remove();
    super.dispose();
  }

  /// A computer that is the Home device too tells the others that somebody can look at it, so that they go on offering it.
  void _screen(CoreState s) {
    if (!s.me.home || s.me.hasScreen) return;
    _core.run(Wants(s.me.id, Screened.screen, true)).ignore();
  }

  BuildContext? get _page => widget.router.routerDelegate.navigatorKey.currentContext;

  void _main() => _windows?.showMain();

  void _go(String address) {
    _main();
    widget.router.go(address);
  }

  void _on(CoreEvent e) {
    switch (e) {
      case OpenWindow(window: 'picker'):
        _small(Small.picker).ignore();
      case OpenWindow(window: 'popup'):
        _small(Small.popup).ignore();
      case OpenWindow(window: 'shot'):
        _shoot().ignore();
      // Another device rings this one, opens a thing here or wants its chat to join: that has to be seen.
      case OpenWindow() || OpenThing() || OpenLink() || OpenFiles() || RingRequest() || PairAsk():
        _main();
      default:
        break;
    }
  }

  /// The same shortcut takes it away again.
  Future<void> _small(Small w) async {
    final all = _windows!;
    if (!_core.now.setUp) return _main();
    if (all.isShown(w)) return all.hide(w);
    // Where the system gives no second window, the page is in yfme's own.
    if (!await all.prepare(w)) return _go(w.address);
    await all.show(w);
  }

  bool _shooting = false;

  Future<void> _shoot() async {
    final all = _windows!;
    if (_shooting || !_core.now.setUp) return;
    _shooting = true;
    try {
      final shot = await ref.read(screenshotsProvider).take(await all.screen());
      if (shot == null) return;
      if (shot.cut) {
        await _core.drop(shotDrop(shot.path));
      } else if (await all.prepare(Small.shot)) {
        await all.show(Small.shot, shot.path);
      } else {
        // Without a window to choose in, all of it is kept. It can be cropped in yfme.
        await _core.drop(shotDrop(shot.path));
      }
    } on Object catch (e) {
      Log.error('screenshot', e);
      _main();
      if (!mounted) return;
      failureOf(e).code == 'not_supported'
          ? showYfToast(
              context,
              'This desktop lets no app take its picture. Use its own key, yfme keeps what it copies.',
            )
          : showFailure(context, e);
    } finally {
      _shooting = false;
    }
  }

  /// The cross of the window: yfme goes on in the tray. The first time it says so.
  Future<void> _close() async {
    if (_asking) return;
    final page = _page;
    if (!_core.now.on('tray_hint') || page == null) return _windows!.hideMain();
    _asking = true;
    final quit = await showYfSheet<bool>(page, builder: (_) => _TraySheet(tray: _inTray));
    _asking = false;
    if (quit == null || !mounted) return;
    await ref.run(const Setting('tray_hint', false));
    quit ? await _quit() : _windows!.hideMain();
  }

  Future<void> _quit() async {
    if (_asking) return;
    if (_core.now.moving) {
      _main();
      final page = _page;
      if (page != null) {
        _asking = true;
        final sure = await showYfSheet<bool>(
          page,
          builder: (_) => _QuitSheet(
            count: _core.now.transfers.where((t) => t.state == TransferState.moving).length,
          ),
        );
        _asking = false;
        if (sure != true || !mounted) return;
      }
    }
    try {
      await _core.run(const Quit());
    } on Object catch (e) {
      Log.error('quit', e);
    }
    if (_inTray) _tray?.remove();
    _inTray = false;
    await _windows!.end();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TraySheet extends StatelessWidget {
  const _TraySheet({required this.tray});
  final bool tray;

  @override
  Widget build(BuildContext context) => _Ask(
    icon: Ph.tray,
    title: 'yfme goes on without its window',
    text: tray
        ? 'So your other devices still reach this computer. You find it beside the clock, and quit it there.'
        : 'So your other devices still reach this computer. Start yfme again to see its window.',
    main: ('Close the window', false),
    other: ('Quit yfme', true),
  );
}

class _QuitSheet extends StatelessWidget {
  const _QuitSheet({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => _Ask(
    icon: Ph.arrowsDownUp,
    title: count == 1 ? 'Something is still on its way' : '$count things are still on their way',
    text: 'If you quit, they wait and go on when yfme runs again. Nothing is lost.',
    main: ('Keep yfme running', false),
    other: ('Quit anyway', true),
  );
}

class _Ask extends StatelessWidget {
  const _Ask({
    required this.icon,
    required this.title,
    required this.text,
    required this.main,
    required this.other,
  });

  final IconData icon;
  final String title;
  final String text;
  final (String, bool) main;
  final (String, bool) other;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: YfBadge(icon)),
        Text(title, style: YfType.heading.copyWith(color: p.ink)),
        Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
        YfPrimaryButton(label: main.$1, onTap: () => Navigator.of(context).pop(main.$2)),
        YfQuietButton(label: other.$1, onTap: () => Navigator.of(context).pop(other.$2)),
      ],
    );
  }
}
