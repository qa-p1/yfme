import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../system/camera_box.dart';
import '../ui/say.dart';

/// Takes a photo or a film and hands it back as a [DropFile].
class CameraPage extends ConsumerStatefulWidget {
  const CameraPage({super.key});

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends ConsumerState<CameraPage> with WidgetsBindingObserver {
  late final CameraBox _camera = ref.read(cameraProvider);
  bool _ready = false;
  bool _film = false;
  bool _front = false;
  bool _light = false;
  bool _busy = false;
  AppFailure? _problem;
  Stopwatch? _runs;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open().ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _camera.close().ignore();
    super.dispose();
  }

  /// Another app may need the camera, and the system takes it away in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _runs == null) {
      setState(() => _ready = false);
      _camera.close().ignore();
    } else if (state == AppLifecycleState.resumed && !_ready) {
      _open().ignore();
    }
  }

  Future<void> _open() async {
    try {
      await _camera.open(front: _front);
      _done(null);
    } on Object catch (e) {
      _done(failureOf(e));
    }
  }

  void _done(AppFailure? problem) {
    if (!mounted) return;
    setState(() {
      _ready = problem == null;
      _problem = problem;
    });
  }

  Future<void> _press() async {
    if (_busy || !_ready) return;
    HapticFeedback.mediumImpact().ignore();
    setState(() => _busy = true);
    try {
      if (_film && _runs == null) {
        await _camera.startFilm();
        // The page went while the camera began. Closing it ends the film.
        if (!mounted) return;
        _runs = Stopwatch()..start();
        _clock = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
      } else {
        _clock?.cancel();
        final file = _film ? await _camera.stopFilm() : await _camera.photo();
        if (mounted) Navigator.of(context).pop(DropFile(path: file, take: true));
        return;
      }
    } on Object catch (e) {
      _runs = null;
      _clock?.cancel();
      if (mounted) showYfToast(context, failureOf(e).text);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _turn() {
    setState(() {
      _front = !_front;
      _ready = false;
      _light = false;
    });
    _open().ignore();
  }

  void _shine() {
    setState(() => _light = !_light);
    _camera.light(_light).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final runs = _runs;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(YfSpace.l),
          child: Column(
            spacing: YfSpace.m,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  YfIconButton(
                    icon: Ph.x,
                    label: 'Close',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  if (runs != null) YfLive(sayLength(runs.elapsedMilliseconds)),
                  YfIconButton(
                    icon: _light ? PhFill.lightning : Ph.lightning,
                    label: _light ? 'Light off' : 'Light on',
                    onTap: _ready && !_front ? _shine : null,
                  ),
                ],
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(YfRadii.picture),
                  child: _problem != null
                      ? YfEmpty(
                          icon: Ph.camera,
                          title: 'The camera is not there',
                          detail: _problem!.text,
                          action: YfQuietButton(label: 'Try again', expand: false, onTap: _open),
                        )
                      : _ready
                      ? Center(child: _camera.view(context))
                      : const SizedBox.expand(),
                ),
              ),
              if (runs == null)
                SizedBox(
                  width: 220,
                  child: YfSegmented<bool>(
                    values: const [false, true],
                    labels: const ['Photo', 'Film'],
                    value: _film,
                    onChanged: (v) => setState(() => _film = v),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  const SizedBox(width: 56),
                  YfPress(
                    onTap: _ready && !_busy ? _press : null,
                    radius: 40,
                    label: !_film
                        ? 'Take the photo'
                        : runs == null
                        ? 'Start filming'
                        : 'Stop filming',
                    color: _film ? p.warn : p.accent,
                    child: SizedBox.square(
                      dimension: 80,
                      child: Icon(
                        !_film
                            ? Ph.camera
                            : runs == null
                            ? PhFill.record
                            : PhFill.stop,
                        size: 34,
                        color: _film ? p.warnSoft : p.onAccent,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: _camera.canTurn && runs == null
                        ? YfIconButton(
                            icon: Ph.cameraRotate,
                            label: 'Turn the camera',
                            size: 56,
                            onTap: _turn,
                          )
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
