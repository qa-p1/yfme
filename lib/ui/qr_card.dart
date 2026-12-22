import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:yf_kit/yf_kit.dart';

/// A code another camera can read. Always dark on white, because many cameras miss a light one on dark.
class QrCard extends StatelessWidget {
  const QrCard({
    super.key,
    required this.data,
    this.size = 270,
    this.height,
    this.radius = YfRadii.picture,
    this.label = 'Code for your other device',
  });

  /// Null while it is being made.
  final String? data;
  final double size;
  final double? height;
  final double radius;
  final String label;

  @override
  Widget build(BuildContext context) {
    final light = YfBrand.yfme.light;
    return Container(
      height: height,
      padding: const EdgeInsets.all(34),
      decoration: BoxDecoration(color: light.surface, borderRadius: BorderRadius.circular(radius)),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: size, maxHeight: size),
          child: AspectRatio(
            aspectRatio: 1,
            child: data == null
                ? Center(child: CircularProgressIndicator(color: light.accent))
                : QrImageView(
                    data: data!,
                    padding: EdgeInsets.zero,
                    semanticsLabel: label,
                    eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: light.ink),
                    dataModuleStyle: QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: light.ink,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
