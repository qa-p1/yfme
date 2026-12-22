import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/paper_camera.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/thing/scan.dart';
import 'package:yfme/thing/scan/paper.dart';
import 'package:yfme/ui/night.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart' show ToldCore;

class _Paper extends ToldCore {
  final asked = <Ask>[];
  bool blank = false;
  Object? corners;

  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    asked.add(a);
    final got = await super.ask(a);
    if (a.name != 'paper') return got;
    return {...got, if (blank) 'corners': null, 'corners': ?corners};
  }

  Iterable<Map<String, Object?>> of(String name) =>
      asked.where((a) => a.name == name).map((a) => a.args);
}

void main() {
  late _Paper core;
  late FakePaper camera;
  late FakePicker picker;
  late List<String> codes;
  setUp(() {
    core = _Paper()..still();
    camera = FakePaper();
    picker = FakePicker();
    codes = [];
  });
  List<Override> stand([FakePaper? c]) => [
    paperCameraProvider.overrideWithValue(c ?? camera),
    codesOnProvider.overrideWithValue((_) async => codes),
    pickerProvider.overrideWithValue(picker),
  ];
  const page = Night(child: Pushed(ScanPage()));
  Future<void> show(WidgetTester t, {Size size = const Size(390, 1000)}) =>
      pumpScreen(t, page, core: core, size: size, overrides: stand());
  Future<void> press(WidgetTester t, String label) async {
    final f = find.bySemanticsLabel(label);
    await t.ensureVisible(f.last);
    await t.tap(f.last);
    await settle(t);
  }

  testWidgets('Scan', (t) async {
    await shoot(
      t,
      'Scan',
      page,
      core: core,
      light: false,
      overrides: stand(),
      before: () => press(t, 'Take the page'),
    );
    await shoot(
      t,
      'Scan-page',
      page,
      core: core,
      light: false,
      overrides: stand(),
      before: () => press(t, '1 page'),
    );
  });

  testWidgets('a page that lies still is taken once, and the next one after it was moved', (
    t,
  ) async {
    await show(t);
    expect(camera.did, ['open', 'photo']);
    expect(find.text('1 page'), findsOneWidget);
    await settle(t);
    expect(camera.did.where((d) => d == 'photo').length, 1);
    core.corners = [
      for (final (x, y) in [(.1, .1), (.5, .1), (.5, .6), (.1, .6)]) {'x': x, 'y': y},
    ];
    await settle(t);
    expect(camera.did.where((d) => d == 'photo').length, 2);
    expect(find.text('2 pages'), findsOneWidget);
    // The core wants its own way of writing corners.
    expect((core.of('scan_page').last['corners']! as List).first, {'x': .1, 'y': .1});
  });

  testWidgets('is kept as one PDF', (t) async {
    camera.sees = false;
    await show(t);
    expect(find.text('Looking for the paper'), findsOneWidget);
    await press(t, 'Take the page');
    await press(t, 'Take the page');
    await t.tap(find.text('Black and white'));
    await settle(t);
    expect(core.of('scan_page').map((a) => a['look']), ['clean', 'clean', 'bw', 'bw']);
    await press(t, 'Keep as PDF');
    expect((core.of('scan_pdf').single['pages']! as List).length, 2);
    final made = (await core.things(const Query(ext: 'pdf'), limit: 1)).things.single;
    expect(made.main!.name, startsWith('Scan '));
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('2 pages in your chat'), findsOneWidget);
    expect(camera.did.last, 'close');
  });

  testWidgets('a corner is dragged, and only that one moves', (t) async {
    camera.sees = false;
    await show(t);
    await press(t, 'Take the page');
    await press(t, '1 page');
    final before = core.of('scan_page').last['corners']! as List;
    final box = t.getRect(find.byType(EdgeBox));
    await t.dragFrom(
      box.topLeft + Offset(box.width * .27, box.height * .09),
      Offset(-box.width * .1, box.height * .05),
    );
    await settle(t);
    final after = core.of('scan_page').last['corners']! as List;
    expect((after.first as Map)['x'], closeTo(.17, .01));
    expect((after.first as Map)['y'], closeTo(.14, .01));
    expect(after.skip(1), before.skip(1));
    await press(t, 'Take page 1 out');
    expect(find.text('1 page'), findsNothing);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(find.text('1 page'), findsOneWidget);
  });

  testWidgets('without edges all of the picture counts, until corners are dragged', (t) async {
    core.blank = true;
    await show(t);
    expect(camera.did, ['open']);
    await press(t, 'Take the page');
    expect(core.of('scan_page').last['corners'], cornersJson(wholePicture));
    await press(t, '1 page');
    expect(find.text('Drag the corners to the paper'), findsOneWidget);
  });

  testWidgets('a code on the page can be kept', (t) async {
    codes = ['https://example.org/ticket/12'];
    await show(t);
    final f = find.text('Keep');
    await t.ensureVisible(f);
    await t.tap(f);
    await settle(t);
    expect(find.text('In your chat'), findsOneWidget);
    expect(find.text('Keep'), findsNothing);
    final link = (await core.things(const Query(), limit: 1)).things.single;
    expect(link.link!.host, 'example.org');
  });

  testWidgets('leaving with pages asks once', (t) async {
    await show(t);
    await t.tap(button('Back'));
    await settle(t);
    await t.tap(find.text('Leave it'));
    await settle(t);
    expect(find.text('the page before'), findsOneWidget);
  });

  testWidgets('without a camera it takes pictures', (t) async {
    camera = FakePaper(canUse: false);
    picker.picks = const [
      DropFile(path: 'fake:///receipt.a/1.jpg'),
      DropFile(path: 'fake:///receipt.b/2.jpg'),
    ];
    await show(t);
    expect(camera.did, isEmpty);
    await t.tap(find.text('Choose pictures'));
    await settle(t);
    expect(find.text('2 pages'), findsOneWidget);
    expect(find.byType(EdgeBox), findsOneWidget);
    expect(find.bySemanticsLabel('Take the page'), findsNothing);
  });

  testWidgets('says what the camera is for, and lives with a no', (t) async {
    camera.may = false;
    await show(t);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(camera.did, isEmpty);
    expect(find.text('The camera is not there'), findsOneWidget);
    await t.tap(find.text('Try the camera again'));
    await settle(t);
    expect(camera.did.first, 'open');
  });

  test('a paper is steady after the same corners four times more', () {
    final s = Steady();
    const a = wholePicture;
    expect([for (var i = 0; i < 5; i++) s.see(a)], [false, false, false, false, true]);
    s.took();
    expect([for (var i = 0; i < 9; i++) s.see(a)], everyElement(isFalse));
    expect(s.see(null), isFalse);
    expect([for (var i = 0; i < 5; i++) s.see(a)].last, isTrue);
  });

  test('a grey picture is turned, and is a real bitmap', () async {
    // 1 2 3
    // 4 5 6   with one byte more in each row
    final from = Uint8List.fromList([1, 2, 3, 0, 4, 5, 6, 0]);
    GreyPicture of(int q) => GreyPicture.of(from, rowBytes: 4, w: 3, h: 2, quarters: q);
    expect(of(0).bytes, [1, 2, 3, 4, 5, 6]);
    expect(of(1).w, 2);
    expect(of(1).bytes, [4, 1, 5, 2, 6, 3]);
    expect(of(2).bytes, [6, 5, 4, 3, 2, 1]);
    expect(of(3).h, 3);
    expect(of(3).bytes, [3, 6, 2, 5, 1, 4]);
    final big = GreyPicture.of(Uint8List(1920 * 1080), rowBytes: 1920, w: 1920, h: 1080);
    expect((big.w, big.h), (480, 270));
  });

  testWidgets('its bitmap can be read again', (t) async {
    await t.runAsync(() async {
      final file = GreyPicture(3, 2, Uint8List.fromList([10, 20, 30, 40, 50, 60])).bmp();
      final image = await decodeImageFromList(file);
      final rgba = (await image.toByteData())!;
      expect([for (var i = 0; i < 6; i++) rgba.getUint8(i * 4)], [10, 20, 30, 40, 50, 60]);
    });
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(t, () => page, overrides: stand());
    await everywhere(t, () => page, overrides: stand(FakePaper(canUse: false)));
  });
}
