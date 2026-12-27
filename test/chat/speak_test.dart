import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/ui/drop_box.dart';

import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakeRecorder mic;
  late FakePicker picker;
  late FakePaste paste;
  setUp(() {
    core = FakeCore.full()..still();
    mic = FakeRecorder();
    picker = FakePicker();
    paste = FakePaste();
  });

  Future<void> show(WidgetTester t, {Size size = const Size(390, 844), double text = 1}) =>
      pumpScreen(
        t,
        const Scaffold(
          body: Column(mainAxisAlignment: MainAxisAlignment.end, children: [ChatBox()]),
        ),
        core: core,
        size: size,
        text: text,
        overrides: [
          recorderProvider.overrideWithValue(mic),
          pickerProvider.overrideWithValue(picker),
          pasteProvider.overrideWithValue(paste),
          placesProvider.overrideWithValue(FakePlaces()),
        ],
      );
  Future<void> ready() => core.run(const JobOn('speech')).then((_) {
    for (var i = 0; i < 200 && !core.now.job('speech').ready; i++) {
      core.tick();
    }
    expect(core.now.job('speech').ready, isTrue);
  });
  final button = find.descendant(of: find.byType(DropBox), matching: find.byIcon(Ph.microphone));

  Future<void> levels(WidgetTester t, double x, int n) async {
    for (var i = 0; i < n; i++) {
      mic.hear(x);
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Taps, says [words], and is quiet.
  Future<void> say(WidgetTester t, String words) async {
    core.says = [words];
    await t.tap(button);
    await settle(t);
    await levels(t, .1, 4);
    await levels(t, .8, 10);
    await levels(t, .1, 16);
    await settle(t);
  }

  String box(WidgetTester t) => t.widget<TextField>(find.byType(TextField).last).controller!.text;
  Future<Thing> newest([Query q = const Query()]) async =>
      (await core.things(q, limit: 1)).things.single;
  Future<void> toastGoes(WidgetTester t) async {
    await t.pump(const Duration(seconds: 7));
    await settle(t);
  }

  testWidgets('it does what was said when somebody stops speaking', (t) async {
    await ready();
    await show(t);
    core.says = ['Save my', 'Save my current location as the lake.'];
    await t.tap(button);
    await settle(t);
    expect(find.text('Say what to do'), findsOneWidget);
    expect(find.text('Slide away'), findsNothing);
    await levels(t, .1, 4);
    await levels(t, .8, 14);
    expect(find.text('“Save my current location as the lake.”'), findsOneWidget);
    expect(find.text('Where I am'), findsOneWidget);
    await levels(t, .1, 16);
    await settle(t);
    expect(mic.did, ['start', 'stop']);
    final got = await newest();
    expect((got.kind, got.title), ('place', 'Lake'));
    expect(find.byKey(const Key('at')), findsNothing);
    expect(box(t), '');
    await toastGoes(t);
  });

  testWidgets('a second tap ends it, and pages open', (t) async {
    await ready();
    await show(t);
    core.says = ['Start a scan.'];
    await t.tap(button);
    await settle(t);
    await t.tap(button);
    await settle(t);
    expect(find.text('/scan'), findsOneWidget);
  });

  testWidgets('what is no command stands in the box', (t) async {
    await ready();
    await show(t);
    await say(t, 'I had a lovely day.');
    expect(box(t), 'I had a lovely day.');
    expect(mic.did, ['start', 'stop']);
  });

  testWidgets('a command that is not possible keeps its words', (t) async {
    await ready();
    picker.fails = const AppFailure('no_permission');
    await show(t);
    await say(t, 'Save my location as the lake.');
    // It is chosen on the map then, unless somebody goes back.
    await t.tapAt(const Offset(10, 10));
    await settle(t);
    expect(box(t), '@location lake');
    await toastGoes(t);
  });

  testWidgets('the cross and a silent room do nothing', (t) async {
    await ready();
    await show(t);
    final before = core.now.counts.things;
    await t.tap(button);
    await settle(t);
    await t.tap(find.byIcon(Ph.x));
    await settle(t);
    expect(mic.did, ['start', 'cancel']);
    core.says = [''];
    await t.tap(button);
    await settle(t);
    await levels(t, .1, 75);
    await settle(t);
    expect(find.text('Nothing was heard'), findsOneWidget);
    expect(mic.did, ['start', 'cancel', 'start', 'stop']);
    expect((core.now.counts.things, box(t)), (before, ''));
    await toastGoes(t);
  });

  testWidgets('undo takes the last one away and can bring it back', (t) async {
    await ready();
    await show(t);
    final id = await core.drop(const Drop(text: 'Something wrong'));
    await say(t, 'Undo that.');
    expect(core.story.things[id]!.f['removed'], isNotNull);
    expect(find.textContaining('Removed “Something wrong”'), findsOneWidget);
    await t.tap(find.text('Bring back'));
    await settle(t);
    expect(core.story.things[id]!.f['removed'], isNull);
    await toastGoes(t);
  });

  testWidgets('sums, pins, words for one device, and what was copied', (t) async {
    await ready();
    await show(t);
    await say(t, 'What is 18 percent of 129?');
    expect((await newest()).kind, 'sum');
    await toastGoes(t);
    await say(t, 'Pin that.');
    expect((await newest()).yes('pinned'), isTrue);
    await toastGoes(t);
    final d = core.now.devices.first;
    await say(t, 'Send hello there to ${d.name}.');
    final got = await newest();
    expect((got.text('text'), got.text('to')), ('hello there', d.id));
    await toastGoes(t);
    paste.holds = const Pasted(text: 'copied words');
    await say(t, 'Paste what I copied');
    expect(box(t), 'copied words');
  });

  testWidgets('it shows what can be said', (t) async {
    await ready();
    await show(t);
    await say(t, 'What can I say?');
    expect(find.text('What you can say'), findsOneWidget);
    expect(find.text('Take me home'), findsOneWidget);
  });

  testWidgets('without the model it offers it, or a voice note', (t) async {
    if (core.now.on('speech')) await core.run(const JobOn('speech', on: false));
    await show(t);
    await t.tap(button);
    await settle(t);
    expect(find.text('Small, 57 MB'), findsOneWidget);
    expect(find.text('Large, 641 MB'), findsOneWidget);
    await t.tap(find.text('Large, 641 MB'));
    await settle(t);
    expect(find.textContaining('when you mumble'), findsOneWidget);
    await t.tap(find.text('Download it'));
    await settle(t);
    expect((core.now.on('speech'), core.now.on('ear')), (true, true));
    await toastGoes(t);
    await t.tap(button);
    await settle(t);
    expect(find.textContaining('on its way'), findsOneWidget);
    await t.tap(find.text('Record a voice note'));
    await settle(t);
    expect(find.text('/voice'), findsOneWidget);
    expect(mic.did, isEmpty);
  });

  testWidgets('when the words cannot be read, what was said is kept', (t) async {
    await ready();
    await show(t);
    await t.tap(button);
    await settle(t);
    // The model goes away meanwhile.
    await core.run(const JobOn('speech', on: false));
    await levels(t, .8, 5);
    await t.tap(button);
    await settle(t);
    expect((await newest()).kind, 'voice');
    expect(find.textContaining('kept as a voice note'), findsOneWidget);
    await toastGoes(t);
  });

  testWidgets('no microphone says so', (t) async {
    await ready();
    mic
      ..may = false
      ..refuses = true;
    await show(t);
    await t.tap(button);
    await settle(t);
    expect(find.text('Tell yfme what to do'), findsOneWidget);
    await t.tap(find.text('Go on'));
    await settle(t);
    expect(find.text(const AppFailure('no_permission').text), findsOneWidget);
    expect(find.byKey(const Key('at')), findsNothing);
    await toastGoes(t);
  });

  testWidgets('it stops when nobody sees it, and keeps the words', (t) async {
    await ready();
    await show(t);
    core.says = ['Take a note about'];
    await t.tap(button);
    await settle(t);
    await levels(t, .8, 16);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await settle(t);
    expect(mic.did, ['start', 'cancel']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(box(t), 'Take a note about');
  });

  testWidgets('holding still records a voice note', (t) async {
    await ready();
    await show(t);
    final g = await t.startGesture(t.getCenter(button), kind: PointerDeviceKind.touch);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(find.text('Slide away'), findsOneWidget);
    await g.up();
    await settle(t);
    expect(find.text('Hold it while you speak'), findsOneWidget);
    await toastGoes(t);
  });

  testWidgets('it fits a small phone with large letters', (t) async {
    await ready();
    await show(t, size: const Size(320, 640), text: 1.6);
    core.says = ['Remind me to call the dentist about the appointment on Friday at five'];
    await t.tap(button);
    await settle(t);
    await levels(t, .8, 16);
    expect(t.takeException(), isNull);
    await t.tap(find.byIcon(Ph.x));
    await settle(t);
  });
}
