import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/ui/pen.dart';
import 'package:yfme/ui/pen_canvas.dart';

import '../support/pump.dart';

/// Through [corners] in small, slightly shaky steps, as a hand draws.
List<Offset> hand(List<Offset> corners, {double shake = 2, int seed = 3}) {
  final dice = Random(seed);
  return [
    for (var i = 1; i < corners.length; i++)
      for (var k = 0; k < 24; k++)
        Offset.lerp(corners[i - 1], corners[i], k / 24)! +
            Offset(dice.nextDouble() - .5, dice.nextDouble() - .5) * shake,
    corners.last,
  ];
}

void main() {
  group('held at its end', () {
    test('a line becomes straight', () {
      final s = shapeOf(hand(const [Offset(10, 10), Offset(200, 90)], shake: 6))!;
      expect(s, hasLength(2));
      expect((s.first - const Offset(10, 10)).distance, lessThan(5));
    });
    test('a box stands upright, a triangle keeps its corners', () {
      final box = shapeOf(
        hand(const [
          Offset(20, 20),
          Offset(220, 26),
          Offset(216, 140),
          Offset(16, 136),
          Offset(22, 22),
        ]),
      )!;
      expect(box, hasLength(5));
      expect(box[0].dy, box[1].dy);
      expect(box[1].dx, box[2].dx);
      final three = shapeOf(
        hand(const [Offset(100, 10), Offset(190, 160), Offset(12, 158), Offset(98, 14)]),
      )!;
      expect(three, hasLength(4));
      expect(three.first, three.last);
    });
    test('a round one becomes a circle, a flat one stays flat', () {
      List<Offset> round(double a, double b) => [
        for (var i = 0; i <= 60; i++)
          Offset(150 + cos(i / 60 * 2 * pi) * a + (i % 3), 150 + sin(i / 60 * 2 * pi) * b),
      ];
      double wide(List<Offset> s) =>
          s.map((p) => p.dx).reduce(max) - s.map((p) => p.dx).reduce(min);
      double high(List<Offset> s) =>
          s.map((p) => p.dy).reduce(max) - s.map((p) => p.dy).reduce(min);
      final c = shapeOf(round(80, 77))!;
      expect(wide(c), closeTo(high(c), .5));
      final e = shapeOf(round(120, 50))!;
      expect(wide(e) / high(e), greaterThan(2));
    });
    test('writing stays writing', () {
      final dice = Random(1);
      expect(
        shapeOf([
          for (var i = 0; i < 200; i++) Offset(i * 1.0, 60 + 50 * sin(i / 6) + dice.nextDouble()),
        ]),
        isNull,
      );
    });
  });

  test('a drawing is the same after it was written down', () {
    final s = PenSheet(shape: 1.5)
      ..add(
        const PenLine(
          color: '#9C2BB0',
          width: .01,
          points: [PenPoint(.1, .2, .7), PenPoint(.3, .4)],
        ),
      )
      ..add(const PenText('Keys', at: Offset(.5, .5), size: .04, color: '#000000'));
    final back = PenSheet.of(s.toJson());
    expect(back.toJson(), s.toJson());
    expect(back.shape, 1.5);
    expect(
      PenSheet.of(const {
        'items': [
          {'what': 1},
        ],
      }).items,
      isEmpty,
    );
  });

  test('undo and redo', () {
    const a = PenLine(color: '#000000', width: .01, points: [PenPoint(.1, .1), PenPoint(.2, .2)]);
    final s = PenSheet()..add(a);
    s.replace([a], const []);
    expect(s.isEmpty, isTrue);
    s.undo();
    expect(s.items, [a]);
    s
      ..undo()
      ..redo();
    expect(s.items, [a]);
    expect(s.canRedo, isTrue);
  });

  test('the picture has the lines on white, or on nothing', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final s = PenSheet(shape: 1)
      ..add(
        const PenLine(
          color: '#FF0000',
          width: .2,
          straight: true,
          points: [PenPoint(0, .5), PenPoint(1, .5)],
        ),
      );
    for (final paper in [true, false]) {
      final png = await penPicture(s, width: 100, paper: paper);
      final image = (await (await instantiateImageCodec(
        Uint8List.fromList(png),
      )).getNextFrame()).image;
      final data = (await image.toByteData())!;
      expect(data.getUint32((50 * 100 + 50) * 4), 0xFF0000FF);
      expect(data.getUint32((5 * 100 + 5) * 4), paper ? 0xFFFFFFFF : 0);
    }
  });

  group('the sheet', () {
    late PenSheet s;
    setUp(() => s = PenSheet());
    Future<void> show(WidgetTester t) => pumpScreen(t, Scaffold(body: PenCanvas(sheet: s)));

    testWidgets('a pen writes with its pressure, and then the palm does not', (t) async {
      await show(t);
      final g = await t.createGesture(kind: PointerDeviceKind.stylus, pointer: 7);
      await g.downWithCustomEvent(
        const Offset(100, 100),
        const PointerDownEvent(
          pointer: 7,
          kind: PointerDeviceKind.stylus,
          position: Offset(100, 100),
          pressure: .9,
          pressureMin: 0,
          pressureMax: 1,
        ),
      );
      await t.pump();
      await g.updateWithCustomEvent(
        const PointerMoveEvent(
          pointer: 7,
          kind: PointerDeviceKind.stylus,
          position: Offset(160, 130),
          pressure: .2,
          pressureMin: 0,
          pressureMax: 1,
        ),
      );
      await g.up();
      await t.pump();
      expect([for (final p in s.lines.single.points) p.p], [.9, .2]);
      await t.dragFrom(const Offset(50, 400), const Offset(80, 80));
      await t.pump();
      expect(s.lines, hasLength(1));
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('a finger draws as long as no pen was seen; two move the sheet', (t) async {
      await show(t);
      await t.dragFrom(const Offset(50, 400), const Offset(80, 80));
      await t.pump();
      expect(s.lines, hasLength(1));
      final a = await t.startGesture(const Offset(150, 300), pointer: 11);
      final b = await t.startGesture(const Offset(250, 300), pointer: 12);
      await b.moveTo(const Offset(350, 300));
      await t.pump();
      await a.up();
      await b.up();
      await t.pump();
      expect(s.lines, hasLength(1), reason: 'the first finger was no line');
      final zoom = t.widget<Transform>(
        find.descendant(of: find.byType(PenCanvas), matching: find.byType(Transform)).first,
      );
      expect(zoom.transform.getMaxScaleOnAxis(), closeTo(2, .01));
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('held still, a shaky line becomes straight', (t) async {
      await show(t);
      final g = await t.startGesture(const Offset(40, 100));
      for (final p in hand(const [Offset(40, 100), Offset(300, 180)], shake: 4)) {
        await g.moveTo(p);
      }
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await t.pump();
      expect(s.lines.single.straight, isTrue);
      expect(s.lines.single.points, hasLength(2));
    });

    testWidgets('the eraser takes whole lines, and undo gives them back', (t) async {
      await show(t);
      await t.dragFrom(const Offset(50, 100), const Offset(200, 0));
      await t.dragFrom(const Offset(50, 300), const Offset(200, 0));
      s.use(tool: PenTool.eraser);
      await t.pump();
      await t.dragFrom(const Offset(150, 60), const Offset(0, 90));
      await t.pump(const Duration(seconds: 1));
      expect(s.lines, hasLength(1));
      s.undo();
      expect(s.lines, hasLength(2));
    });
  });
}
