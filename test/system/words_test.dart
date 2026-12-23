import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/pdf_book.dart';
import 'package:yfme/system/words_asked.dart';
import 'package:yfme/system/words_reader.dart';

import '../saver/support.dart';

/// A core with pictures that wait.
class _Core extends FakeCore {
  final waiting = <Map<String, Object?>>[];
  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    if (a.name != 'to_read') return super.ask(a);
    return waiting.firstOrNull ?? const {};
  }

  @override
  Future<Map<String, Object?>> run(Command c) {
    if (c is ReadLines) waiting.removeWhere((w) => w['thing'] == c.thing);
    return super.run(c);
  }
}

class _Reader implements WordsReader {
  @override
  bool has = true;
  final asked = <String>[];
  int broken = 0;
  int now = 0;
  @override
  Future<List<WordsLine>> read(String path) async {
    expect(++now, 1, reason: 'one at a time');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    now--;
    asked.add(path);
    if (broken > 0) {
      broken--;
      throw PlatformException(code: 'busy');
    }
    if (path.endsWith('.png')) expect(File(path).existsSync(), true);
    return [
      (text: 'Привет ${asked.length}', box: [0.1, 0.2, 0.3, 0.05]),
    ];
  }
}

class _Book implements PdfBook {
  bool closed = false;
  @override
  int get pages => 2;
  @override
  double shape(int page) => 1;
  @override
  Widget view(int page) => throw UnimplementedError();
  @override
  Future<List<int>> picture(int page, {int width = 1654}) async => jpeg;
  @override
  void close() => closed = true;
}

void main() {
  WordsAsked start(
    _Core core,
    _Reader reader, {
    Future<PdfBook> Function(Uri)? open,
    bool Function()? quiet,
  }) {
    final w = WordsAsked(
      core,
      reader,
      folder: folderFor().path,
      open: open ?? (_) => throw UnimplementedError(),
      quiet: quiet,
      pause: Duration.zero,
    )..start();
    addTearDown(w.dispose);
    return w;
  }

  test('what waits is read one after the other, also from before the start', () async {
    final (core, reader) = (_Core(), _Reader());
    core.waiting.addAll([
      {'thing': 'a', 'path': '/a.heic', 'pdf': false},
      {'thing': 'b', 'path': '/b.jpg', 'pdf': false},
    ]);
    start(core, reader);
    await until(() => core.ran.length == 2);
    final first = core.ran.first as ReadLines;
    expect((first.thing, first.lines.single['text']), ('a', 'Привет 1'));
    expect(first.lines.single['box'], [0.1, 0.2, 0.3, 0.05]);

    core.waiting.add({'thing': 'c', 'path': '/c.jpg', 'pdf': false});
    core.add(const WordsWanted());
    await until(() => core.ran.length == 3);
    expect(reader.asked, ['/a.heic', '/b.jpg', '/c.jpg']);
  });

  test('a scan is read page by page, and each page stands below the one before', () async {
    final (core, reader, book) = (_Core(), _Reader(), _Book());
    core.waiting.add({'thing': 'a', 'path': '/a.pdf', 'pdf': true});
    start(core, reader, open: (_) async => book);
    await until(() => core.ran.isNotEmpty);
    final lines = (core.ran.single as ReadLines).lines;
    expect(
      [for (final l in lines) (l['box']! as List)[1]],
      [closeTo(0.2, 1e-9), closeTo(1.2, 1e-9)],
    );
    expect(book.closed, true);
    expect(File(reader.asked.first).existsSync(), false, reason: 'nothing stays');
  });

  test('a reader that fails is asked once more, and then left alone', () async {
    final (core, reader) = (_Core(), _Reader()..broken = 2);
    core.waiting.add({'thing': 'a', 'path': '/a.jpg', 'pdf': false});
    start(core, reader);
    await until(() => reader.asked.length == 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(core.ran, isEmpty);
    core.add(const WordsWanted());
    await until(() => core.ran.isNotEmpty);
    expect((core.ran.single as ReadLines).lines, isEmpty);
  });

  test('a system without a reader is not asked, and a phone in a pocket waits', () async {
    final (core, reader) = (_Core(), _Reader()..has = false);
    core.waiting.add({'thing': 'a', 'path': '/a.jpg', 'pdf': false});
    start(core, reader);
    core.add(const WordsWanted());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reader.asked, isEmpty);

    reader.has = true;
    var pocket = true;
    start(core, reader, quiet: () => pocket);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reader.asked, isEmpty);
    pocket = false;
    core.add(const WordsWanted());
    await until(() => core.ran.isNotEmpty);
  });

  test('what the system says, in the shape that the core wants', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final said = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MethodCall? asked;
    said.setMockMethodCallHandler(SystemWords.channel, (c) async {
      asked = c;
      return [
        {
          'text': ' 東 京 駅 9 時 ',
          'box': [-0.01, 0.98, 0.5, 0.1],
        },
        {
          'text': ' ',
          'box': [0, 0, 1, 1],
        },
        {'text': 'no place'},
      ];
    });
    addTearDown(() => said.setMockMethodCallHandler(SystemWords.channel, null));
    final got = await const SystemWords().read('/a.jpg');
    expect(asked!.method, 'read');
    expect(asked!.arguments, {'path': '/a.jpg'});
    expect(got.single.text, '東京駅 9 時');
    expect(got.single.box[0], 0);
    expect(got.single.box[3], closeTo(0.02, 1e-9));
  });
}
