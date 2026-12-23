import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../core/real_core.dart';
import '../desk/drop_target.dart';
import '../system/disk_lock.dart';
import '../system/unlock.dart';
import '../thing/thing_page.dart';
import '../ui/keyboard_away.dart';
import '../ui/messages.dart';
import '../ui/pictures.dart';
import '../ui/thing_pages.dart';
import 'binding.dart';
import 'boot.dart';
import 'desk_shell.dart';
import 'events.dart';
import 'lock.dart';
import 'pictures.dart';
import 'router.dart';
import 'services.dart';
import 'ways_in.dart';

final _light = yfTheme(YfBrand.yfme.light);
final _dark = yfTheme(YfBrand.yfme.dark);

/// Starts the core and shows the app, or says why it does not start. A device that was removed from its chat begins anew.
class Start extends StatefulWidget {
  const Start({
    super.key,
    this.boot = bootCore,
    this.showRunning = askRunning,
    this.quit = _quit,
    this.services,
    this.first,
    this.overrides = const [],
  });

  final Future<CoreApi> Function() boot;

  /// What runs beside the screens. Null in small windows, which leave that to yfme's own.
  final Future<AppServices> Function(CoreApi core)? services;

  /// Asks the yfme that runs already to show itself.
  final Future<bool> Function() showRunning;
  final Future<void> Function() quit;

  /// As in [Yfme].
  final String? first;
  final List<Override> overrides;

  @override
  State<Start> createState() => _StartState();
}

Future<void> _quit() => ServicesBinding.instance.exitApplication(AppExitType.required);

class _StartState extends State<Start> {
  CoreApi? _core;
  AppServices? _services;
  AppFailure? _failure;
  StreamSubscription<CoreState>? _gone;

  @override
  void initState() {
    super.initState();
    _start().ignore();
  }

  Future<void> _start() async {
    try {
      final core = await widget.boot();
      final services = await widget.services?.call(core);
      if (!mounted) return core.dispose().ignore();
      setState(() {
        _core = core;
        _services = services;
        _failure = null;
      });
      // The first page comes first.
      if (services != null) {
        unawaited(WidgetsBinding.instance.endOfFrame.then((_) => services.start()));
      }
      _gone = core.states.listen((s) {
        if (s.problem == 'gone') _again().ignore();
      });
    } on Object catch (e) {
      final f = failureOf(e);
      // A second start only brings the first one to the front.
      if (f.code == 'locked' && await widget.showRunning()) return widget.quit();
      if (mounted) setState(() => _failure = f);
    }
  }

  Future<void> _again() async {
    _gone?.cancel().ignore();
    final old = _core;
    final services = _services;
    setState(() => _core = _services = _failure = null);
    await services?.dispose();
    await old?.dispose();
    await _start();
  }

  @override
  void dispose() {
    _gone?.cancel().ignore();
    _services?.dispose().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final core = _core;
    if (core != null) {
      return Yfme(
        key: ObjectKey(core),
        core: core,
        first: widget.first,
        overrides: [
          if (core is RealCore) diskLockedProvider.overrideWith(_diskLocked),
          ...widget.overrides,
          ...?_services?.overrides,
        ],
      );
    }
    return MaterialApp(
      title: 'yfme',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      home: _failure == null ? const Scaffold() : NoStartPage(failure: _failure!, again: _again),
    );
  }
}

/// The chat lies in yfme's own folder, the files perhaps in another one.
Future<bool?> _diskLocked(Ref ref) async {
  final core = ref.watch(coreProvider);
  if (!core.now.me.computer) return null;
  final files = str(core.now.settings['files_dir']);
  return ref.watch(diskLockProvider).all({(await dataDir()).path, if (files.isNotEmpty) files});
}

/// The app on a core that runs.
class Yfme extends StatelessWidget {
  const Yfme({super.key, required this.core, this.first, this.overrides = const []});

  final CoreApi core;

