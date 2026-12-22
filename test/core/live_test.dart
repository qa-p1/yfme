import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/core/live.dart';

import '../support/pump.dart';

/// Counts what is read, and fails when told to.
class _Counted extends FakeCore {
  _Counted() : super.of(Story.full());
  int pages = 0;
  AppFailure? failing;

  @override
  Future<Page> things(Query q, {String? before, int limit = 60}) {
    pages++;
    return failing == null ? super.things(q, before: before, limit: limit) : Future.error(failing!);
  }
}

Future<void> _rest() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  late _Counted core;
  late ProviderContainer box;

  setUp(() {
    core = _Counted()..still();
    box = ProviderContainer(
      overrides: [coreProvider.overrideWithValue(core)],
      retry: (_, _) => null,
    );
  });
  tearDown(() async {
    box.dispose();
    await core.dispose();
    Clock.reset();
  });

  test('a thing is read again when it changes, and is null when it is gone', () async {
    final seen = <Thing?>[];
    box.listen(thingProvider('pasta'), (_, v) => seen.add(v.value));
    await _rest();
    expect(seen.last!.id, 'pasta');
    await core.run(const SetField('pasta', 'title', 'Noodles'));
    await _rest();
    expect(seen.last!.title, 'Noodles');
    final before = seen.length;
    await core.run(const SetField('tinyhouse', 'title', 'Small house'));
    await _rest();
    expect(seen, hasLength(before));
    box.listen(thingProvider('nobody'), (_, v) => seen.add(v.value), fireImmediately: true);
    await _rest();
    expect(seen.last, isNull);
  });

  test('a hidden thing is null while yfme is locked', () async {
    final sub = box.listen(thingProvider('passport'), (_, _) {});
    await _rest();
    expect(sub.read().hasError, isFalse);
    expect(sub.read().value, isNull);
  });

  test('an answer follows the changes', () async {
    final sub = box.listen(askProvider(const Ask('collections')), (_, _) {});
    await _rest();
    final n = (sub.read().value!['collections']! as List).length;
    await core.run(const SaveCollection({'name': 'Films'}));
    await _rest();
    expect((sub.read().value!['collections']! as List), hasLength(n + 1));
  });

  test('a list grows page by page to its end, each thing once', () async {
    const q = Query(kinds: {'photo'});
    final sub = box.listen(pageProvider(q), (_, _) {});
    expect(sub.read().ready, isFalse);
    expect(sub.read().isEmpty, isFalse);
    await _rest();
    expect(sub.read().things, hasLength(PageOf.size));
    final list = box.read(pageProvider(q).notifier);
    // Scrolling asks many times for the same page.
    await Future.wait([for (var i = 0; i < 5; i++) list.more()]);
    expect(sub.read().things, hasLength(2 * PageOf.size));
    for (var i = 0; i < 100 && !sub.read().end; i++) {
      await list.more();
    }
    expect(sub.read().end, isTrue);
    final ids = [for (final t in sub.read().things) t.id];
    expect(ids.toSet(), hasLength(ids.length));
    final n = core.pages;
    await list.more();
    expect(core.pages, n);
  });

  test('a new thing comes in at the top, and what was read stays', () async {
    final sub = box.listen(pageProvider(const Query()), (_, _) {});
    await _rest();
    await box.read(pageProvider(const Query()).notifier).more();
    final before = [for (final t in sub.read().things) t.id];
    final id = await core.drop(const Drop(text: 'Buy milk'));
    await _rest();
    final after = [for (final t in sub.read().things) t.id];
    expect(after.first, id);
    expect(after.skip(1), before.take(after.length - 1));
    expect(after, hasLength(before.length));
  });

  test('a list says what is wrong, keeps what it has, and recovers', () async {
    final sub = box.listen(pageProvider(const Query()), (_, _) {});
    await _rest();
    core.failing = const AppFailure('unknown');
    final list = box.read(pageProvider(const Query()).notifier);
    await list.more();
    expect(sub.read().problem, const AppFailure('unknown'));
    expect(sub.read().things, hasLength(PageOf.size));
    core.failing = null;
    await list.more();
    expect(sub.read().problem, isNull);
    expect(sub.read().things, hasLength(2 * PageOf.size));
    // When yfme locks, hidden things leave the screen at once.
    core.failing = const AppFailure('locked');
    await list.again();
    expect(sub.read().things, isEmpty);
  });

  testWidgets('a failure shows itself with the button that helps', (t) async {
    late WidgetRef ref;
    await pumpScreen(
      t,
      Scaffold(
        body: Consumer(
          builder: (_, r, _) {
            ref = r;
            return Text(r.now((s) => '${s.counts.things}'));
          },
        ),
      ),
    );
    expect(find.text('4218'), findsOneWidget);
    Map<String, Object?>? answer = {};
    unawaited(ref.run(const Hide(['pasta'])).then((v) => answer = v));
    await settle(t);
    expect(answer, isNull);
    expect(find.text('It is locked. Unlock it first.'), findsOneWidget);
    await t.tap(find.text('Unlock'));
    await settle(t);
    expect(find.text('/hidden'), findsOneWidget);
  });
}
