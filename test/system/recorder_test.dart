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
}
