import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/ui/qr_card.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakeOpener opener;
  late FakePaste paste;
  late String id;
  setUp(() async {
    core = FakeCore.full()..still();
    opener = FakeOpener();
    paste = FakePaste();
    id = await core.drop(
      const Drop(
        kind: 'contact',
        title: 'Sam Reed',
        text: '+44 555 0100\nsam@example.com\n1 High St, Newcastle',
      ),
    );
  });
  Iterable<dynamic> stand() => [
    fileOpenerProvider.overrideWithValue(opener),
    pasteProvider.overrideWithValue(paste),
    pickerProvider.overrideWithValue(FakePicker()),
  ];
  Future<void> open(WidgetTester t) => pumpScreen(
    t,
    Pushed(ThingPage(thing: id)),
    core: core,
    overrides: stand().toList().cast(),
    size: const Size(390, 1100),
  );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  testWidgets('a tap calls, writes, or shows the way', (t) async {
    core.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));
    await open(t);
    await tap(t, find.text('Call'));
    expect(opener.did.last, 'link tel:+445550100');
    await tap(t, find.text('Message'));
    expect(opener.did.last, 'link sms:+445550100');
    await tap(t, find.text('Mail'));
    expect(opener.did.last, 'link mailto:sam@example.com');
    await tap(t, find.text('Way there'));
    await tap(t, find.text('Google Maps'));
    expect(opener.did.last, contains('destination=1+High+St%2C+Newcastle'));
    await tap(t, button('Copy sam@example.com'));
    expect(paste.got?['text'], 'sam@example.com');
  });

  testWidgets('saved to the contacts, or scanned from here', (t) async {
    await open(t);
    await tap(t, find.text('Save to my contacts'));
    expect(opener.did.last, 'open /tmp/written.vcf');
    await tap(t, find.text('Show a code to scan'));
    final code = t.widget<QrCard>(find.byType(QrCard)).data!;
    expect(code, allOf(contains('FN:Sam Reed'), contains('TEL:+44 555 0100')));
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(
      t,
      () => ThingPage(thing: id),
      core: () => core,
      overrides: stand().toList().cast(),
    );
  });

  testWidgets('picture', (t) async {
    await shoot(t, 'Contact', Pushed(ThingPage(thing: id)), core: core);
  });
}
