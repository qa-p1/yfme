import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One line of a picture, and where it stands: x, y, width and height as parts of the picture, from the top left.
typedef WordsLine = ({String text, List<double> box});

/// The system's own reader of words in pictures. It knows more alphabets than the one in the core.
abstract interface class WordsReader {
  /// iOS, macOS and Windows have one.
  bool get has;

  /// The lines on the picture, top to bottom. Nothing when there are none. Throws when it could not look.
  Future<List<WordsLine>> read(String path);
}

final wordsReaderProvider = Provider<WordsReader>((_) => const SystemWords());

/// Vision on iOS and macOS (`Words.swift`), `Windows.Media.Ocr` on Windows (`words_channel.cpp`).
class SystemWords implements WordsReader {
  const SystemWords();

  static const channel = MethodChannel('yfme/words');

  /// Windows puts a space after each Chinese or Japanese sign, where nobody writes one.
  static final _between = RegExp(
    r'(?<=[\u3040-\u30ff\u3400-\u9fff\uff00-\uffef]) (?=[\u3040-\u30ff\u3400-\u9fff\uff00-\uffef])',
  );

  @override
  bool get has => Platform.isIOS || Platform.isMacOS || Platform.isWindows;

  @override
  Future<List<WordsLine>> read(String path) async {
    final got = await channel.invokeListMethod<Object?>('read', {'path': path}) ?? const [];
    return [
      for (final l in got)
        if (l
            case {
              'text': final String text,
              'box': [final num x, final num y, final num w, final num h],
            }
            when text.trim().isNotEmpty)
          (text: text.trim().replaceAll(_between, ''), box: _on(x, y, w, h)),
    ];
  }

  /// Letters at the edge may be said to stand a little outside.
  static List<double> _on(num x, num y, num w, num h) {
    final (left, top) = (x.clamp(0.0, 1.0).toDouble(), y.clamp(0.0, 1.0).toDouble());
    return [left, top, w.clamp(0.0, 1.0 - left).toDouble(), h.clamp(0.0, 1.0 - top).toDouble()];
  }
}
