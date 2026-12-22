import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import 'phone_extras.dart';

/// What the clipboard holds: text, or files and pictures.
class Pasted {
  const Pasted({this.text = '', this.files = const []});
  final String text;
  final List<DropFile> files;
  bool get isEmpty => text.trim().isEmpty && files.isEmpty;
}

/// This device's clipboard, for pasting into the chat and copying out of it.
abstract interface class PasteBoard {
  Future<Pasted> read();

  /// Puts what `CopyThing` gave on the clipboard. False when this device cannot take it.
  Future<bool> put(Map<String, Object?> copied);
}

final pasteProvider = Provider<PasteBoard>(
  (ref) => SystemPaste(ref.watch(coreProvider), phone: ref.watch(phoneExtrasProvider)),
);

/// Text comes from Flutter. On computers the core watches the clipboard, so pictures and files come from the copy it just
/// took. On phones all of it goes through Kotlin and Swift, which know what yfme put there itself.
class SystemPaste implements PasteBoard {
  const SystemPaste(this.core, {this.phone});
  final CoreApi core;
  final PhoneExtras? phone;

  @override
  Future<Pasted> read() async {
    if (phone case final PhoneChannel p when p.can) {
      final got = await p.read();
      final files = [
        if (str(got?['picture']).isNotEmpty) str(got?['picture']),
        ...listOf(got?['files'], str),
      ];
      if (files.isNotEmpty) {
        // They were copied for yfme alone.
        return Pasted(files: [for (final f in files) DropFile(path: f, take: true)]);
      }
      if (str(got?['text']).isNotEmpty) return Pasted(text: str(got?['text']));
    }
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final clip = core.now.clip;
    if (core.now.me.computer &&
        clip != null &&
        clip.by == core.now.me.id &&
        const {'picture', 'files'}.contains(clip.clip)) {
      final copy = await core.ask(Ask('copy', {'thing': clip.thing}));
      final files = [
        if (str(copy['picture']).isNotEmpty) str(copy['picture']),
        ...listOf(copy['files'], str),
      ];
      // File managers give the names of the files as text too. Any other text was copied later.
      final names = files.map((f) => f.split(RegExp(r'[/\\]')).last);
      if (files.isNotEmpty && (text.trim().isEmpty || names.any(text.contains))) {
        return Pasted(files: [for (final f in files) DropFile(path: f)]);
      }
    }
    return Pasted(text: text);
  }

  @override
  Future<bool> put(Map<String, Object?> copied) async {
    if (phone case final p? when p.can && await p.put(copied)) return true;
    final text = str(copied['text']);
    if (text.isEmpty) return false;
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }
}
