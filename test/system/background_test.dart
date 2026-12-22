import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/background.dart';

import '../support/told.dart';

class FakeStaying implements Staying {
  FakeStaying({this.canStay = true, this.may = true});
  @override
  final bool canStay;
  bool may;
  final did = <String>[];
  @override
  Future<bool> stay({required bool on}) async {
    did.add('stay $on');
    return canStay && may && on;
  }

  @override
  Future<void> nowAndThen({required bool on}) async => did.add('wake $on');
}

void main() {
  late ToldCore core;
  setUp(() => core = ToldCore()..still());
  int count<T extends Command>() => core.told.whereType<T>().length;

  testWidgets('Android with the notification never pauses', (t) async {
    final s = FakeStaying();
    final life = PhoneLife(core, s, iphone: false)..start();
    await t.pump();
    expect(s.did, ['stay true', 'wake false']);
    await life.behind();
    await t.pump(const Duration(hours: 1));
    expect(count<Pause>(), 0);
    await core.run(const Setting('background', false));
    await t.pump();
    expect(s.did, ['stay true', 'wake false', 'stay false', 'wake true']);
    await life.behind();
    await t.pump(const Duration(seconds: 50));
    expect(count<Pause>(), 0);
    await life.inFront();
    await t.pump(const Duration(minutes: 5));
    expect(count<Pause>(), 0);
    expect(count<Resume>(), 0);
    await life.behind();
    await t.pump(const Duration(minutes: 2));
    expect(count<Pause>(), 1);
    await life.inFront();
    await t.pump();
    expect(count<Resume>(), 1);
    life.dispose().ignore();
  });

  testWidgets('a phone that refuses the notification is woken now and then', (t) async {
    final s = FakeStaying(may: false);
    await PhoneLife(core, s, iphone: false).start();
    await t.pump();
    expect(s.did, ['stay true', 'wake true']);
  });

  testWidgets('an iPhone pauses at once and goes on in front', (t) async {
    final s = FakeStaying(canStay: false);
    final life = PhoneLife(core, s, iphone: true)..start();
    await t.pump();
    expect(s.did, ['stay true', 'wake true']);
    life
      ..behind()
      ..behind();
    await t.pump();
    expect(count<Pause>(), 1);
    await life.inFront();
    await t.pump();
    expect(count<Resume>(), 1);
  });

  testWidgets('before there is a chat nothing runs', (t) async {
    core = ToldCore(empty: true)..still();
    final s = FakeStaying();
    await PhoneLife(core, s, iphone: false).start();
    await t.pump();
    expect(s.did, ['stay false', 'wake false']);
  });

  testWidgets('catching up waits for what comes, and no longer than it may', (t) async {
    // The story has something on its way that never arrives.
    expect(core.now.moving, isTrue);
    bool? whole;
    unawaited(catchUp(core, most: const Duration(seconds: 20)).then((x) => whole = x));
    await t.pump(const Duration(seconds: 19));
    expect(whole, isNull);
    await t.pump(const Duration(seconds: 3));
    expect(whole, isFalse);
    expect(core.told.first, isA<Resume>());
    expect(core.told.last, isA<Pause>());
  });

  test('opened meanwhile, it is not paused', () async {
    await catchUp(core, most: Duration.zero, inFront: () async => true);
    expect(count<Resume>(), 1);
    expect(count<Pause>(), 0);
    await catchUp(core, most: Duration.zero, inFront: () async => false);
    expect(count<Pause>(), 1);
  });
}
