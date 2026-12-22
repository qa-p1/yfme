import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/system/sound.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/thing/voice.dart';
import 'package:yfme/ui/night.dart';
import 'package:yfme/ui/sound_wave.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakeRecorder mic;
  late FakeSound sound;
  setUp(() {
    core = FakeCore.full()..still();
    mic = FakeRecorder();
    sound = FakeSound();
  });

  Future<void> show(WidgetTester t, Widget page) => pumpScreen(
    t,
    page,
    core: core,
    overrides: [recorderProvider.overrideWithValue(mic), soundProvider.overrideWithValue(sound)],
  );
  Finder round(String label) => find.byWidgetPredicate((w) => w is RoundButton && w.label == label);
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<Thing> newest() async => (await core.things(const Query(), limit: 1)).things.single;

  group('recording', () {
    const page = Pushed(Night(child: VoicePage()));

    testWidgets('begins at once, pauses, and is kept', (t) async {
      await show(t, page);
      expect(mic.did, ['start']);
      mic.hear(.8);
      await settle(t);
      expect(t.widget<SoundWave>(find.byType(SoundWave)).levels.last, .8);
      await tap(t, round('Pause'));
      expect(find.text('Paused'), findsOneWidget);
      await tap(t, round('Go on'));
      await tap(t, round('Stop and keep'));
      expect(mic.did, ['start', 'pause', 'resume', 'stop']);
      expect((await newest()).kind, 'voice');
      expect(find.text('the page before'), findsOneWidget);
    });

    testWidgets('its words come while it goes on, when the model is there', (t) async {
      await show(t, page);
      expect(find.text('Listening'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(find.text('Call the dentist on Friday.'), findsOneWidget);
      await tap(t, round('Throw away'));
    });

    testWidgets('a microphone that is not allowed yet is explained first', (t) async {
      mic.may = false;
      await show(t, page);
      expect(mic.did, isEmpty);
      await tap(t, find.text('Not now'));
      expect(find.text('Tap the microphone and speak'), findsOneWidget);
      await tap(t, round('Record'));
      await tap(t, find.text('Go on'));
      expect(mic.did, ['start']);
      await tap(t, round('Stop and keep'));
    });

    testWidgets('a refused microphone says so and can be tried again', (t) async {
      mic.refuses = true;
      await show(t, page);
      expect(find.byType(SnackBar), findsOneWidget);
      mic.refuses = false;
      await tap(t, round('Record'));
      expect(mic.did, ['start']);
      await tap(t, round('Stop and keep'));
    });

    testWidgets('a short one is thrown away, going by itself keeps it', (t) async {
      final before = (await newest()).id;
      await show(t, page);
      await tap(t, round('Throw away'));
      expect(mic.did, ['start', 'cancel']);
      expect((await newest()).id, before);
      await show(t, page);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      expect(mic.did.last, 'stop');
      expect((await newest()).kind, 'voice');
    });
  });

  group('hearing', () {
    const page = ThingPage(thing: 'voice');

    testWidgets('plays where it was stopped, and the words follow', (t) async {
      await show(t, page);
      expect(find.text('Car and dentist'), findsOneWidget);
      expect(find.text('0:16'), findsOneWidget);
      expect(find.text('of 0:38'), findsOneWidget);
      await tap(t, round('Play'));
      expect(sound.now.value.at, const Duration(seconds: 16));
      Color of(String text) => t.widget<Text>(find.textContaining(text)).style!.color!;
      expect(of('cabin Wi-Fi'), isNot(of('Ask Sam')));
      await tap(t, find.textContaining('Ask Sam'));
      expect(sound.now.value.at, Duration.zero);
      final first = of('Ask Sam');
      sound.now.value = sound.now.value.copyWith(at: const Duration(seconds: 12));
      await settle(t);
      expect(of('cabin Wi-Fi'), first);
      await tap(t, round('Back 10 seconds'));
      expect(sound.now.value.at, const Duration(seconds: 2));
      await tap(t, round('Pause'));
      expect((await core.thing('voice'))!.f['played'], 2000);
    });

    testWidgets('its speed goes from 1 to 2 and round again', (t) async {
      await show(t, page);
      final seen = <double>[];
      for (var i = 0; i < 4; i++) {
        await tap(
          t,
          find.byWidgetPredicate((w) => w is RoundButton && w.label.startsWith('Speed')),
        );
        seen.add(sound.now.value.speed);
      }
      expect(seen, [1.25, 1.5, 2, 1]);
    });

    testWidgets('a place in the wave, and a place in the address', (t) async {
      await show(t, page);
      await t.tapAt(t.getCenter(find.byType(SoundWave)));
      await settle(t);
      expect(sound.now.value.at.inSeconds, closeTo(19, 1));
      sound = FakeSound();
      await show(t, const ThingPage(thing: 'voice', ms: 9000));
      expect(sound.now.value.at, const Duration(seconds: 9));
      expect(sound.now.value.playing, isTrue);
    });

    testWidgets('a time that was found becomes a reminder', (t) async {
      await show(t, page);
      expect(find.text('Found: book the dentist, tomorrow'), findsOneWidget);
      await tap(t, find.text('Add'));
      expect(find.text('/remind?text=book+the+dentist+before+Friday'), findsOneWidget);
    });

    testWidgets('without words it says what helps', (t) async {
      await core.run(const SetField('voice', 'said', null));
      await core.run(const Setting('speech', false));
      await show(t, page);
      await tap(t, find.text('Turn speech into words'));
      expect(find.text('/settings'), findsOneWidget);
    });
  });

  testWidgets('fits everywhere', (t) async {
    const sizes = [Size(320, 640), Size(390, 844), Size(1100, 700)];
    final all = [recorderProvider.overrideWithValue(mic), soundProvider.overrideWithValue(sound)];
    for (final id in ['voice', 'landlord']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        overrides: all,
        sizes: sizes,
      );
    }
    await everywhere(
      t,
      () => const Night(child: VoicePage()),
      overrides: all,
      sizes: sizes,
    );
    expect(find.byIcon(Ph.trash), findsOneWidget);
  });
}
