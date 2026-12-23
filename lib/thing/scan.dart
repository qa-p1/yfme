import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/paper_camera.dart';
import '../system/pick.dart';
import '../system/plain_picture.dart';
import '../ui/explain.dart';
import '../ui/say.dart';
import 'draw/board.dart' show askLeave;
import 'scan/paper.dart';
import 'scan/parts.dart';
import 'scan/stages.dart';

/// Papers become one PDF with its words. A phone takes a page by itself when it lies still; a computer takes pictures.
class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key});

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> with WidgetsBindingObserver {
  static const _looks = [
    YfChoice('clean', 'Clean', icon: Ph.magicWand),
    YfChoice('colour', 'Colour', icon: Ph.palette),
    YfChoice('bw', 'Black and white', icon: Ph.circleHalf),
  ];

  /// So often it looks where the paper is. Four times the same are 0.6 seconds.
  static const _pause = Duration(milliseconds: 150);

  late final PaperCamera _camera = ref.read(paperCameraProvider);
  final _steady = Steady();
  Timer? _next;
  bool _open = false;
  bool _light = false;
  AppFailure? _problem;

  /// Where the paper is right now.
  Corners? _seen;

  final _pages = <TakenPage>[];

  /// The page that is looked at. Null while the camera looks.
  int? _at;
  String _look = 'clean';

  /// Codes found on the pages, and whether they were kept.
  final _codes = <String, bool>{};
  bool _taking = false;
  bool _keeping = false;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_camera.canUse) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start(ask: false).ignore());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _next?.cancel();
    _camera.close().ignore();
    super.dispose();
  }

  /// Another app may need the camera, and the system takes it away in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _open) {
      _next?.cancel();
      setState(() => _open = false);
      _camera.close().ignore();
    } else if (state == AppLifecycleState.resumed && _camera.canUse && !_open && _problem == null) {
      _start(ask: false).ignore();
    }
  }

  // ---- the camera ----

  Future<void> _start({required bool ask}) async {
    try {
      if (!ask && !await _camera.allowed) {
        if (!mounted) return;
        final go = await explain(
          context,
          icon: Ph.scan,
          title: 'Scan paper',
          text: 'yfme uses the camera only while it is open here. The pages stay on your own devices.',
        );
        if (!go) {
          if (mounted) setState(() => _problem = const AppFailure('no_permission'));
          return;
        }
      }
      await _camera.open();
      if (!mounted) {
        await _camera.close();
        return;
      }
      setState(() {
        _open = true;
        _light = false;
        _problem = null;
      });
      _again();
    } on Object catch (e) {
      if (mounted) setState(() => _problem = failureOf(e));
    }
  }

  void _again() {
    _next?.cancel();
    if (mounted && _open && _at == null) _next = Timer(_pause, () => _see().ignore());
  }

  /// Looks once where the paper is, and takes it when it lies still.
  Future<void> _see() async {
    if (_taking || _keeping) return _again();
    try {
      final path = await _camera.look();
      if (path != null) {
        final got = await ref.read(coreProvider).ask(Ask('paper', {'path': path}));
        if (!mounted || _at != null || !_open) return;
        final now = cornersOf(got['corners']);
        setState(() => _seen = now);
        if (_steady.see(now) && !_taking) await _take();
      }
    } on Object {
      // One picture that could not be read. The next one comes at once.
    }
    _again();
  }

  Future<void> _take() async {
    if (_taking || !_open) return;
    HapticFeedback.mediumImpact().ignore();
    setState(() => _taking = true);
    try {
      final photo = await _camera.photo();
      _steady.took();
      await _add(photo, seen: _seen);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _shine() async {
    try {
      await _camera.light(!_light);
      if (mounted) setState(() => _light = !_light);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  // ---- pages ----

  /// The edges are found once more on the photo itself, which is far sharper than what the camera shows.
  Future<void> _add(String photo, {Corners? seen}) async {
    final core = ref.read(coreProvider);
    final got = await core.ask(Ask('paper', {'path': photo}));
    if (!mounted) return;
    final (w, h) = (whole(got['w']), whole(got['h']));
    final found = cornersOf(got['corners']) ?? seen;
    setState(
      () => _pages.add(
        TakenPage(
          photo: photo,
          shape: w > 0 && h > 0 ? w / h : 3 / 4,
          corners: found ?? wholePicture,
          found: found != null,
        ),
      ),
    );
    _read(photo).ignore();
    await _make(_pages.length - 1);
  }

  Future<void> _read(String photo) async {
    final codes = await ref.read(codesOnProvider)(photo);
    if (mounted && codes.isNotEmpty) {
      setState(() {
        for (final c in codes) {
          _codes.putIfAbsent(c, () => false);
        }
      });
    }
  }

  /// Makes the clean page. When the corners or the look changed in the meantime, the newer one counts.
  Future<void> _make(int i) async {
    final page = _pages[i];
    final look = _look;
    final got = await ref
        .read(coreProvider)
        .ask(
          Ask('scan_page', {
            'path': page.photo,
            'corners': cornersJson(page.corners),
            'look': look,
          }),
        );
    if (!mounted || look != _look) return;
    final now = _pages.indexWhere((p) => identical(p, page));
    if (now >= 0) setState(() => _pages[now] = page.done(str(got['path'])));
  }

  Future<void> _remake(int i) async {
    try {
      await _make(i);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  void _use(String look) {
    if (look == _look || _keeping) return;
    setState(() {
      _look = look;
      for (final (i, p) in _pages.indexed) {
        _pages[i] = p.done(null);
      }
    });
    for (var i = 0; i < _pages.length; i++) {
      _remake(i).ignore();
    }
  }

  void _show(int? at) {
    setState(() => _at = at);
    if (at == null) {
      _seen = null;
      _again();
    }
  }

  void _drop(int i) {
    final page = _pages[i];
    setState(() {
      _pages.removeAt(i);
      _at = _pages.isEmpty ? null : i.clamp(0, _pages.length - 1);
    });
    if (_at == null) _again();
    showYfToast(
      context,
      'Page ${i + 1} is out',
      action: 'Undo',
      onAction: () {
        if (mounted) setState(() => _pages.insert(i.clamp(0, _pages.length), page));
      },
    );
  }

  Future<void> _pick() async {
    if (_taking) return;
    try {
      final got = await ref.read(pickerProvider).photos();
      if (!mounted || got.isEmpty) return;
      setState(() => _taking = true);
      for (final f in got) {
        if (f.path case final path?) {
          final file = FileRef(name: f.name ?? path);
          await _add(await ref.read(plainPictureProvider)(Uri.file(path), file) ?? path);
        }
        if (!mounted) return;
      }
      if (_pages.isNotEmpty) _show(_pages.length - 1);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  // ---- keeping ----

  Future<void> _keep() async {
    if (_keeping || _pages.isEmpty) return;
    setState(() => _keeping = true);
    try {
      for (var i = 0; i < _pages.length; i++) {
        if (_pages[i].made == null) await _make(i);
      }
      if (!mounted) return;
      // No page may be missing without a word.
      if (_pages.any((p) => p.made == null)) throw const AppFailure('unknown', why: 'scan');
      final made = await ref
          .read(coreProvider)
          .ask(
            Ask('scan_pdf', {
              'pages': [for (final p in _pages) p.made!],
            }),
          );
      if (!mounted) return;
      final id = await ref.dropNext(
        Drop(
          files: [
            DropFile(path: str(made['path']), name: 'Scan ${sayDate(Clock.now())}.pdf', take: true),
          ],
        ),
      );
      if (id == null || !mounted) return;
      final router = GoRouter.of(context);
      showYfToast(
        context,
        '${sayCount(_pages.length, 'page')} in your chat',
        action: 'Open',
        onAction: () => router.push('/thing/$id').ignore(),
      );
      _go();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _keeping = false);
    }
  }

  Future<void> _keepCode(String code) async {
    final id = await ref.dropNext(Drop(text: code));
    if (id != null && mounted) setState(() => _codes[code] = true);
  }

  void _go() {
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop().ignore();
    });
  }

  Future<void> _leave() async {
    if (_keeping) return;
    if (await askLeave(context, what: 'scan') && mounted) _go();
  }

  // ---- the page ----

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final at = _at;
    final some = _pages.isNotEmpty;
    return PopScope(
      canPop: _left || !some,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) _leave().ignore();
      },
      child: LayoutBuilder(
        builder: (context, box) => YfPage(
          title: 'Scan paper',
          actions: [
            if (some)
              YfPress(
                onTap: () => _show(at == null ? _pages.length - 1 : null),
                radius: YfRadii.pill,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: YfSize.minTap,
                    minWidth: YfSize.minTap,
                  ),
                  child: Center(widthFactor: 1, child: YfPill(sayCount(_pages.length, 'page'))),
                ),
              ),
          ],
          children: [
            SizedBox(
              height: (box.maxHeight * .592).clamp(240, 640),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(YfRadii.picture),
                child: ColoredBox(
                  color: p.surface,
                  child: at == null
                      ? _live(context)
                      : ReviewStage(
                          page: _pages[at],
                          onChanged: (c) =>
                              _keeping ? null : setState(() => _pages[at] = _pages[at].at(c)),
                          onEnd: () => _remake(at).ignore(),
                        ),
                ),
              ),
            ),
            if (at != null)
              PageStrip(
                pages: [for (final p in _pages) p.made],
                at: at,
                onGo: _show,
                onDrop: _keeping ? null : () => _drop(at),
              ),
            YfChips<String>(choices: _looks, value: _look, onChanged: _use, scroll: true),
            for (final MapEntry(key: code, value: kept) in _codes.entries)
              CodeCard(code: code, onKeep: kept ? null : () => _keepCode(code).ignore()),
            ScanButtons(
              camera: _camera.canUse,
              looks: at == null,
              ready: _camera.canUse && _problem == null && _open && !_taking && !_keeping,
              onPhotos: _keeping ? null : () => _pick().ignore(),
              onTake: () => _take().ignore(),
              onBack: () => _show(null),
              onKeep: !some || _keeping || _taking ? null : () => _keep().ignore(),
              any: some,
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                _keeping
                    ? 'Reading the words'
                    : at == null && some && _camera.canUse
                    ? 'Page ${_pages.length} is taken. Lay down the next one.'
                    : 'Straightens itself and finds the words.',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _live(BuildContext context) {
    final problem = _problem;
    if (!_camera.canUse || problem != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(YfSpace.l),
          child: YfEmpty(
            icon: Ph.scan,
            title: problem == null ? 'Start with a picture' : 'The camera is not there',
            detail: problem == null
                ? 'Choose photos of your papers. The edges are found by themselves.'
                : problem.text,
            action: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: YfSpace.cards,
              children: [
                YfQuietButton(
                  label: 'Choose pictures',
                  icon: Ph.images,
                  expand: false,
                  onTap: () => _pick().ignore(),
                ),
                if (problem != null)
                  YfQuietButton(
                    label: 'Try the camera again',
                    expand: false,
                    onTap: () => _start(ask: true).ignore(),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (!_open) return const SizedBox.expand();
    return LiveStage(camera: _camera, seen: _seen, light: _light, onLight: () => _shine().ignore());
  }
}
