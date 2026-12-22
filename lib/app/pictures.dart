import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/core_api.dart';
import '../core/fake/pictures.dart';
import '../ui/pictures.dart';

/// Pictures from the core's own address under 127.0.0.1, or drawn ones for the story.
class CorePictures implements PictureSource {
  const CorePictures(this.core);
  final CoreApi core;

  @override
  ImageProvider? call(FileRef f) {
    if (f.root.isEmpty || f.mime.isNotEmpty && !f.mime.startsWith('image/')) return null;
    final at = core.file(f.root, f.name);
    return at.scheme == 'fake' ? FakePicture.of(at) : NetworkImage('$at');
  }

  @override
  ImageProvider? at(String path) =>
      path.startsWith('fake:') ? FakePicture.of(Uri.parse(path)) : FileImage(File(path));

  @override
  bool operator ==(Object other) => other is CorePictures && other.core == core;
  @override
  int get hashCode => core.hashCode;
}
