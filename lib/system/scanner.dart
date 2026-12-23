import 'dart:async';
import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/log.dart';

/// Why the camera shows nothing.
enum ScanProblem {
  /// The person, or a rule of their system, said no.
  refused,

  /// There is no camera, or another app holds it.
  missing,
}

/// A camera that reads codes.
abstract interface class CodeScanner {
  /// False on Windows and Linux: there the code is shown or typed.
  bool get can;

  /// The camera's picture. [onCode] gives what a code says, the same one only once in a row. With [any] it reads every sort of
  /// code, also those on packets.
  Widget view({
    required ValueChanged<String> onCode,
    required ValueChanged<ScanProblem> onProblem,
    bool any = false,
  });

  /// Where the person can allow the camera again.
  Future<void> openSettings();
}

final scannerProvider = Provider<CodeScanner>((ref) => const SystemScanner());

/// Android, iOS and macOS.
class SystemScanner implements CodeScanner {
  const SystemScanner();

  @override
  bool get can => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  Widget view({
    required ValueChanged<String> onCode,
    required ValueChanged<ScanProblem> onProblem,
    bool any = false,
  }) => _Camera(onCode: onCode, onProblem: onProblem, any: any);

  @override
  Future<void> openSettings() => AppSettings.openAppSettings();
}

class _Camera extends StatefulWidget {
  const _Camera({required this.onCode, required this.onProblem, required this.any});
  final ValueChanged<String> onCode;
  final ValueChanged<ScanProblem> onProblem;
  final bool any;

  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  late final _camera = MobileScannerController(
    formats: [widget.any ? BarcodeFormat.all : BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _camera.addListener(_look);
  }

  void _look() {
    final e = _camera.value.error;
    const real = {
      MobileScannerErrorCode.permissionDenied,
      MobileScannerErrorCode.unsupported,
      MobileScannerErrorCode.genericError,
    };
    // The others only say that the camera is still starting.
    if (_told || !real.contains(e?.errorCode)) return;
    _told = true;
    Log.warn('scanner: ${e!.errorCode.name}');
    final refused = e.errorCode == MobileScannerErrorCode.permissionDenied;
    // The widget may be building right now.
    scheduleMicrotask(() {
      if (mounted) widget.onProblem(refused ? ScanProblem.refused : ScanProblem.missing);
    });
  }

  @override
  void dispose() {
    _camera
      ..removeListener(_look)
      ..dispose().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: _camera,
    onDetect: (found) {
      final text = found.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
      if (text != null) widget.onCode(text);
    },
    errorBuilder: (_, _) => const SizedBox.shrink(),
    placeholderBuilder: (_) => const SizedBox.shrink(),
  );
}
