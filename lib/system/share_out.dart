import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../core/core_api.dart';

/// The system's share sheet.
abstract interface class ShareOut {
  /// Linux has none.
  bool get can;

  /// [from] is where the button stands: an iPad opens the sheet there.
  Future<void> share({String text = '', List<String> files = const [], Rect? from});
}

final shareOutProvider = Provider<ShareOut>((ref) => const SystemShare());

class SystemShare implements ShareOut {
  const SystemShare();

  @override
  bool get can => !Platform.isLinux;

  @override
  Future<void> share({String text = '', List<String> files = const [], Rect? from}) async {
    if (!can) throw const AppFailure('not_supported', why: 'share');
    final done = await SharePlus.instance.share(
      ShareParams(
        text: text.isEmpty ? null : text,
        files: files.isEmpty ? null : [for (final f in files) XFile(f)],
        sharePositionOrigin: from,
      ),
    );
    if (done.status == ShareResultStatus.unavailable) {
      throw const AppFailure('not_supported', why: 'share');
    }
  }
}

/// Shares things with other apps: their files where they have some, their words and links where not.
Future<void> shareThings(CoreApi core, ShareOut out, Iterable<String> ids, {Rect? from}) async {
  final (texts, files) = (<String>[], <String>[]);
  for (final id in ids) {
    final copy = await core.ask(Ask('copy', {'thing': id}));
    final one = [
      if (str(copy['picture']).isNotEmpty) str(copy['picture']),
      ...listOf(copy['files'], str),
    ];
    files.addAll(one);
    if (one.isEmpty && str(copy['text']).isNotEmpty) texts.add(str(copy['text']));
  }
  if (texts.isEmpty && files.isEmpty) throw const AppFailure('not_found');
  await out.share(text: texts.join('\n\n'), files: files, from: from);
}
