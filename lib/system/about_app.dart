import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/log.dart';

/// Which yfme this is: `1.0.0`.
final versionProvider = FutureProvider<String>((ref) async {
  final i = await PackageInfo.fromPlatform();
  return i.version;
});

/// What somebody else made, and under which licence.
@immutable
class Licence {
  const Licence(this.names, this.text);

  /// The packages this text is for.
  final List<String> names;
  final String text;
}

/// Where the licences of everything that is no Dart package stand. `tool/licences.py` writes it.
const licencesAsset = 'assets/about/licences.txt';

/// Every licence: first what is not from Dart (models, ffmpeg, Rust), then what Flutter collected.
final licencesProvider = FutureProvider<List<Licence>>((ref) async {
  final out = <Licence>[];
  try {
    out.addAll(readLicences(await rootBundle.loadString(licencesAsset)));
  } on Object catch (e) {
    Log.error('about: the list of licences is not in the app', e);
  }
  // The same text once, with all it is for.
  final dart = <String, List<String>>{};
  await for (final e in LicenseRegistry.licenses) {
    final text = e.paragraphs.map((p) => '${'  ' * (p.indent > 0 ? p.indent : 0)}${p.text}');
    dart.putIfAbsent(text.join('\n\n'), () => []).addAll(e.packages);
  }
  out.addAll([for (final MapEntry(key: text, value: names) in dart.entries) Licence(names, text)]);
  return out;
});

/// `== name, name`, then the text up to the next such line.
List<Licence> readLicences(String all) {
  final out = <Licence>[];
  List<String>? names;
  final text = <String>[];
  void done() {
    if (names != null) out.add(Licence(names, text.join('\n').trim()));
    text.clear();
  }

  for (final line in all.split('\n')) {
    if (line.startsWith('== ')) {
      done();
      names = line.substring(3).split(', ');
    } else {
      text.add(line);
    }
  }
  done();
  return out;
}
