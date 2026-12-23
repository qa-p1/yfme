import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/models.dart';
import 'package:yfme/ui/thing_list.dart';

import '../support/pump.dart';

Thing _thing(int n, DateTime at, {String by = 'pc', String kind = 'text'}) =>
    Thing(id: 't$n', kind: kind, at: at, by: by, f: {'text': 'thing $n'});

void main() {
  final now = DateTime(2026, 4, 2, 10, 24);
  final built = <String>{};

  Widget list(
    List<Thing> things, {
    bool end = true,
    bool whole = false,
    VoidCallback? onMore,
    bool copies = false,
  }) => Scaffold(
    body: ThingList(
      things: things,
      end: end,
      whole: whole,
      me: 'phone',
      onMore: onMore,
      copies: copies ? (_, t, n) => Text('copies ${t.id} $n') : null,
      item: (_, t) {
        built.add(t.id);
        return SizedBox(height: 100, child: Text(t.id));
      },
    ),
  );

  setUp(built.clear);

  testWidgets('100,000 things build only what is seen', (t) async {
    final things = [for (var i = 0; i < 100000; i++) _thing(i, now.subtract(Duration(minutes: i)))];
    await pumpScreen(t, list(things, whole: true));
    expect(built.length, lessThan(30));
    expect(t.getRect(find.text('t0')).bottom, lessThanOrEqualTo(844));
    await t.fling(find.byType(CustomScrollView), const Offset(0, 3000), 8000);
    await settle(t);
    expect(find.text('t0'), findsNothing);
    expect(built.length, lessThan(1000));
  });

  testWidgets('it begins with the newest day, and shows yesterday when asked', (t) async {
    final things = [
      _thing(0, now),
      _thing(1, now.subtract(const Duration(days: 1))),
      _thing(2, now.subtract(const Duration(days: 9))),
    ];
    await pumpScreen(t, list(things));
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('t1'), findsNothing);
    await t.tap(find.text('Show yesterday'));
    await settle(t);
    expect(find.text('t1'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Tuesday, 24 March'), findsOneWidget);
    expect(find.text('Show yesterday'), findsNothing);
    // Newest at the bottom.
    expect(t.getTopLeft(find.text('t0')).dy, greaterThan(t.getTopLeft(find.text('t1')).dy));
  });

  testWidgets('pulling at the top opens the days before', (t) async {
    final things = [
      for (var i = 0; i < 12; i++) _thing(i, now.subtract(Duration(minutes: i))),
      _thing(99, now.subtract(const Duration(days: 3))),
    ];
    await pumpScreen(t, list(things));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 2000));
    await settle(t);
    expect(find.text('Show earlier'), findsNothing);
    await t.drag(find.byType(CustomScrollView), const Offset(0, 2000));
    await settle(t);
    expect(find.text('t99'), findsOneWidget);
  });

  testWidgets('scrolling up loads more without a jump', (t) async {
    var things = [for (var i = 0; i < 60; i++) _thing(i, now.subtract(Duration(minutes: i)))];
    var asked = 0;
    late StateSetter set;
    await pumpScreen(
      t,
      StatefulBuilder(
        builder: (_, s) {
          set = s;
          return list(things, end: false, whole: true, onMore: () => asked++);
        },
      ),
    );
    expect(asked, 0);
    await t.drag(find.byType(CustomScrollView), const Offset(0, 5000));
    await settle(t);
    expect(asked, greaterThan(0));
    final seen = find.text('t50');
    final was = t.getTopLeft(seen);
    set(
      () => things = [
        ...things,
        for (var i = 60; i < 120; i++) _thing(i, now.subtract(Duration(minutes: i))),
      ],
    );
    await settle(t);
    expect(t.getTopLeft(seen), was);
  });

  testWidgets('a new thing comes into view at the bottom, and moves nothing further up', (t) async {
    var things = [for (var i = 1; i < 60; i++) _thing(i, now.subtract(Duration(minutes: i)))];
    late StateSetter set;
    await pumpScreen(
      t,
      StatefulBuilder(
        builder: (_, s) {
          set = s;
          return list(things, whole: true);
        },
      ),
    );
    set(() => things = [_thing(100, now), ...things]);
    await settle(t);
    expect(t.getRect(find.text('t100')).bottom, closeTo(844, 60));

    await t.drag(find.byType(CustomScrollView), const Offset(0, 1500));
    await settle(t);
    final seen = find.text('t14');
    final was = t.getTopLeft(seen);
    set(() => things = [_thing(101, now.add(const Duration(minutes: 1))), ...things]);
    await settle(t);
    expect(t.getTopLeft(seen), was);
    expect(find.text('t101'), findsNothing);
    await t.tap(find.text('1 new'));
    await settle(t);
    expect(find.text('t101'), findsOneWidget);
    expect(find.text('1 new'), findsNothing);

    // What is dropped here is always shown.
    await t.drag(find.byType(CustomScrollView), const Offset(0, 1500));
    await settle(t);
    set(() => things = [_thing(102, now.add(const Duration(minutes: 2)), by: 'phone'), ...things]);
    await settle(t);
    expect(find.text('t102'), findsOneWidget);
  });

  testWidgets('it stays at the bottom while several come and get their real size', (t) async {
    var things = [_thing(99, now)];
    final high = <String, double>{};
    late StateSetter set;
    await pumpScreen(
      t,
      StatefulBuilder(
        builder: (_, s) {
          set = s;
          return ThingList(
            things: things,
            end: true,
            me: 'phone',
            whole: true,
            item: (_, x) => SizedBox(height: high[x.id] ?? 60, child: Text(x.id)),
          );
        },
      ),
    );
    // Pictures, files and words, a moment after each other. A file is a high box until it is known what it is.
    for (var i = 0; i < 12; i++) {
      set(() {
        high['t$i'] = i.isEven ? 420 : 70;
        things = [_thing(i, now.add(Duration(seconds: i + 1)), by: 'phone'), ...things];
      });
      await t.pump(const Duration(milliseconds: 60));
    }
    set(() => high.updateAll((_, h) => h == 420 ? 180 : h));
    await settle(t);
    final view = t.getRect(find.byType(CustomScrollView));
    expect(t.getTopLeft(find.text('t11')).dy + 70, closeTo(view.bottom, 1));
  });

  testWidgets('copies of one hour on one device are one line', (t) async {
    final things = [
      _thing(0, now, kind: 'clip'),
      _thing(1, now.subtract(const Duration(minutes: 5)), kind: 'clip'),
      _thing(2, now.subtract(const Duration(minutes: 6)), kind: 'clip', by: 'ipad'),
      _thing(3, now.subtract(const Duration(minutes: 9)), kind: 'clip'),
      _thing(4, now.subtract(const Duration(minutes: 50)), kind: 'clip'),
      _thing(5, now.subtract(const Duration(minutes: 55))),
    ];
    await pumpScreen(t, list(things, copies: true));
    expect(find.text('copies t0 3'), findsOneWidget);
    expect(find.text('copies t2 1'), findsOneWidget);
    expect(find.text('copies t4 1'), findsOneWidget);
    await pumpScreen(t, list(things));
    expect(find.textContaining('copies'), findsNothing);
    expect(find.text('t5'), findsOneWidget);
  });
}
