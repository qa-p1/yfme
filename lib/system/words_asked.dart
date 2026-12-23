import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import 'pdf_book.dart';
import 'words_reader.dart';

/// Hands the pictures that the core has read to the system's own reader as well, one after the other. The core says which,
/// so each comes once, never a hidden one, and none while something plays; it keeps the longer result.
class WordsAsked {
  WordsAsked(
    this.core,
    this.reader, {
    required this.folder,
    this.open = PdfrxBook.open,
    this.quiet,
    this.pause = const Duration(milliseconds: 300),
  });

  final CoreApi core;
  final WordsReader reader;

  /// The pages of a PDF lie here while they are read.
  final String folder;
  final Future<PdfBook> Function(Uri at) open;

  /// An iPhone that lies in a pocket may not use its reader. It goes on when the core says so again.
  final bool Function()? quiet;

  /// The rest of the device goes first.
  final Duration pause;

  /// As many pages as the core reads itself.
  static const _pages = 40;

  StreamSubscription<CoreEvent>? _sub;
  Future<void>? _going;
  final _failed = <String>{};

  void start() {
    if (_sub != null || !reader.has) return;
    _sub = core.events.listen((e) {
      if (e is WordsWanted) _go();
    });
    // The core may have asked before anybody listened.
    _go();
  }

  void _go() => _going ??= _all().whenComplete(() => _going = null);

  Future<void> _all() async {
    try {
      while (_sub != null && !(quiet?.call() ?? false)) {
        final next = await core.ask(const Ask('to_read'));
        final thing = str(next['thing']);
        if (thing.isEmpty) return;
        final List<WordsLine> lines;
        try {
          final at = str(next['path']);
          lines = yes(next['pdf']) ? await _book(at) : await reader.read(at);
        } on Object catch (e) {
          Log.warn('words: the reader of the system did not look: ${e.runtimeType}');
          // It is tried once more when the core asks again. Then it is as if there were no words.
          if (_failed.add(thing)) return;
          await _tell(thing, const []);
          continue;
        }
        if (_sub == null) return;
        await _tell(thing, lines);
        await Future<void>.delayed(pause);
      }
    } on Object catch (e) {
      Log.error('words: the reader of the system', e);
    }
  }

  Future<void> _tell(String thing, List<WordsLine> lines) async {
    await core.run(
      ReadLines(thing, [
        for (final l in lines) {'text': l.text, 'box': l.box},
      ]),
    );
  }

  /// Page after page, each below the one before.
  Future<List<WordsLine>> _book(String at) async {
    final book = await open(Uri.file(at));
    final page = File(path.join(folder, 'page.png'));
    try {
      await Directory(folder).create(recursive: true);
      final all = <WordsLine>[];
      for (var n = 1; n <= book.pages && n <= _pages && _sub != null; n++) {
        await page.writeAsBytes(await book.picture(n), flush: true);
        for (final l in await reader.read(page.path)) {
          final [x, y, w, h] = l.box;
          all.add((text: l.text, box: [x, y + n - 1, w, h]));
        }
      }
      return all;
    } finally {
      book.close();
      if (page.existsSync()) await page.delete();
    }
  }

  Future<void> dispose() async {
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
    await _going;
  }
}
