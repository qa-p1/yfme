import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' as cam;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/failure.dart';
import '../core/log.dart';

/// The camera, for photos and films. One page uses it at a time and closes it.
abstract interface class CameraBox {
  /// Phones and tablets. Computers have no camera a person would hold up to something.
  bool get canUse;

  /// Whether yfme may use it already. False when the system will ask.
  Future<bool> get allowed;

  /// Asks for the camera if it was not allowed yet. Throws `no_permission` when it is refused.
  Future<void> open({bool front = false});

  /// Whether there is one on the other side.
  bool get canTurn;
  Future<void> light(bool on);

  /// What it sees, in its own shape.
  Widget view(BuildContext context);
  Future<String> photo();
  Future<void> startFilm();
  Future<String> stopFilm();
  Future<void> close();
}

final cameraProvider = Provider<CameraBox>((ref) {
  final box = PhoneCamera();
  ref.onDispose(() => box.close().ignore());
  return box;
});

class PhoneCamera implements CameraBox {
  cam.CameraController? _c;
  List<cam.CameraDescription> _all = const [];

  @override
  bool get canUse => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> get allowed => Permission.camera.isGranted;

  @override
  bool get canTurn => _all.map((c) => c.lensDirection).toSet().length > 1;

  @override
  Future<void> open({bool front = false}) async {
    try {
      await close();
      _all = await cam.availableCameras();
      final side = front ? cam.CameraLensDirection.front : cam.CameraLensDirection.back;
      final one = _all.where((c) => c.lensDirection == side).firstOrNull ?? _all.firstOrNull;
      if (one == null) throw const AppFailure('not_supported', why: 'camera');
      final c = _c = cam.CameraController(one, cam.ResolutionPreset.max);
      await c.initialize();
      await c.setFlashMode(cam.FlashMode.off);
    } on cam.CameraException catch (e) {
      Log.error('the camera did not open', e);
      throw AppFailure(
        e.code.contains('AccessDenied') || e.code.contains('AccessRestricted')
            ? 'no_permission'
            : 'not_supported',
        why: 'camera',
      );
    }
  }

  @override
  Widget view(BuildContext context) {
    final c = _c;
    return c == null || !c.value.isInitialized ? const SizedBox.shrink() : cam.CameraPreview(c);
  }

  Future<T> _do<T>(Future<T> Function(cam.CameraController c) work) async {
    final c = _c;
    if (c == null) throw const AppFailure('not_supported', why: 'camera');
    try {
      return await work(c);
    } on cam.CameraException catch (e) {
      Log.error('the camera stopped', e);
      throw const AppFailure('unknown', why: 'camera');
    }
  }

  @override
  Future<void> light(bool on) => _do(
    (c) => c.setFlashMode(
      !on
          ? cam.FlashMode.off
          : c.value.isRecordingVideo
          ? cam.FlashMode.torch
          : cam.FlashMode.auto,
    ),
  );

  @override
  Future<String> photo() => _do((c) async => (await c.takePicture()).path);
  @override
  Future<void> startFilm() => _do((c) async {
    await c.prepareForVideoRecording();
    await c.startVideoRecording();
  });
  @override
  Future<String> stopFilm() => _do((c) async => (await c.stopVideoRecording()).path);

  @override
  Future<void> close() async {
    final c = _c;
    _c = null;
    await c?.dispose();
  }
}