  /// The address to begin at, for tests and for small windows.
  final String? first;

  /// What this app has that no screen can make itself, like the saver; and the stand-ins of tests.
  final List<Override> overrides;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [coreProvider.overrideWithValue(core), ...overrides],
    retry: (_, _) => null,
    child: _Yfme(first: first),
  );
}

class _Yfme extends ConsumerStatefulWidget {
  const _Yfme({this.first});
  final String? first;

  @override
  ConsumerState<_Yfme> createState() => _YfmeState();
}

class _YfmeState extends ConsumerState<_Yfme> {
  late final _core = ref.read(coreProvider);
  late final _setUp = SetUp(_core);
  late final GoRouter _router = makeRouter(_core, setUp: _setUp, first: widget.first);

  @override
  void dispose() {
    _router.dispose();
    _setUp.dispose();
    super.dispose();
  }

  double _beside(BuildContext context) =>
      context.yfWide &&
          isFramed(_router.routerDelegate.currentConfiguration.uri.path) &&
          !ref.read(lockerProvider).covered
      ? YfSize.sidebar + 32
      : 0;

  @override
  Widget build(BuildContext context) {
    final (look, size, haptics) = ref.now(
      (s) => (s.settings['look'], realOr(s.settings['text_size']) ?? 1, s.settings['haptics']),
    );
    YfBinding.haptics = haptics != false;
    return MaterialApp.router(
      title: 'yfme',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: switch (look) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      routerConfig: _router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: OwnTextSize(MediaQuery.textScalerOf(context), size)),
        child: KeyboardAway(
          child: PassingMessages(
            child: Pictures(
              source: CorePictures(_core),
              child: ThingPages(
                page: _page,
                child: CoreEvents(
                  router: _router,
                  child: WaysIn(
                    router: _router,
                    child: DeskShell(
                      router: _router,
                      // Outside the lock, so that dropping works while yfme is locked.
                      child: DropArea(
                        beside: _beside,
                        child: AppLock(router: _router, child: child!),
                      ),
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
}

Widget _page(String thing) => ThingPage(thing: thing);

/// The text size of the system, times the one from Settings.
@immutable
class OwnTextSize extends TextScaler {
  const OwnTextSize(this.system, this.own);
  final TextScaler system;
  final double own;

  @override
  double scale(double fontSize) => system.scale(fontSize) * own;

  @override
  // Old widgets still ask for it.
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor * own;

  @override
  bool operator ==(Object other) =>
      other is OwnTextSize && other.system == system && other.own == own;
  @override
  int get hashCode => Object.hash(system, own);
}

/// Says why yfme does not start, and what helps.
class NoStartPage extends StatelessWidget {
  const NoStartPage({super.key, required this.failure, required this.again});

  final AppFailure failure;
  final Future<void> Function() again;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final (icon, title, text) = switch (failure.code) {
      'locked' => (
        Ph.appWindow,
        'yfme runs already, but does not answer',
        'Close it in the tray, or restart this device. Then try again.',
      ),
      'disk_full' => (
        Ph.hardDrive,
        'The disk is full',
        'yfme needs a little room to open your chat. Free some space, then try again.',
      ),
      'no_permission' => (
        Ph.lockSimple,
        'yfme may not open its folder',
        'Allow it to read and write there, then try again.',
      ),
      'damaged' => (
        Ph.warning,
        'Something in the chat’s folder is damaged',
        'Your files are still there. If it stays like this, bring the chat back from another device '
            'or from a backup.',
      ),
      _ => (Ph.warning, 'yfme could not start', failure.text),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(YfSpace.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.m,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: YfBadge(icon, size: 64),
                  ),
                  Text(title, style: YfType.headline.copyWith(color: p.ink)),
                  Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
                  const SizedBox(height: YfSpace.s),
                  YfPrimaryButton(label: 'Try again', icon: Ph.arrowClockwise, onTap: again),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
