import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/more/scan_code.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/scanner.dart';
import 'package:yfme/ui/night.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakeOpener opener;
  late FakePaste paste;
  late FakeScanner scanner;
  setUp(() {
    core = FakeCore.full()..still();
    opener = FakeOpener();
    paste = FakePaste();
    scanner = FakeScanner();
  });
  List<dynamic> stand() => [
    fileOpenerProvider.overrideWithValue(opener),
    pasteProvider.overrideWithValue(paste),
    pickerProvider.overrideWithValue(FakePicker()),
    scannerProvider.overrideWithValue(scanner),
  ];
  Future<void> see(WidgetTester t, String code) async {
    await pumpScreen(
      t,
      const Pushed(Night(child: ScanCodePage())),
      core: core,
      overrides: stand().cast(),
    );
    scanner.code(code);
    await settle(t);
  }

  Future<Thing> kept(WidgetTester t) async {
    await t.tap(find.text('Drop it'));
    await settle(t);
    expect(find.text('/chat'), findsOneWidget);
    return (await core.things(const Query(), limit: 1)).things.single;
  }

  testWidgets('nothing opens by itself: a link is shown first', (t) async {
    await see(t, 'https://cafe.example/menu');
    expect(find.text('cafe.example'), findsOneWidget);
    expect(opener.did, isEmpty);
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(opener.did.single, 'link https://cafe.example/menu');
    await t.tap(find.text('Scan another'));
    await settle(t);
    expect(find.text('Open it'), findsNothing);
  });

  testWidgets('each sort is kept as what it is', (t) async {
    await see(t, 'WIFI:T:WPA;S:Cafe;P:latte;;');
    await t.tap(find.text('Copy the password'));
    await settle(t);
    expect(paste.got?['text'], 'latte');
    var got = await kept(t);
    expect((got.kind, got.title), ('code', 'Cafe'));
    await see(t, 'BEGIN:VCARD\nFN:Sam Reed\nTEL:5550100\nEND:VCARD');
    got = await kept(t);
    expect((got.kind, got.title, got.words), ('contact', 'Sam Reed', '5550100'));
    await see(t, 'geo:54.97,-1.61');
    got = await kept(t);
    expect((got.kind, got.place!.lat), ('place', 54.97));
    await see(t, '5012345678900');
    expect((await kept(t)).words, '5012345678900');
  });

  testWidgets('the code of another yfme leads to adding it', (t) async {
    await see(t, 'https://qa-p1.github.io/yfme/#p=abc');
    expect(find.text('Drop it'), findsNothing);
    await t.tap(find.text('Add a device'));
    await settle(t);
    expect(find.text('/pair'), findsOneWidget);
  });

  testWidgets('without a camera it says what helps', (t) async {
    await pumpScreen(
      t,
      const Pushed(Night(child: ScanCodePage())),
      core: core,
      overrides: stand().cast(),
    );
    scanner.problem(ScanProblem.refused);
    await settle(t);
    expect(find.text('yfme may not use the camera'), findsOneWidget);
  });

  testWidgets('fits everywhere', (t) async {
    await everywhere(t, ScanCodePage.new, overrides: stand().cast());
  });

  testWidgets('pictures', (t) async {
    await shoot(
      t,
      'Scan-code',
      const Pushed(Night(child: ScanCodePage())),
      light: false,
      overrides: stand().cast(),
    );
  });
}
