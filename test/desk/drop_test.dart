import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/drop_target.dart';
import 'package:yfme/desk/frame.dart';
import 'package:yfme/system/drag_out.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/told.dart';

/// Notes what is dropped.
class Taking extends ToldCore {
  Taking({super.on = 'pc', super.empty});
  final got = <Drop>[];
  bool full = false;
  @override
  Future<String> drop(Drop d) async {
    if (full) throw const AppFailure('disk_full');
    got.add(d);
    return super.drop(d);
  }
}

/// The dragging of the system, as `desktop_drop` hears of it.
Future<void> system(WidgetTester t, String what, Object? args) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    'desktop_drop',
    const StandardMethodCodec().encodeMethodCall(MethodCall(what, args)),
    (_) {},
  );
  await t.pump();
}

Future<void> letGo(WidgetTester t, List<String> uris, Offset at) => t.runAsync(() async {
  await system(t, 'exited', null);
  await system(t, 'performOperation_linux', [
    uris.join('\n'),
    [at.dx, at.dy],
  ]);
  await Future<void>.delayed(const Duration(milliseconds: 200));
});

/// What was kept is shown for a moment. That moment began in real time.
Future<void> after(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1700)));
  await t.pump();
}

void main() {
  late Taking core;
  late Directory dir;
  setUp(() {
    core = Taking();
    dir = Directory.systemTemp.createTempSync('yfme-drop');
    Directory('${dir.path}/Studio project/sound').createSync(recursive: true);
    File('${dir.path}/Studio project/a.txt').writeAsStringSync('a' * 600);
    File('${dir.path}/Studio project/sound/b.txt').writeAsStringSync('b' * 400);
    File('${dir.path}/note 1.txt').writeAsStringSync('c' * 10);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(1280, 820),
    List<Override> overrides = const [],
  }) => pumpScreen(
    t,
    const DropArea(child: Scaffold(body: Text('below'))),
    core: core,
    size: size,
    overrides: overrides,
  );

  Future<void> drag(WidgetTester t, Offset at) async {
    await system(t, 'entered', [at.dx, at.dy]);
    await system(t, 'updated', [at.dx, at.dy]);
  }

  testWidgets('dragging shows where it can go, and leaving hides it', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    expect(find.text('Let go to keep it'), findsOneWidget);
    expect(
      find.text(
        'It starts showing on your phone right away. '
        'The files go to your Home server in the background.',
      ),
      findsOneWidget,
    );
    await system(t, 'exited', null);
    expect(find.text('Let go to keep it'), findsNothing);
  });

  testWidgets('Esc leaves it, and what is let go then is not taken', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.byType(DropView), findsNothing);
    await system(t, 'updated', [310.0, 210.0]);
    expect(find.byType(DropView), findsNothing);
    await letGo(t, [Uri.file('${dir.path}/note 1.txt').toString()], const Offset(310, 210));
    expect(core.got, isEmpty);
  });

  testWidgets('a folder stays one, loose files are one thing, and it says what it was', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    await letGo(t, [
      Uri.directory('${dir.path}/Studio project').toString(),
      Uri.file('${dir.path}/note 1.txt').toString(),
    ], const Offset(300, 200));
    await t.pump();
    expect(core.got.first.files.single.folder, isTrue);
    expect(core.got.first.files.single.path, contains('Studio project'));
    expect(core.got.last.files.single.path, '${dir.path}/note 1.txt');
    expect(core.got.every((d) => d.to == null), isTrue);
    expect(find.text('It is in your chat'), findsOneWidget);
    expect(find.textContaining('and 1 more, 3 files'), findsOneWidget);
    await after(t);
    expect(find.byType(DropView), findsNothing);
  });

  testWidgets('in a small window of Windows the frame tells what is dragged', (t) async {
    final drags = StreamController<Dragged>.broadcast();
    addTearDown(drags.close);
    await open(t, overrides: [draggedProvider.overrideWithValue(drags.stream)]);
    Future<void> say(Dragged d) async {
      await t.runAsync(() async {
        drags.add(d);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pump();
    }

    await say(const DraggedOver(Offset(300, 200)));
    expect(find.text('Let go to keep it'), findsOneWidget);
    await say(const DraggedAway());
    expect(find.text('Let go to keep it'), findsNothing);
    await say(const DraggedOver(Offset(300, 200)));
    await say(DraggedIn(['${dir.path}/note 1.txt', 'some words']));
    expect(core.got.first.files.single.path, '${dir.path}/note 1.txt');
    expect(core.got.last.text, 'some words');
    await after(t);
  });

  testWidgets('over a device it goes only there', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    final at = t.getCenter(find.text('Only iPad'));
    await system(t, 'updated', [at.dx, at.dy]);
    expect(find.textContaining('It goes only to your iPad'), findsOneWidget);
    await letGo(t, [Uri.file('${dir.path}/note 1.txt').toString()], at);
    expect(core.got.single.to, core.now.devices.firstWhere((d) => d.name == 'iPad').id);
    await after(t);
  });

  testWidgets('what is dragged out of yfme itself is not taken in again', (t) async {
    final out = SystemDragsOut();
    await open(t, overrides: [dragOutProvider.overrideWithValue(out)]);
    out.now.value = true;
    await drag(t, const Offset(300, 200));
    expect(find.byType(DropView), findsNothing);
    await letGo(t, [Uri.file('${dir.path}/note 1.txt').toString()], const Offset(300, 200));
    expect(core.got, isEmpty);
    out.now.value = false;
    await drag(t, const Offset(300, 200));
    expect(find.byType(DropView), findsOneWidget);
  });

  testWidgets('an address is dropped as one', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    await letGo(t, ['https://walks.example/cabin'], const Offset(300, 200));
    expect(core.got.single.text, 'https://walks.example/cabin');
    await t.tap(find.text('It is in your chat'));
    await t.pump();
    expect(find.byType(DropView), findsNothing);
  });

  testWidgets('nothing usable, and a full disk, are said', (t) async {
    await open(t);
    await drag(t, const Offset(300, 200));
    await letGo(t, const [], const Offset(300, 200));
    await settle(t);
    expect(find.textContaining('yfme got nothing from that app'), findsOneWidget);
    core.full = true;
    await open(t);
    await drag(t, const Offset(300, 200));
    await letGo(t, [Uri.file('${dir.path}/note 1.txt').toString()], const Offset(300, 200));
    await settle(t);
    expect(find.byType(DropView), findsNothing);
    expect(find.text(const AppFailure('disk_full').text), findsOneWidget);
  });

  testWidgets('not on a phone, and alone it says so', (t) async {
    core = Taking(on: 'phone');
    await open(t);
    await drag(t, const Offset(300, 200));
    expect(find.byType(DropView), findsNothing);
  });

  testWidgets('fits small and with large letters', (t) async {
    await squeeze(
      t,
      ({required size, required text, required dark}) =>
          pumpScreen(t, const DropView(), core: core, size: size, text: text, dark: dark),
    );
  });

  test('counts what lies in a folder', () async {
    final h = await Heap.of(['${dir.path}/Studio project']);
    expect((h.name, h.files, h.bytes, h.more), ('Studio project', 2, 1000, false));
    final some = await Heap.of(['${dir.path}/Studio project'], patience: Duration.zero);
    expect(some.more, isTrue);
  });

  testWidgets('PCDrop', (t) async {
    await shoot(
      t,
      'PCDrop',
      DeskFrame(
        at: Uri(path: '/chat'),
        child: const DropView(),
      ),
      core: core,
      size: const Size(1280, 820),
    );
  });
}
