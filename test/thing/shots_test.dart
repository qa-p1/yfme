import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/system/sound.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/thing/voice.dart';
import 'package:yfme/ui/night.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

/// Pictures to lay beside those of the prototype.
void main() {
  testWidgets('Photo', (t) async {
    const page = Pushed(ThingPage(thing: 'headphones'));
    await shoot(t, 'Photo', page, size: const Size(390, 916), light: false);
    await shoot(t, 'Photo-wide', page, size: const Size(1100, 760), light: false);
  });
  testWidgets('Voice', (t) async {
    final sound = soundProvider.overrideWithValue(FakeSound());
    await shoot(
      t,
      'Voice',
      const Pushed(ThingPage(thing: 'voice')),
      light: false,
      overrides: [sound],
    );
    final mic = FakeRecorder();
    await shoot(
      t,
      'Voice-record',
      const Pushed(Night(child: VoicePage())),
      light: false,
      overrides: [recorderProvider.overrideWithValue(mic)],
      before: () async {
        for (var i = 0; i < 40; i++) {
          mic.hear((i * 37 % 70 + 20) / 100);
        }
        await settle(t);
      },
    );
  });
  testWidgets('File', (t) async {
    const page = Pushed(ThingPage(thing: 'studio'));
    final here = fileOpenerProvider.overrideWithValue(FakeOpener(canShow: false));
    await shoot(t, 'File', page, size: const Size(390, 1059), overrides: [here]);
    await shoot(
      t,
      'File-one',
      const Pushed(ThingPage(thing: 'ticket')),
      dark: false,
      overrides: [here],
    );
  });
}
