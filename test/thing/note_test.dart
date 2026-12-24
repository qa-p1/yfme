import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/map_tiles.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/passing.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/thing/draw/board.dart';
import 'package:yfme/thing/note.dart';
import 'package:yfme/thing/note/line_field.dart';
import 'package:yfme/thing/thing_page.dart';
import 'package:yfme/ui/pen_canvas.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakePicker picker;
  late FakeOpener opener;
  late FakePaste paste;
  late FakePassing passing;
  late FakePlaces places;
  setUp(() {
    core = FakeCore.full()..still();
    picker = FakePicker();
    opener = FakeOpener();
    paste = FakePaste();
    passing = FakePassing();
    places = FakePlaces();
  });

  List<Override> stand() => [
    pickerProvider.overrideWithValue(picker),
    fileOpenerProvider.overrideWithValue(opener),
    pasteProvider.overrideWithValue(paste),
    passingProvider.overrideWithValue(passing),
    placesProvider.overrideWithValue(places),
    sheetPictureProvider.overrideWithValue((_) async => const [1, 2, 3]),
    mapTilesProvider.overrideWithValue(FakeTiles.new),
  ];
  Future<void> show(WidgetTester t, Widget page, {Size size = const Size(390, 900)}) =>
      pumpScreen(t, Pushed(page), core: core, size: size, overrides: stand());
  Future<void> open(WidgetTester t, String id) => show(t, ThingPage(thing: id));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Finder field(String words) => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        w.controller is LineController &&
        (w.controller! as LineController).words == words,
  );
  Future<void> write(WidgetTester t, Finder f, String words, {int? cursor}) async {
    await t.showKeyboard(f);
    final text = '\u200B$words';
    t.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: cursor == null ? text.length : cursor + 1),
      ),
    );
    await t.pump();
  }

  Future<List<Map<String, Object?>>> lines(String id) async {
    final f = (await core.thing(id))!.f;
    return [
      for (final e in f.entries)
        if (e.key.startsWith('p/')) object(e.value),
    ]..sort((a, b) => str(a['o']).compareTo(str(b['o'])));
  }

  testWidgets('Note', (t) async {
    await shoot(t, 'Note', const Pushed(ThingPage(thing: 'cabinnote')), overrides: stand());
  });

  testWidgets('pictures of a place and of a Wi-Fi', (t) async {
    await shoot(t, 'Place', const Pushed(ThingPage(thing: 'parked')), overrides: stand());
    await shoot(
      t,
      'Place-pin',
      const Pushed(ThingPage(thing: 'parked')),
      dark: false,
      overrides: stand(),
      before: () => tap(t, find.text('Move the pin')),
    );
    final phone = FakeCore.full()..still();
    phone.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));
    await shoot(
      t,
      'Place-maps',
      const Pushed(ThingPage(thing: 'parked')),
      light: false,
      core: phone,
      overrides: stand(),
      before: () => tap(t, find.text('Show me the way')),
    );
    final id = await core.drop(
      const Drop(kind: 'code', title: 'Guests', text: 'WIFI:T:WPA;S:Guests;P:open sesame;;'),
    );
    await shoot(
      t,
      'Wifi',
      Pushed(ThingPage(thing: id)),
      core: core,
      overrides: stand(),
    );
  });

  testWidgets('writing is saved, and Enter goes on in the list', (t) async {
    await open(t, 'cabinnote');
    await write(t, field('Card games'), 'Card games\n');
    await settle(t);
    expect(field(''), findsOneWidget);
    await write(t, field(''), 'Tea');
    await settle(t);
    final all = await lines('cabinnote');
    expect(
      [for (final l in all.where((l) => l['t'] == 'check')) l['s']],
      ['Sleeping bags', 'Torch and batteries', 'Firewood', 'Card games', 'Tea'],
    );
    await tap(t, button('Undo'));
    await tap(t, button('Undo'));
    expect(field('Tea'), findsNothing);
    expect((await lines('cabinnote')).where((l) => l['t'] == 'check'), hasLength(4));
    await tap(t, button('Redo'));
    expect((await lines('cabinnote')).where((l) => l['t'] == 'check'), hasLength(5));
  });

  testWidgets('a tick, and the delete key at the start of a line', (t) async {
    await open(t, 'cabinnote');
    await tap(t, find.byWidgetPredicate((w) => w is YfPress && w.label == 'Firewood'));
    expect((await lines('cabinnote')).firstWhere((l) => l['s'] == 'Firewood')['done'], isTrue);
    final f = field('Firewood');
    await t.showKeyboard(f);
    t.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'Firewood', selection: TextSelection.collapsed(offset: 0)),
    );
    await settle(t);
    expect((await lines('cabinnote')).firstWhere((l) => l['s'] == 'Firewood')['t'], 'p');
    await t.showKeyboard(field('Firewood'));
    t.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'Firewood', selection: TextSelection.collapsed(offset: 0)),
    );
    await settle(t);
    expect(field('Torch and batteriesFirewood'), findsOneWidget);
  });

  testWidgets('what another device writes comes in, and the cursor stays with its words', (
    t,
  ) async {
    await open(t, 'cabinnote');
    const first = 'Bring the big pot. Sam has the keys, meet at the bakery at eight.';
    await t.showKeyboard(field(first));
    final c = t.widget<TextField>(field(first)).controller! as LineController;
    c.selection = const TextSelection.collapsed(offset: 1 + 19);
    await t.pump();
    final p = object((await core.thing('cabinnote'))!.f['p/a']);
    await core.run(SetField('cabinnote', 'p/a', {...p, 's': 'Please. $first'}));
    await core.run(
      const SetField('cabinnote', 'p/d', {
        'o': 'd',
        't': 'check',
        's': 'Dry firewood',
        'done': true,
      }),
    );
    await settle(t);
    expect(c.words, 'Please. $first');
    expect(c.at.start, 19 + 8);
    expect(field('Dry firewood'), findsOneWidget);
    // While a line is written, the others still change.
    await write(t, field('Please. $first'), 'Mine');
    await core.run(
      const SetField('cabinnote', 'p/e', {'o': 'e', 't': 'check', 's': 'Cards', 'done': false}),
    );
    await settle(t);
    expect(field('Mine'), findsOneWidget);
    expect(field('Cards'), findsOneWidget);
    expect((await lines('cabinnote')).first['s'], 'Mine');
  });

  testWidgets('bold, headings, lists and links from the buttons', (t) async {
    await open(t, 'dough');
    const words = '500 g flour, 325 g water, 10 g salt, a pinch of yeast';
    await t.showKeyboard(field(words));
    final c = t.widget<TextField>(field(words)).controller! as LineController;
    c.selection = const TextSelection(baseOffset: 1, extentOffset: 12);
    await t.pump();
    await tap(t, button('Bold'));
    var l = (await lines('dough')).single;
    expect(l['b'], [
      [0, 11],
    ]);
    c.selection = const TextSelection(baseOffset: 14, extentOffset: 25);
    await t.pump();
    await tap(t, button('Link'));
    await t.enterText(find.widgetWithText(TextField, 'Address'), 'no address');
    await tap(t, find.text('Put it in'));
    expect(find.textContaining('Write an address'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Address'), 'water.example');
    await tap(t, find.text('Put it in'));
    l = (await lines('dough')).single;
    expect(l['l'], [
      [13, 24, 'https://water.example'],
    ]);
    expect(l['s'], words);
    await tap(t, button('Open the link'));
    expect(opener.did.single, 'link https://water.example');
    for (final (label, kind) in [
      ('Heading', 'h'),
      ('List', 'bullet'),
      ('Numbers', 'num'),
      ('Quote', 'quote'),
      ('Checklist', 'check'),
      ('Code', 'code'),
    ]) {
      await tap(t, button(label));
      expect((await lines('dough')).single['t'], kind, reason: label);
    }
    await tap(t, button('Code'));
    expect((await lines('dough')).single['t'], 'p');
  });

  testWidgets('bold is switched on before the letters', (t) async {
    await open(t, 'dough');
    await t.showKeyboard(find.byType(TextField).at(1));
    await t.pump();
    await tap(t, button('Bold'));
    const words = '500 g flour, 325 g water, 10 g salt, a pinch of yeast';
    await write(t, field(words), '$words!');
    await write(t, field('$words!'), '$words!!');
    await settle(t);
    expect((await lines('dough')).single['b'], [
      [words.length, words.length + 2],
    ]);
  });

  testWidgets('pictures, files, tables', (t) async {
    await open(t, 'cabinnote');
    picker.picks = const [DropFile(path: 'fake:/house/a.jpg')];
    await tap(t, button('Add picture'));
    picker.picks = const [DropFile(path: '/home/me/List.pdf')];
    await tap(t, button('Attach'));
    expect(picker.did, ['photos', 'files']);
    expect(passing.did, hasLength(2), reason: 'the own files of a person are copied, not taken');
    var all = await lines('cabinnote');
    expect([for (final l in all) l['t']], containsAllInOrder(['file', 'img', 'file']));
    expect(object(all.where((l) => l['t'] == 'file').last['file'])['name'], 'List.pdf');
    await tap(t, find.text('Booking.pdf'));
    expect(opener.did.last, startsWith('link '));
    await tap(t, button('Table'));
    expect(find.byType(Table), findsOneWidget);
    await t.enterText(
      find.descendant(of: find.byType(Table), matching: find.byType(TextField)).first,
      'Who',
    );
    await settle(t);
    all = await lines('cabinnote');
    expect(all.firstWhere((l) => l['t'] == 'table')['rows'], [
      ['Who', ''],
      ['', ''],
    ]);
    await tap(t, find.descendant(of: find.byType(Table), matching: find.byType(TextField)).first);
    await tap(t, button('Add a row'));
    await tap(t, button('Add a column'));
    await tap(t, button('Take out this row'));
    all = await lines('cabinnote');
    expect(all.firstWhere((l) => l['t'] == 'table')['rows'], [
      ['', '', ''],
      ['', '', ''],
    ]);
    await tap(t, button('Take out the table'));
    expect(find.byType(Table), findsNothing);
    // Held, a file can be moved and taken out.
    await t.longPress(find.text('Booking.pdf'));
    await settle(t);
    await tap(t, find.text('Move it up'));
    expect([for (final l in await lines('cabinnote')) l['t']].indexOf('file'), 5);
    await t.longPress(find.text('Booking.pdf'));
    await settle(t);
    await tap(t, find.text('Take it out of the note'));
    expect(find.text('Booking.pdf'), findsNothing);
  });

  testWidgets('a drawing keeps its lines and is changed later', (t) async {
    await open(t, 'cabinnote');
    await tap(t, button('Draw'));
    await t.drag(find.byType(PenCanvas), const Offset(60, 40));
    await settle(t);
    await tap(t, find.text('Keep'));
    var l = (await lines('cabinnote')).lastWhere((l) => l['t'] == 'draw');
    expect(object(l['file'])['name'], 'Drawing.png');
    expect(object(l['lines'])['name'], 'lines.json');
    await tap(t, find.byWidgetPredicate((w) => w is YfPress && w.label == 'Drawing').last);
    expect(find.byType(PenCanvas), findsOneWidget);
    expect(t.widget<PenCanvas>(find.byType(PenCanvas)).sheet.lines, hasLength(1));
    await t.drag(find.byType(PenCanvas), const Offset(-60, 40));
    await settle(t);
    await tap(t, button('Back'));
    await tap(t, find.text('Stay here'));
    await tap(t, find.text('Keep'));
    l = (await lines('cabinnote')).lastWhere((l) => l['t'] == 'draw');
    await tap(t, find.byWidgetPredicate((w) => w is YfPress && w.label == 'Drawing').last);
    expect(t.widget<PenCanvas>(find.byType(PenCanvas)).sheet.lines, hasLength(2));
    await tap(t, button('Back'));
    expect(find.byType(PenCanvas), findsNothing, reason: 'nothing changed, nothing asked');
    expect(l['s'], '');
  });

  testWidgets('a new one is dropped with its first words, an empty one never', (t) async {
    final before = core.now.counts.things;
    await show(t, const NotePage());
    await settle(t);
    await show(t, const NotePage());
    expect(core.now.counts.things, before);
    await write(t, field('').last, 'Ask Sam');
    await settle(t);
    await write(t, field('Ask Sam'), 'Ask Sam about the car');
    // It goes before the last letters were saved.
    await show(t, const Text('elsewhere'));
    final made = (await core.things(const Query(), limit: 1)).things.single;
    expect((made.kind, core.now.counts.things), ('note', before + 1));
    expect((await lines(made.id)).single['s'], 'Ask Sam about the car');
  });

  testWidgets('a text stays a text, a list a list', (t) async {
    await open(t, 'wifi');
    await write(t, field('Wi-Fi at the cabin: pinecone-742'), 'Wi-Fi: pinecone-742');
    await settle(t);
    var x = (await core.thing('wifi'))!;
    expect((x.kind, x.words), ('text', 'Wi-Fi: pinecone-742'));
    await open(t, 'shopping');
    await tap(t, find.byWidgetPredicate((w) => w is YfPress && w.label == 'Basil'));
    await tap(t, find.text('Add a line'));
    await write(t, field(''), 'Olives');
    await settle(t);
    x = (await core.thing('shopping'))!;
    expect((x.kind, x.words), ('list', 'Tomatoes\nBasil\nPasta\nOlives'));
    expect(x.yes(tickLines('Basil').first.$1), isTrue);
    await tap(t, find.text('Take out what is done'));
    expect((await core.thing('shopping'))!.words, 'Pasta\nOlives');
    await tap(t, find.text('Undo'));
    expect((await core.thing('shopping'))!.words, 'Tomatoes\nBasil\nPasta\nOlives');
  });

  testWidgets('its other buttons, and one that waits for its day', (t) async {
    await open(t, 'cabinnote');
    await tap(t, button('Pin'));
    expect((await core.thing('cabinnote'))!.pinned, isTrue);
    await tap(t, button('More'));
    expect(find.text('/hold/cabinnote'), findsOneWidget);
    await open(t, 'letter');
    expect(find.text('It opens on 1 January 2027'), findsOneWidget);
    expect(field('Did you go to the sea?'), findsNothing);
    await tap(t, find.text('Read it now'));
    expect(field('Did you go to the sea?'), findsOneWidget);
  });

  testWidgets('a sum, code, a reminder, a place and a copy', (t) async {
    await open(t, 'sum');
    expect(find.text('23.22'), findsOneWidget);
    await t.enterText(find.byType(TextField), '10% of 50');
    await settle(t);
    final x = (await core.thing('sum'))!;
    expect((x.words, object(x.f['answer'])['text']), ('10% of 50', '5'));
    await tap(t, find.text('Copy the answer'));
    expect(paste.got?['text'], '5');
    await open(t, 'stash');
    await tap(t, find.text('Copy the code'));
    expect(paste.got?['text'], 'git stash pop');
    await open(t, 'dentist');
    expect(find.text('Friday, 9:30'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Dentist, with Sam');
    await settle(t);
    expect((await core.thing('dentist'))!.remind!.text, 'Dentist, with Sam');
    await tap(t, find.text('Done'));
    await tap(t, find.text('Not done yet'));
    expect((await core.thing('dentist'))!.yes('remind_done'), isFalse);
    await tap(t, find.text('Car and dentist'));
    expect(find.text('/thing/voice'), findsOneWidget);
    await open(t, 'dentist');
    await tap(t, find.text('Friday, 9:30'));
    expect(find.text('/remind?thing=dentist'), findsOneWidget);
    await open(t, 'parked');
    await open(t, 'copy1');
    expect(find.text('Copied today on Desk PC in Mail'), findsOneWidget);
    await tap(t, find.text('Copy it'));
    expect(paste.got?['text'], contains('bakery'));
  });

  testWidgets('a place opens in the maps that were chosen, for once or for good', (t) async {
    core.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.iphone)));
    await open(t, 'parked');
    await tap(t, find.text('Show me the way'));
    for (final app in ['Apple Maps', 'Google Maps', 'Waze', 'OpenStreetMap']) {
      expect(find.text(app), findsOneWidget);
    }
    await tap(t, find.text('Google Maps'));
    expect(opener.did.last, contains('google.com/maps/dir/?api=1&destination=54.9743%2C-1.6087'));
    // The one that was picked stays.
    expect(core.now.settings['maps'], 'google');
    await core.run(const Setting('maps', null));
    await settle(t);
    await tap(t, find.text('Show me the way'));
    await tap(t, find.text('Always use the one I pick'));
    await tap(t, find.text('Apple Maps'));
    expect(core.now.settings['maps'], isNull);
    await core.run(const Setting('maps', 'apple'));
    await settle(t);
    // From now on it opens at once.
    opener.did.clear();
    await tap(t, find.text('Show me the way'));
    expect(opener.did.single, contains('maps.apple.com/directions'));
    await tap(t, find.text('See on a map'));
    expect(opener.did.last, contains('maps.apple.com/place'));
    await tap(t, find.text('Use other maps'));
    await tap(t, find.text('Waze'));
    expect(opener.did.last, contains('waze.com/ul'));
    // That was for once.
    expect(core.now.settings['maps'], 'apple');
  });

  testWidgets('a place is copied with a link, and its pin can be moved', (t) async {
    await open(t, 'parked');
    await tap(t, find.text('Copy'));
    expect(paste.got?['text'], contains('google.com/maps/search/?api=1&query=54.9743,-1.6087'));
    await tap(t, find.text('Move the pin'));
    places.moved!((lat: 55, lon: -1.5));
    await settle(t);
    await tap(t, find.text('Save'));
    final got = (await core.thing('parked'))!;
    expect((got.place!.lat, got.place!.lon, got.title), (55, -1.5, 'Parked here'));
  });

  testWidgets('a link of another map sets the pin', (t) async {
    await open(t, 'parked');
    await tap(t, find.text('Move the pin'));
    final link = find.widgetWithText(TextField, 'Or a link from a maps app');
    await t.enterText(link, 'https://www.google.com/maps?q=51.5,-0.12');
    await settle(t);
    await tap(t, button('Find it'));
    expect(find.text('Found it.'), findsOneWidget);
    await t.enterText(link, 'nothing');
    await settle(t);
    await tap(t, button('Find it'));
    expect(find.textContaining('No place is in that'), findsOneWidget);
    await tap(t, find.text('Save'));
    expect((await core.thing('parked'))!.place!.lat, 51.5);
  });

  testWidgets('a Wi-Fi hides its password until it is asked for', (t) async {
    final id = await core.drop(
      const Drop(kind: 'code', title: 'Guests', text: 'WIFI:T:WPA;S:Guests;P:open sesame;;'),
    );
    await open(t, id);
    expect(find.text('Guests'), findsOneWidget);
    expect(find.text('open sesame'), findsNothing);
    await tap(t, button('Show the password'));
    expect(find.text('open sesame'), findsOneWidget);
    await tap(t, find.text('Copy the password'));
    expect(paste.got?['text'], 'open sesame');
    await tap(t, find.text('Change'));
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'new;one');
    await tap(t, find.text('Save'));
    expect((await core.thing(id))!.words, r'WIFI:T:WPA;S:Guests;P:new\;one;;');
    await everywhere(
      t,
      () => ThingPage(thing: id),
      core: () => core,
      overrides: stand(),
    );
  });

  testWidgets('an empty note says what goes where, until something is written', (t) async {
    await pumpScreen(t, const Pushed(NotePage()), core: core, overrides: stand());
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('Write'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'Bread');
    await settle(t);
    expect(find.text('Write'), findsNothing);
    expect(find.text('Title'), findsOneWidget);
    await everywhere(t, () => const NotePage(), overrides: stand());
  });

  testWidgets('a new checklist begins with a line and is kept as a list', (t) async {
    await pumpScreen(t, const Pushed(NotePage(list: true)), core: core, overrides: stand());
    await t.enterText(find.byType(TextField).last, 'Tent');
    await settle(t);
    final got = (await core.things(const Query(), limit: 1)).things.single;
    expect((got.kind, got.words), ('list', 'Tent'));
  });

  testWidgets('the arrow keys go from line to line, and Ctrl Z takes back', (t) async {
    await open(t, 'cabinnote');
    await t.showKeyboard(field('Firewood'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(t.widget<TextField>(field('Card games')).focusNode!.hasFocus, isTrue);
    await write(t, field('Card games'), 'Cards');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(field('Card games'), findsOneWidget);
  });

  testWidgets('fits everywhere', (t) async {
    for (final id in ['cabinnote', 'shopping', 'sum', 'dentist', 'parked', 'copy4']) {
      await everywhere(
        t,
        () => ThingPage(thing: id),
        overrides: stand(),
        sizes: const [Size(320, 640), Size(390, 844), Size(1100, 760)],
      );
    }
  });
}
