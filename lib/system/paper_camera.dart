import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart' as cam;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScannerPlatform;
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';

import '../core/failure.dart';
import '../core/log.dart';
import 'pick.dart' show passing;

/// The camera for paper: it takes sharp photos, and in between gives small pictures of what it sees, so that the edges
/// can be found before a photo is taken.
abstract interface class PaperCamera {
  /// Phones and tablets. A computer takes its pages from pictures.
  bool get canUse;
  Future<bool> get allowed;

  /// Asks for the camera if it was not allowed yet. Throws `no_permission` when it is refused.
  Future<void> open();

  /// Width by height of what it sees, as it is held.
  double get shape;

  /// What it sees, as large as its place.
  Widget view();

  /// A small grey picture of now, or null when there is no new one yet.
  Future<String?> look();
  Future<String> photo();
  Future<void> light(bool on);
  Future<void> close();
}

final paperCameraProvider = Provider<PaperCamera>((ref) {
  final camera = PhonePaperCamera();
  ref.onDispose(() => camera.close().ignore());
  return camera;
});

/// What the codes on a picture say. Nothing where the system cannot read them: on Windows and Linux.
final codesOnProvider = Provider<Future<List<String>> Function(String file)>((_) => _codesOn);

Future<List<String>> _codesOn(String file) async {
  if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return const [];
  try {
    final found = await MobileScannerPlatform.instance.analyzeImage(file);
    return {for (final b in found?.barcodes ?? const []) ?b.rawValue as String?}.toList();
  } on Object catch (e) {
    // A page without its codes is still a page.
    Log.warn('scan: codes could not be read: ${e.runtimeType}');
    return const [];
  }
}

class PhonePaperCamera implements PaperCamera {
  cam.CameraController? _c;
  bool _wanted = false;
  Completer<cam.CameraImage>? _next;
  int _n = 0;

  @override
  bool get canUse => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> get allowed => Permission.camera.isGranted;

