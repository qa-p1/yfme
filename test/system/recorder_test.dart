import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/recorder.dart';

void main() {
  final messages = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => messages.setMockMethodCallHandler(HoldsMicrophone.channel, null));

  test('Android is told while yfme records, and other systems are not', () async {
    final told = <String>[];
    messages.setMockMethodCallHandler(HoldsMicrophone.channel, (c) async {
      told.add(c.method);
      return null;
    });
    await HoldsMicrophone(android: false)(on: true);
    expect(told, isEmpty);
    final hold = HoldsMicrophone(android: true);
    await hold(on: true);
    await hold(on: false);
    expect(told, ['on', 'off']);
  });

  test('a phone that cannot do it records anyway', () async {
    await HoldsMicrophone(android: true)(on: true);
    messages.setMockMethodCallHandler(
      HoldsMicrophone.channel,
      (_) async => throw PlatformException(code: 'no'),
    );
    await HoldsMicrophone(android: true)(on: true);
  });

  group('a recording is whole', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('yfme'));
    tearDown(() => dir.deleteSync(recursive: true));
    List<int> le(int n) => Uint8List(4)..buffer.asByteData().setUint32(0, n, Endian.little);
    List<int> be(int n) => Uint8List(4)..buffer.asByteData().setUint32(0, n);

    /// As an iPhone writes it: with room before the sound.
    List<int> wav({required int says, required int all}) => [
      ...'RIFF'.codeUnits, ...le(says == 0 ? 0 : 4 + 24 + 108 + 8 + says), ...'WAVE'.codeUnits, //
      ...'fmt '.codeUnits, ...le(16), ...List.filled(16, 1),
      ...'FLLR'.codeUnits, ...le(100), ...List.filled(100, 0),
      ...'data'.codeUnits, ...le(says), ...List.filled(all, 7),
    ];
    List<int> box(String name, int n) => [...be(n + 8), ...name.codeUnits, ...List.filled(n, 0)];
    bool whole(List<int> bytes) => isWritten(File('${dir.path}/a')..writeAsBytesSync(bytes));

    test('when its end is in the file', () {
      expect(whole(wav(says: 640, all: 640)), isTrue);
      expect(whole(wav(says: 0, all: 640)), isFalse);
      expect(whole(wav(says: 640, all: 600)), isFalse);
      expect(whole([...box('ftyp', 20), ...box('mdat', 300), ...box('moov', 90)]), isTrue);
      expect(whole([...box('ftyp', 20), ...box('mdat', 300)]), isFalse);
      expect(
        whole([...box('ftyp', 20), ...be(0), ...'mdat'.codeUnits, ...List.filled(300, 0)]),
        isFalse,
      );
      expect(whole(const []), isFalse);
      expect(isWritten(File('${dir.path}/none')), isFalse);
    });

    test('and it is waited for, but not for ever', () async {
      final f = File('${dir.path}/b.wav')..writeAsBytesSync(wav(says: 0, all: 640));
      Future<void>.delayed(
        const Duration(milliseconds: 150),
        () => f.writeAsBytesSync(wav(says: 640, all: 640)),
      ).ignore();
      await written(f);
      expect(isWritten(f), isTrue);
      final never = Stopwatch()..start();
      await written(File('${dir.path}/none'), most: const Duration(milliseconds: 100));
      expect(never.elapsedMilliseconds, inInclusiveRange(90, 1500));
    });
  });
}
