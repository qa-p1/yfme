import 'package:material_ui/material_ui.dart';

import '../core/models.dart';

/// Gives the picture of a file, or null when it has none to show: a sound, a PDF, a video without its small picture.
abstract interface class PictureSource {
  ImageProvider? call(FileRef f);

  /// A picture that a tool just wrote, by its path.
  ImageProvider? at(String path);
}

/// Where the screens get pictures from: `Pictures.of(context)(thing.thumb()!)`. The app puts it above everything.
class Pictures extends InheritedWidget {
  const Pictures({super.key, required this.source, required super.child});

  final PictureSource source;

  static PictureSource of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Pictures>()?.source ?? const _None();

  @override
  bool updateShouldNotify(Pictures old) => old.source != source;
}

class _None implements PictureSource {
  const _None();
  @override
  ImageProvider? call(FileRef f) => null;
  @override
  ImageProvider? at(String path) => null;
}