  @override
  Future<void> open() async {
    try {
      await close();
      final all = await cam.availableCameras();
      final one =
          all.where((c) => c.lensDirection == cam.CameraLensDirection.back).firstOrNull ??
          all.firstOrNull;
      if (one == null) throw const AppFailure('not_supported', why: 'camera');
      final c = _c = cam.CameraController(
        one,
        cam.ResolutionPreset.max,
        enableAudio: false,
        // Its first part is the light alone, which is all that edges need.
        imageFormatGroup: cam.ImageFormatGroup.yuv420,
      );
      await c.initialize();
      await c.setFlashMode(cam.FlashMode.off);
      await _watch();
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

  Future<void> _watch() async {
    final c = _c;
    if (c == null || c.value.isStreamingImages) return;
    try {
      await c.startImageStream((image) {
        if (!_wanted) return;
        _wanted = false;
        _next?.complete(image);
        _next = null;
      });
    } on cam.CameraException catch (e) {
      // Without it a page is still taken by hand.
      Log.error('the camera gives no small pictures', e);
    }
  }

  bool get _upright => switch (_c?.value.deviceOrientation) {
    DeviceOrientation.landscapeLeft || DeviceOrientation.landscapeRight => false,
    _ => true,
  };

  @override
  double get shape {
    final wide = _c?.value.aspectRatio ?? 4 / 3;
    return _upright ? 1 / wide : wide;
  }

  @override
  Widget view() {
    final c = _c;
    return c == null || !c.value.isInitialized ? const SizedBox.shrink() : cam.CameraPreview(c);
  }

  @override
  Future<String?> look() async {
    final c = _c;
    if (c == null || !c.value.isStreamingImages || _next != null) return null;
    final next = _next = Completer();
    _wanted = true;
    final image = await next.future
        .timeout(
          const Duration(milliseconds: 500),
          onTimeout: () {
            _next = null;
            throw TimeoutException('no picture');
          },
        )
        .then<cam.CameraImage?>((i) => i, onError: (Object _) => null);
    if (image == null || image.planes.isEmpty) return null;
    final light = image.planes.first;
    // Some systems turn the picture themselves. Then it is already as high as it is held.
    final turned = (image.width < image.height) == _upright;
    final small = GreyPicture.of(
      light.bytes,
      rowBytes: light.bytesPerRow,
      w: image.width,
      h: image.height,
      quarters: turned ? 0 : _quarters(c),
    );
    final to = File(path.join((await passing()).path, 'look${_n++ % 2}.bmp'));
    await to.writeAsBytes(small.bmp());
    return to.path;
  }

  static int _quarters(cam.CameraController c) {
    final held = switch (c.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 1,
      DeviceOrientation.portraitDown => 2,
      DeviceOrientation.landscapeRight => 3,
    };
    return (c.description.sensorOrientation ~/ 90 - held) % 4;
  }

  @override
  Future<String> photo() async {
    final c = _c;
    if (c == null) throw const AppFailure('not_supported', why: 'camera');
    try {
      // Not every phone can do both at once.
      if (c.value.isStreamingImages) await c.stopImageStream();
      return (await c.takePicture()).path;
    } on cam.CameraException catch (e) {
      Log.error('the camera stopped', e);
      throw const AppFailure('unknown', why: 'camera');
    } finally {
      await _watch();
    }
  }

  @override
  Future<void> light(bool on) async {
    try {
      await _c?.setFlashMode(on ? cam.FlashMode.torch : cam.FlashMode.off);
    } on cam.CameraException catch (e) {
      Log.error('the light did not go on', e);
      throw const AppFailure('not_supported', why: 'light');
    }
  }

  @override
  Future<void> close() async {
    final c = _c;
    _c = null;
    _wanted = false;
    await c?.dispose();
  }
}

/// A small picture of only light and dark.
class GreyPicture {
  const GreyPicture(this.w, this.h, this.bytes);

  /// Made from the light of a camera picture, whose rows are [rowBytes] long, with its longer side at most [most].
  /// [quarters] turns it to the right.
  factory GreyPicture.of(
    Uint8List from, {
    required int rowBytes,
    required int w,
    required int h,
    int quarters = 0,
    int most = 480,
  }) {
    final step = max(1, (max(w, h) / most).ceil());
    final (sw, sh) = (w ~/ step, h ~/ step);
    final on = quarters.isOdd;
    final (nw, nh) = on ? (sh, sw) : (sw, sh);
    final out = Uint8List(nw * nh);
    for (var y = 0; y < nh; y++) {
      for (var x = 0; x < nw; x++) {
        final (sx, sy) = switch (quarters % 4) {
          1 => (y, sh - 1 - x),
          2 => (sw - 1 - x, sh - 1 - y),
          3 => (sw - 1 - y, x),
          _ => (x, y),
        };
        out[y * nw + x] = from[sy * step * rowBytes + sx * step];
      }
    }
    return GreyPicture(nw, nh, out);
  }

  final int w;
  final int h;
  final Uint8List bytes;

  /// As a file that needs no packing, because it is read once and thrown away.
  Uint8List bmp() {
    const head = 14 + 40 + 256 * 4;
    final row = (w + 3) & ~3;
    final out = Uint8List(head + row * h);
    final d = ByteData.sublistView(out)
      ..setUint16(0, 0x424d)
      ..setUint32(2, out.length, Endian.little)
      ..setUint32(10, head, Endian.little)
      ..setUint32(14, 40, Endian.little)
      ..setInt32(18, w, Endian.little)
      ..setInt32(22, h, Endian.little)
      ..setUint16(26, 1, Endian.little)
      ..setUint16(28, 8, Endian.little)
      ..setUint32(34, row * h, Endian.little)
      ..setUint32(46, 256, Endian.little);
    for (var i = 0; i < 256; i++) {
      d.setUint32(54 + i * 4, i << 16 | i << 8 | i, Endian.little);
    }
    for (var y = 0; y < h; y++) {
      // The lowest row comes first.
      out.setRange(head + (h - 1 - y) * row, head + (h - 1 - y) * row + w, bytes, y * w);
    }
    return out;
  }
}
