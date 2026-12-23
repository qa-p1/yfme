import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/kinds.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/find/tiles.dart';
import 'package:yfme/system/drag_out.dart';

import '../support/pump.dart';
import '../support/told.dart';

/// Notes what is dragged, in place of the system.
class Hand implements DragsOut {
  final took = <(List<String>, String?)>[];
  bool works = true;

  @override
  final ValueNotifier<bool> now = ValueNotifier(false);

  @override
  bool finger = false;

  @override
  Future<bool> start(List<String> paths, {String? text}) async {
    took.add((paths, text));
    return works;
  }
}

/// What is elsewhere takes its time to come.
class Slow extends ToldCore {
  Slow() : super(on: 'pc');
  final wanted = <Get>[];

  void bring() => story.parts[wanted.single.thing]![now.me.id] = 1;

  @override
  Future<Map<String, Object?>> run(Command c) async {
    if (c is! Get) return super.run(c);
    wanted.add(c);
    return const {};
  }
}

void main() {
  late Slow core;
  late Hand hand;
  setUp(() {
    core = Slow()..still();
    hand = Hand();
  });

  /// As the core tells them: whether they are here is not in the story itself.
  Future<List<Thing>> things(bool Function(Thing) which) async => [
    for (final MapEntry(key: id, value: x) in [...core.story.things.entries])
      if (x.f['hidden'] == null)
        if (await core.thing(id) case final t? when which(t)) t,
  ];
  Future<Thing> thing(WidgetTester t, bool Function(Thing) which) async =>
      (await things(which)).first;

  Future<void> show(WidgetTester t, Widget child) => pumpScreen(
    t,
    Scaffold(
      body: Center(child: SizedBox(width: 400, height: 500, child: child)),
    ),
    core: core,
    size: const Size(1000, 800),
    overrides: [dragOutProvider.overrideWithValue(hand)],
  );

  Future<TestGesture> pull(
    WidgetTester t,
    Finder what, {
    double far = 40,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final g = await t.startGesture(t.getCenter(what), kind: kind);
    await g.moveBy(Offset(far / 2, 0));
    await g.moveBy(Offset(far / 2, 0));
    await t.pump();
    return g;
  }

  bool here(Thing x, bool Function(Thing) also) => x.isHere && x.mains.isNotEmpty && also(x);

  testWidgets('a photo of the chat goes out as its file', (t) async {
    final photo = await thing(t, (x) => here(x, (x) => x.kind == 'photo' && x.mains.length == 1));
    await show(t, SingleChildScrollView(child: ChatThing(photo, short: true)));
    final g = await pull(t, find.byType(ChatThing));
    final (paths, text) = hand.took.single;
    expect(paths.single, contains(photo.main!.root));
    expect(text, isNull);
    await g.up();
    await settle(t);
    expect(find.text('/thing/${photo.id}'), findsNothing, reason: 'dragging it does not open it');
  });

  testWidgets('a click that shakes a little still opens it, and a finger scrolls', (t) async {
    final photo = await thing(t, (x) => here(x, (x) => x.kind == 'photo'));
    await show(t, PictureTile(photo));
    final finger = await pull(t, find.byType(PictureTile), kind: PointerDeviceKind.touch);
    await finger.up();
    await settle(t);
    expect(hand.took, isEmpty);
    final g = await pull(t, find.byType(PictureTile), far: 4);
    await g.up();
    await settle(t);
    expect(hand.took, isEmpty);
    expect(find.text('/thing/${photo.id}'), findsOneWidget);
  });

  testWidgets('a link goes out as its address', (t) async {
    final link = await thing(t, (x) => x.kind == 'link' && x.isHere && x.link!.url.isNotEmpty);
    await show(t, ThingRow(link, detail: ''));
    final g = await pull(t, find.byType(ThingRow));
    expect(hand.took.single.$1, isEmpty);
    expect(hand.took.single.$2, isNotEmpty);
    await g.up();
    await settle(t);
  });

  testWidgets('several go together, each with its files', (t) async {
    final two = (await things((x) => here(x, (x) => x.kind == 'photo'))).take(2).toList();
    await show(
      t,
      DragOut(
        things: () => [for (final x in two) x.id],
        child: const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    final g = await pull(t, find.byType(DragOut));
    expect(hand.took.single.$1, hasLength(two.fold<int>(0, (n, x) => n + x.mains.length)));
    await g.up();
    await settle(t);
  });

  testWidgets('one that is elsewhere is fetched first, and goes out when it came in time', (
    t,
  ) async {
    core.story.parts['contract'] = {core.now.me.id: 0};
    final far = await thing(t, (x) => x.id == 'contract');
    await show(t, ThingRow(far, detail: ''));
    final g = await pull(t, find.byType(ThingRow));
    expect(hand.took, isEmpty);
    expect(find.textContaining('comes here first'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(hand.took, isEmpty);
    core.bring();
    await settle(t);
    expect(hand.took.single.$1, isNotEmpty);
    await g.up();
    await settle(t);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('let go before it came: it comes, and nothing is dragged', (t) async {
    core.story.parts['contract'] = {core.now.me.id: 0};
    final far = await thing(t, (x) => x.id == 'contract');
    await show(t, ThingRow(far, detail: ''));
    final g = await pull(t, find.byType(ThingRow));
    await g.up();
    core.bring();
    await t.pump(const Duration(seconds: 1));
    expect(core.wanted, hasLength(1));
    expect(hand.took, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  group('on a tablet', () {
    Future<Thing> shown(WidgetTester t) async {
      final photo = await thing(t, (x) => here(x, (x) => x.kind == 'photo' && x.mains.length == 1));
      await show(t, SingleChildScrollView(child: ChatThing(photo, short: true)));
      return photo;
    }

    testWidgets('a finger holds it, and then takes it along', (t) async {
      hand.finger = true;
      final photo = await shown(t);
      final g = await t.startGesture(t.getCenter(find.byType(ChatThing)));
      await t.pump(const Duration(milliseconds: 600));
      expect(hand.took, isEmpty);
      await g.moveBy(const Offset(30, 0));
      await settle(t);
      expect(hand.took.single.$1.single, contains(photo.main!.root));
      await g.up();
      await settle(t);
      expect(find.text('/hold/${photo.id}'), findsNothing, reason: 'it was taken along');
    });

    testWidgets('a finger that only holds it opens what can be done with it', (t) async {
      hand.finger = true;
      final photo = await shown(t);
      final g = await t.startGesture(t.getCenter(find.byType(ChatThing)));
      await t.pump(const Duration(milliseconds: 600));
      await g.up();
      await settle(t);
      expect(find.text('/hold/${photo.id}'), findsOneWidget);
      expect(hand.took, isEmpty);
    });

    testWidgets('a finger that moves at once scrolls', (t) async {
      hand.finger = true;
      await shown(t);
      final g = await t.startGesture(t.getCenter(find.byType(ChatThing)));
      await g.moveBy(const Offset(0, 40));
      await t.pump(const Duration(milliseconds: 700));
      await g.moveBy(const Offset(0, 40));
      await t.pump();
      expect(hand.took, isEmpty);
      await g.up();
    });

    testWidgets('an iPad is told what lies under the finger, and holding stays holding', (t) async {
      final told = <MethodCall>[];
      final messages = t.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(dragChannel, (c) async {
          told.add(c);
          return null;
        });
      addTearDown(() => messages.setMockMethodCallHandler(dragChannel, null));
      final photo = await thing(t, (x) => here(x, (x) => x.kind == 'photo' && x.mains.length == 1));
      await pumpScreen(
        t,
        Scaffold(
          body: Center(
            child: SizedBox(width: 400, height: 500, child: ChatThing(photo, short: true)),
          ),
        ),
        core: core,
        size: const Size(1000, 800),
        overrides: [
          dragOutProvider.overrideWithValue(null),
          liftProvider.overrideWithValue(Lift()),
        ],
      );
      final g = await t.startGesture(t.getCenter(find.byType(ChatThing)));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      final about = told.single.arguments as Map;
      expect(told.single.method, 'ready');
      expect((about['files'] as List).single, contains(photo.main!.root));
      expect(about['w'], greaterThan(100));
      // iPadOS lifts it, takes the finger, and it is let go where it was.
      await g.cancel();
      await t.pump();
      expect(told.last.method, 'ready');
      await messages.handlePlatformMessage(
        dragChannel.name,
        dragChannel.codec.encodeMethodCall(const MethodCall('let')),
        (_) {},
      );
      await settle(t);
      expect(find.text('/hold/${photo.id}'), findsOneWidget);
    });
  });
}
