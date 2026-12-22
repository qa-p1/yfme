import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where finished files go on each platform.
///  - Android: the shared Download/yfdm folder (visible in Files and galleries)
///  - iOS: the app's Documents (visible in the Files app under yfdm)
///  - Desktop: ~/Downloads/yfdm
Future<String> defaultDownloadDir() async {
  if (Platform.isAndroid) {
    for (final candidate in [
      '/storage/emulated/0/Download/yfdm',
      '/sdcard/Download/yfdm',
    ]) {
      try {
        final d = Directory(candidate);
        d.createSync(recursive: true);
        final probe = File(p.join(d.path, '.yfdm-write-test'));
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        return d.path;
      } catch (_) {}
    }
    final ext = await getExternalStorageDirectory();
    final d = Directory(
      p.join(
        (ext ?? await getApplicationDocumentsDirectory()).path,
        'Download',
      ),
    )..createSync(recursive: true);
    return d.path;
  }
  if (Platform.isIOS) {
    return (await getApplicationDocumentsDirectory()).path;
  }
  final dl = await getDownloadsDirectory();
  final home =
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '.';
  final d = Directory(p.join(dl?.path ?? p.join(home, 'Downloads'), 'yfdm'))
    ..createSync(recursive: true);
  return d.path;
}
