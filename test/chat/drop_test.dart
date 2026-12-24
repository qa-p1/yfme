import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/drop.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/camera_box.dart';
import 'package:yfme/system/camera_roll.dart';
import 'package:yfme/system/next_drop.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/system/scanner.dart';
import 'package:yfme/system/screen_recorder.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

class _Roll extends Fake implements CameraRoll {
  bool may = true;
  final waits = <Drop>[];
  @override
  Future<void> awaitScreen(Drop into) async =>
      may ? waits.add(into) : throw const AppFailure('no_permission');
}

void main() {
  late FakeCore core;
  late FakePicker picker;
  late FakeCamera camera;
  late FakeScreenRecorder screen;
  late FakePaste paste;
  late _Roll roll;
  late FakePlaces places;
  late FakeScanner scanner;

  setUp(() {
    places = FakePlaces();
    scanner = FakeScanner();
    core = FakeCore.full();
    picker = FakePicker();
    camera = FakeCamera();
    screen = FakeScreenRecorder();
    paste = FakePaste();
    roll = _Roll();
  });

  List<Object> stand() => [
    placesProvider.overrideWithValue(places),
    scannerProvider.overrideWithValue(scanner),
    pickerProvider.overrideWithValue(picker),
    cameraProvider.overrideWithValue(camera),
    screenRecorderProvider.overrideWithValue(screen),
    pasteProvider.overrideWithValue(paste),
    cameraRollProvider.overrideWithValue(roll),
  ];

  Future<void> show(WidgetTester t, {String? way, Widget? page}) => pumpScreen(
    t,
    page ?? DropPage(way: way),
    core: core,
    size: const Size(390, 1100),
    overrides: stand().cast(),
  );

  Future<Thing> newest() async => (await core.things(const Query(), limit: 1)).things.single;
  Future<void> tap(WidgetTester t, String text) async {
    // In the middle: at the top the page's title lies over it.
    await Scrollable.ensureVisible(t.element(find.text(text).last), alignment: .5);
    await t.pump();
    await t.tap(find.text(text).last);
    await settle(t);
  }

  testWidgets('what is written is dropped, and the chat comes back', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'From the page');
    await t.tap(find.byIcon(Ph.arrowUp));
    await settle(t);
    expect((await newest()).words, 'From the page');
    expect(find.text('/chat'), findsOneWidget);
  });

  testWidgets('a copied link lands in the field, files in the chat', (t) async {
    await show(t);
    paste.holds = const Pasted(text: ' https://walks.example/cabin ');
    await tap(t, 'Paste link');
    expect(find.text('https://walks.example/cabin'), findsOneWidget);
    paste.holds = const Pasted(files: [DropFile(path: '/tmp/a.pdf')]);
    await tap(t, 'Paste link');
    expect((await newest()).main!.name, 'a.pdf');
  });

  testWidgets('the pickers drop what was picked', (t) async {
    for (final (label, did) in [('Photos', 'photos'), ('Videos', 'videos'), ('Files', 'files')]) {
      await show(t);
      await tap(t, label);
      expect(picker.did.last, did);
      expect(find.text('/chat'), findsOneWidget);
    }
    expect((await newest()).kind, 'photo');
    await show(t);
    await tap(t, 'Folder');
    expect((await newest()).kind, 'folder');
    // Nothing picked, nothing dropped.
    picker.picks = const [];
    await show(t);
    await tap(t, 'Files');
    expect(find.text('Drop anything'), findsOneWidget);
    expect((await newest()).kind, 'folder');
  });

  testWidgets('several go in as one, with one note', (t) async {
    picker.picks = const [DropFile(path: 'fake:/house/a.jpg'), DropFile(path: 'fake:/house/b.jpg')];
    await show(t);
    await t.enterText(find.byType(TextField), 'The house');
    await tap(t, 'Photos');
    expect(find.text('2 things as one'), findsOneWidget);
    await tap(t, 'Drop them');
    final got = await newest();
    expect((got.mains.length, got.note), (2, 'The house'));
  });

  testWidgets('the other ways open their pages', (t) async {
    for (final (label, to) in [
      ('Scan paper', '/scan'),
      ('Voice', '/voice'),
      ('Note', '/note'),
      ('Drawing', '/draw'),
    ]) {
      await show(t);
      await tap(t, label);
      expect(find.text(to), findsOneWidget);
    }
  });

  testWidgets('an address opens a way at once', (t) async {
    await show(t, way: 'photos');
    expect(picker.did, ['photos']);
  });

  testWidgets('the camera takes a photo, or a film', (t) async {
    await show(t);
    await tap(t, 'Camera');
    await t.tap(find.byIcon(Ph.cameraRotate));
    await settle(t);
    expect(camera.did, ['back', 'front']);
    await t.tap(find.bySemanticsLabel('Take the photo'));
    await settle(t);
    expect((await newest()).main!.name, 'taken.jpg');

    await show(t);
    await tap(t, 'Camera');
    await tap(t, 'Film');
    await t.tap(find.bySemanticsLabel('Start filming'));
    await settle(t);
    expect(find.byType(YfLive), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await settle(t);
    expect((await newest()).kind, 'video');
  });

  testWidgets('it says why before the camera, and what to do when it is refused', (t) async {
    camera
      ..may = false
      ..refuses = true;
    await show(t);
    await tap(t, 'Camera');
    expect(find.text('Take a photo'), findsOneWidget);
    await tap(t, 'Go on');
    expect(find.text(const AppFailure('no_permission').text), findsOneWidget);
  });

  testWidgets('the screen is recorded, with Stop in the chat too', (t) async {
    await show(t, page: const _Both());
    await tap(t, 'Record screen');
    expect(find.text('Your screen is recorded'), findsWidgets);
    await tap(t, 'Stop');
    expect(screen.did.last, 'stop');
    final film = await newest();
    expect((film.kind, film.title), ('video', 'Screen recording'));
  });

  testWidgets('iPhones say where it begins', (t) async {
    screen.how = ScreenWay.system;
    core.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));
    await show(t);
    await tap(t, 'Record screen');
    expect(find.text('Start it from Control Centre. It lands here when you stop.'), findsOneWidget);
    await tap(t, 'Got it');
    expect(roll.waits, hasLength(1));
    expect(find.text('Got it'), findsNothing);
  });

  testWidgets('an iPhone that may not see the photos says what helps', (t) async {
    screen.how = ScreenWay.system;
    roll.may = false;
    core.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));
    await show(t);
    await tap(t, 'Record screen');
    await tap(t, 'Got it');
    expect(find.textContaining('Share it to yfme from Photos'), findsOneWidget);
    await tap(t, 'I will share it');
    expect(find.textContaining('Share it to yfme from Photos'), findsNothing);
  });

  testWidgets('what this device cannot do is not there', (t) async {
    camera = FakeCamera(canUse: false);
    screen.how = ScreenWay.none;
    await show(t);
    expect(find.text('Camera'), findsNothing);
    expect(find.text('Record screen'), findsNothing);
    expect(find.text('Photos'), findsOneWidget);
  });

  testWidgets('a place, found or written down', (t) async {
    await show(t);
    await tap(t, 'Place');
    await t.enterText(find.widgetWithText(TextField, 'What is here'), 'The bench');
    await tap(t, 'Drop it');
    final got = await newest();
    expect((got.kind, got.title, got.place!.lat), ('place', 'The bench', 54.97));
    picker
      ..may = false
      ..fails = const AppFailure('no_permission');
    await show(t);
    await tap(t, 'Place');
    expect(find.text('Drop where you are'), findsOneWidget);
    await tap(t, 'Go on');
    await tap(t, 'Drop it');
    expect(find.text('Give it a name'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'What is here'), 'Aunt May');
    await tap(t, 'Drop it');
    expect((await newest()).place, isNull);
    expect((await newest()).title, 'Aunt May');
  });

  testWidgets('a place somewhere else, chosen on the map', (t) async {
    picker.may = false;
    await show(t);
    await tap(t, 'Place');
    await tap(t, 'Choose on the map');
    places.moved!((lat: 51.5, lon: -.12));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'What is here'), 'The river');
    await tap(t, 'Drop it');
    final got = await newest();
    expect((got.title, got.place!.lat, got.place!.lon), ('The river', 51.5, -.12));
  });

  testWidgets('a Wi-Fi, music, and the ways that open a page', (t) async {
    await show(t);
    await tap(t, 'Wi-Fi');
    await t.enterText(find.widgetWithText(TextField, 'Its name'), 'Home');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'a;b');
    await tap(t, 'Drop it');
    final got = await newest();
    expect((got.kind, got.title, got.words), ('code', 'Home', r'WIFI:T:WPA;S:Home;P:a\;b;;'));
    await show(t);
    await tap(t, 'Music');
    expect(picker.did.last, 'music');
    for (final (label, page) in [
      ('Checklist', '/note?kind=list'),
      ('Scan a code', '/code'),
      ('Reminder', '/remind'),
      ('For later', '/remember?later='),
    ]) {
      await show(t);
      await tap(t, label);
      expect(find.text(page), findsOneWidget);
    }
  });

  testWidgets('what waits for its day can be neither hidden nor gone before', (t) async {
    await show(t);
    await tap(t, 'Remove it after a day');
    await tap(t, 'Reminder');
    expect(find.textContaining('It has to stay until its day'), findsOneWidget);
    expect(find.text('/remind'), findsNothing);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a contact, picked or written down', (t) async {
    await show(t);
    await tap(t, 'Contact');
    var got = await newest();
    expect((got.kind, got.title, got.words), ('contact', 'Sam Reed', '555 0100'));
    picker.hasContacts = false;
    await show(t);
    await tap(t, 'Contact');
    await t.enterText(find.byType(TextField).at(1), 'Mum');
    await t.enterText(find.byType(TextField).at(2), '555 0101');
    await tap(t, 'Drop it');
    got = await newest();
    expect((got.title, got.words, got.main!.name), ('Mum', '555 0101', 'Mum.vcf'));
  });

  testWidgets('to one device, hidden, gone after a day: all in the drop', (t) async {
    await show(t);
    await tap(t, 'Desk PC');
    await tap(t, 'Remove it after a day');
    await tap(t, 'Hide it');
    // It is locked, and hiding needs the key.
    await t.enterText(find.byType(TextField).last, '1111');
    await tap(t, 'Unlock');
    expect(find.text('That PIN is wrong.'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '2580');
    await tap(t, 'Unlock');
    await t.enterText(find.byType(TextField), 'secret');
    await t.sendKeyDownEvent(LogicalKeyboardKey.control);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(t);
    final got = core.story.things.values.where((x) => x.words == 'secret').single;
    expect((got.f['to'], got.yes('hidden')), ('pc', true));
    expect(momentOr(got.f['until']), Clock.now().add(const Duration(days: 1)));
    expect(core.now.lock.open, isFalse);
  });

  testWidgets('the chat says how the next one goes, and can take it back', (t) async {
    await show(t, page: const _Both());
    await tap(t, 'iPad');
    expect(find.text('The next one is only for iPad'), findsOneWidget);
    await t.tap(button('Drop it as always'));
    await settle(t);
    expect(find.textContaining('The next one'), findsNothing);
  });

  test('a plain next drop changes nothing', () {
    const d = Drop(text: 'x', to: 'pc');
    expect(const NextDrop().on(d), d);
    expect(const NextDrop(day: true).on(d).to, 'pc');
  });

  testWidgets('fits everywhere', (t) => everywhere(t, DropPage.new, overrides: stand().cast()));
}

/// The chat and Drop in one app.
class _Both extends StatelessWidget {
  const _Both();
  @override
  Widget build(BuildContext context) => const Column(
    children: [
      Expanded(child: ChatPage()),
      Expanded(child: Pushed(DropPage())),
    ],
  );
}
