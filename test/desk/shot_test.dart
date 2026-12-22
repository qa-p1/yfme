import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/shot.dart';
import 'package:yfme/system/screenshot.dart';
import 'package:yfme/system/windows.dart';
import 'package:yfme/ui/night.dart';

import '../support/fake_desk.dart';
import '../support/fake_window.dart';
import '../support/pump.dart';
import '../support/told.dart';

class Counted extends ToldCore {
  Counted() : super(on: 'pc');
  final got = <Drop>[];
  @override
  Future<String> drop(Drop d) {
    got.add(d);
    return super.drop(d);
  }
}

void main() {
  late Counted core;
  late FakeWindow window;
  late FakeShots shots;
  late Directory dir;
  late String picture;
  setUp(() {
    core = Counted();
    window = FakeWindow();
    shots = FakeShots();
    dir = Directory.systemTemp.createTempSync('yfme-shot');
    picture = '${dir.path}/Screenshot.png';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// 800 x 600: left red, right blue.
  Future<void> paint() async {
    final r = ui.PictureRecorder();
    ui.Canvas(r)
      ..drawRect(const Rect.fromLTWH(0, 0, 400, 600), Paint()..color = const Color(0xFFFF0000))
      ..drawRect(const Rect.fromLTWH(400, 0, 400, 600), Paint()..color = const Color(0xFF0000FF));
    final i = await r.endRecording().toImage(800, 600);
    final data = await i.toByteData(format: ui.ImageByteFormat.png);
    File(picture).writeAsBytesSync(data!.buffer.asUint8List());
  }

  Future<void> open(WidgetTester t, {bool small = true, Size size = const Size(400, 300)}) async {
    await t.runAsync(paint);
    await pumpScreen(
      t,
      Night(child: small ? const ShotPage() : ShotPage(picture: picture)),
      core: core,
      size: size,
      overrides: [
        if (small) smallWindowProvider.overrideWithValue(window),
        screenshotsProvider.overrideWithValue(shots),
      ],
    );
    if (small) window.comes.add(picture);
    await settle(t);
  }

  Future<void> real(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }
  }

  testWidgets('dragging keeps that part, in the pixels of the picture', (t) async {
    await open(t);
    await t.dragFrom(const Offset(100, 50), const Offset(200, 100));
    await real(t);
    expect(shots.cuts.single, const Rect.fromLTRB(200, 100, 600, 300));
    expect(core.got.single.files.single.path, '$picture.part.png');
    expect(core.got.single.title, 'Screenshot');
    expect(window.did, ['hide']);
  });

  testWidgets('a click is no area; the button and Enter keep everything', (t) async {
    await open(t);
    await t.tapAt(const Offset(30, 30));
    await real(t);
    expect(core.got, isEmpty);
    await t.tap(find.text('Everything'));
    await real(t);
    expect(core.got.single.files.single.path, picture);
    expect(File(picture).existsSync(), isTrue);
    window.comes.add(picture);
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await real(t);
    expect(core.got, hasLength(2));
  });

  testWidgets('Esc and the cross leave nothing behind', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await real(t);
    expect(core.got, isEmpty);
    expect(File(picture).existsSync(), isFalse);
    expect(window.did, ['hide']);
    await open(t);
    await t.tap(iconButton('Leave it'));
    await real(t);
    expect(window.did, ['hide', 'hide']);
  });

  testWidgets('fits a small window', (t) async {
    await open(t, small: false, size: const Size(320, 640));
    expect(t.takeException(), isNull);
  });

  group('the system', () {
    test('a part is cut out of the picture', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await paint();
      final s = SystemScreenshots(folder: () async => dir);
      final to = await s.cut(picture, const Rect.fromLTRB(390, 10.4, 420, 9999));
      final codec = await ui.instantiateImageCodec(File(to).readAsBytesSync());
      final i = (await codec.getNextFrame()).image;
      expect((i.width, i.height), (30, 590));
      await expectLater(s.cut(picture, Rect.zero), throwsA(isA<AppFailure>()));
    });

    test('each system is asked in its own way', () async {
      final ran = <String>[];
      Future<ProcessResult> run(String p, List<String> a) async {
        ran.add([p, ...a].join(' '));
        if (p == 'slurp') return ProcessResult(0, 0, '10,20 30x40\n', '');
        if (p == 'none' || p == 'grim' && ran.length > 9) throw ProcessException(p, a);
        File(a.last).writeAsStringSync('x');
        return ProcessResult(0, 0, '', '');
      }

      SystemScreenshots on(String system, [Map<String, String> env = const {}]) =>
          SystemScreenshots(
            system: system,
            env: env,
            run: run,
            ffmpeg: () => 'ffmpeg',
            folder: () async => dir,
          );
      const area = Rect.fromLTWH(1920, 0, 1280, 700);
      expect((await on('windows').take(area))!.cut, isFalse);
      expect(ran.last, contains('-f gdigrab -draw_mouse 0 -offset_x 1920 -offset_y 0 '));
      expect(ran.last, contains('-video_size 1280x700 -i desktop -frames:v 1'));
      await on('linux', {'DISPLAY': ':3'}).take(area);
      expect(ran.last, contains('-f x11grab -draw_mouse 0 -video_size 1280x700 -i :3+1920,0'));
      expect((await on('macos').take(area))!.cut, isTrue);
      expect(ran.last, startsWith('screencapture -i -x '));
      expect((await on('linux', {'WAYLAND_DISPLAY': 'wayland-0'}).take(area))!.cut, isTrue);
      expect(ran.last, startsWith('grim -g 10,20 30x40 '));
    });

    test('Wayland without any program says so, and Esc is nothing', () async {
      SystemScreenshots on(Future<ProcessResult> Function(String, List<String>) run) =>
          SystemScreenshots(
            system: 'linux',
            env: {'WAYLAND_DISPLAY': 'wayland-0'},
            run: run,
            folder: () async => dir,
          );
      await expectLater(
        on((p, a) async => throw ProcessException(p, a)).take(Rect.zero),
        throwsA(const AppFailure('not_supported')),
      );
      expect(await on((p, a) async => ProcessResult(0, 1, '', '')).take(Rect.zero), isNull);
    });
  });
}
