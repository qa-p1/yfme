import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import '../saver/ffmpeg.dart';
import 'passing.dart';

/// Photos of an iPhone are HEIC, which the core cannot read. This makes one of the same size that it can, with what the
/// system has: iOS, macOS and Android from 9 on read it, elsewhere the ffmpeg beside the app does.
///
/// Null for a picture that the core reads itself. Throws `not_supported` when nobody here can.
final plainPictureProvider = Provider<Future<String?> Function(Uri from, FileRef f)>(
  (ref) => PlainPicture(ref.watch(passingProvider)).call,
);

class PlainPicture {
  const PlainPicture(this.passing, {this.ffmpeg = findFfmpeg});
  final Passing passing;
  final String? Function() ffmpeg;

  static bool needs(FileRef f) =>
      const {'image/heic', 'image/heif', 'image/avif'}.contains(f.mime) ||
      const {'.heic', '.heif', '.avif'}.contains(path.extension(f.name).toLowerCase());

  Future<String?> call(Uri from, FileRef f) async {
    if (!needs(f)) return null;
    final bytes = Uint8List.fromList(await passing.read(from));
    final name = path.basenameWithoutExtension(f.name);
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return await passing.write(png!.buffer.asUint8List(), '$name.png');
    } on Exception catch (e) {
      Log.info('the system does not read this picture: ${e.runtimeType}');
    }
    final made = await _ffmpeg(await passing.write(bytes, 'photo.heic'), bytes.length);
    if (made == null) throw const AppFailure('not_supported', why: 'picture');
    return made;
  }

  Future<String?> _ffmpeg(String from, int size) async {
    final program = ffmpeg();
    if (program == null) return null;
    final to = path.setExtension(from, '.plain.jpg');
    final got = await Process.run(program, [
      '-v', 'error', '-nostdin', '-protocol_whitelist', 'file', '-i', 'file:$from', //
      '-frames:v', '1', '-q:v', '2', '-f', 'image2', '-update', '1', '-y', 'file:$to',
    ]).timeout(const Duration(seconds: 60));
    final made = File(to);
    if (got.exitCode != 0 || !made.existsSync()) return null;
    final buffer = await ui.ImmutableBuffer.fromUint8List(await made.readAsBytes());
    final about = await ui.ImageDescriptor.encoded(buffer);
    final (w, h) = (about.width, about.height);
    about.dispose();
    buffer.dispose();
    // A HEIC is put together out of tiles of this size. One of them is not the photo.
    return w <= 512 && h <= 512 && size > 300 << 10 ? null : to;
  }
}
