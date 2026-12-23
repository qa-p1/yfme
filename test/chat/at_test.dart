import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/chat/at.dart';
import 'package:yfme/chat/at_do.dart';
import 'package:yfme/chat/box.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/places.dart';
import 'package:yfme/system/way_there.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';

void main() {
  group('reading', () {
    test('a command with its words', () {
      void reads(String text, At? what, [String rest = '']) {
        final c = AtCall.of(text);
        expect((c?.what, c?.rest ?? ''), (what, rest), reason: text);
      }

      reads('@location home', At.place, 'home');
      reads('@location', At.place);
      reads('@Reminder call Mum tomorrow', At.remind, 'call Mum tomorrow');
      reads('call Mum @reminder tomorrow at 5', At.remind, 'call Mum tomorrow at 5');
      reads('buy a tent @todo', At.todo, 'buy a tent');
      reads('@list milk\neggs', At.list, 'milk\neggs');
      reads('mail sam@list.com', null);
      reads('meet @sam at 5', null);
      reads('@listing', null);
      reads('no at all', null);
    });

    test('every name leads to one command only', () {
      final all = [for (final a in At.values) ...a.names];
      expect(all.toSet(), hasLength(all.length));
      for (final a in At.values) {
        expect(At.named(a.name), a);
      }
    });

    test('the @ under the cursor', () {
      TextEditingValue v(String t, [int? at]) => TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: at ?? t.length),
      );
      expect(atBeingWritten(v('@'))?.begin, '');
      expect(atBeingWritten(v('x @lo'))?.begin, 'lo');
      expect(atBeingWritten(v('@lo x')), isNull);
      expect(atBeingWritten(v('@lo x', 3))?.begin, 'lo');
      expect(atBeingWritten(v('a@lo')), isNull);
    });

    test('several things in a line', () {
      final (:title, :items) = itemsIn('Camping: tent, torch, and rope');
      expect(title, 'Camping');
      expect(items, ['tent', 'torch', 'rope']);
      expect(itemsIn('milk').items, ['milk']);
      expect(itemsIn('bread and butter').items, ['bread and butter']);
      expect(itemsIn('train 10:30, bus').title, '');
      expect(itemsIn('').items, isEmpty);
    });

    test('a short name is a tag, a sentence is not', () {
      expect(tagOf('Home'), 'home');
      expect(tagOf('Level 3'), 'level 3');
      expect(tagOf('the third row from the door'), isNull);
    });
  });

  group('in the chat', () {
    late FakeCore core;
    late FakePicker picker;
    late FakeOpener opener;
    setUp(() {
      core = FakeCore.full()..still();
      picker = FakePicker();
      opener = FakeOpener();
    });

    Future<void> show(WidgetTester t) => pumpScreen(
      t,
      const Scaffold(
        body: Column(mainAxisAlignment: MainAxisAlignment.end, children: [ChatBox()]),
      ),
      core: core,
      overrides: [
        pickerProvider.overrideWithValue(picker),
        fileOpenerProvider.overrideWithValue(opener),
        placesProvider.overrideWithValue(FakePlaces()),
      ],
    );
    final field = find.byType(TextField);
    Future<void> say(WidgetTester t, String text) async {
      await t.enterText(field, text);
      await settle(t);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
    }

    Future<Thing> newest() async => (await core.things(const Query(), limit: 1)).things.single;
    String written(WidgetTester t) => t.widget<TextField>(field).controller!.text;

    testWidgets('@location home keeps where I am, as Home with its tag', (t) async {
      await show(t);
      await say(t, '@location home');
      final got = await newest();
      expect((got.kind, got.title, got.place!.lat), ('place', 'Home', 54.97));
      expect(got.tags, contains('home'));
      expect(written(t), isEmpty);
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('@location alone asks', (t) async {
      await show(t);
      await say(t, '@location');
      expect(find.text('A place'), findsOneWidget);
      expect(find.text('Drop it'), findsOneWidget);
    });

    testWidgets('without the right to know where, the map is asked, with the name', (t) async {
      picker
        ..may = false
        ..fails = const AppFailure('no_permission');
      await show(t);
      await say(t, '@location home');
      await t.tap(find.text('Choose on the map'));
      await settle(t);
      expect(find.text('Home'), findsOneWidget);
      await t.ensureVisible(find.text('Drop it'));
      await t.tap(find.text('Drop it'));
      await settle(t);
      final got = await newest();
      expect((got.title, got.place), ('Home', null));
    });

    testWidgets('@reminder with a time rings, without one it asks', (t) async {
      await show(t);
      await t.enterText(field, '@reminder call Mum tomorrow at 17:00');
      await settle(t);
      expect(find.text('Tomorrow, 17:00'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      final got = await newest();
      expect((got.kind, got.title), ('event', 'Call Mum'));
      expect(got.remind!.at!.hour, 17);
      await t.pump(const Duration(seconds: 6));
      await t.enterText(field, '@reminder water the plants every day at 8');
      await settle(t);
      expect(find.textContaining('Every day'), findsOneWidget);
      await t.enterText(field, '@reminder buy basil when I get home');
      await settle(t);
      expect(find.text('When I get home'), findsOneWidget);
      await say(t, '@remind call Mum');
      expect(find.text('/remind?text=call+Mum'), findsOneWidget);
    });

    testWidgets('lists, to-dos, shopping and the way there', (t) async {
      await show(t);
      await say(t, '@list Camping: tent, torch');
      var got = await newest();
      expect((got.kind, got.title, got.words), ('list', 'Camping', 'Tent\nTorch'));
      await say(t, '@todo book the train');
      got = await newest();
      expect((got.kind, got.title, got.remind!.at), ('event', 'Book the train', null));
      await say(t, '@shopping oat milk');
      expect(find.text('Added 1 to Shopping'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await core.run(const Setting(mapsSetting, 'google'));
      await say(t, '@directions parked here');
      expect(opener.did.last, contains('54.9743%2C-1.6087'));
      await say(t, '@go Grey Street');
      expect(opener.did.last, contains('destination=Grey+Street'));
    });

    testWidgets('an @ shows what there is, and a tap writes it', (t) async {
      await show(t);
      await t.enterText(field, '@');
      await settle(t);
      expect(find.textContaining('@reminder'), findsOneWidget);
      await t.enterText(field, '@lo');
      await settle(t);
      expect(find.textContaining('@reminder'), findsNothing);
      await t.tap(find.textContaining('@location'));
      await settle(t);
      expect(written(t), '@location ');
      expect(find.text('Where I am'), findsOneWidget);
      // The keyboard stays for the name.
      expect(t.testTextInput.isVisible, isTrue);
    });

    testWidgets('half a name and Enter writes the rest', (t) async {
      await show(t);
      await say(t, '@rem');
      expect(written(t), '@reminder ');
    });

    testWidgets('it can stay plain text, and other @ are left alone', (t) async {
      await show(t);
      await t.enterText(field, '@list of names');
      await settle(t);
      await t.tap(button('Keep it as plain text'));
      await settle(t);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      expect((await newest()).words, '@list of names');
      await say(t, 'ask @sam about it');
      expect((await newest()).words, 'ask @sam about it');
    });

    testWidgets('a device: the next one goes only there', (t) async {
      await show(t);
      await t.enterText(field, 'hi @ipa');
      await settle(t);
      await t.tap(find.textContaining('@iPad'));
      await settle(t);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      final got = await newest();
      expect((got.words.trim(), got.f['to']), ('hi', 'ipad'));
    });

    testWidgets('fits everywhere', (t) async {
      for (final text in ['@', '@location home', '@reminder']) {
        await everywhere(t, () => _With(text));
      }
    });

    testWidgets('pictures', (t) async {
      await shoot(t, 'At', const _With('@'));
      await shoot(t, 'At-call', const _With('@reminder call Mum tomorrow at 17:00'), dark: false);
    });
  });
}

class _With extends StatefulWidget {
  const _With(this.text);
  final String text;
  @override
  State<_With> createState() => _WithState();
}

class _WithState extends State<_With> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void visit(Element e) {
        if (e.widget case final TextField f) f.controller!.text = widget.text;
        e.visitChildren(visit);
      }

      context.visitChildElements(visit);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SafeArea(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [ChatBox()]),
      ),
    ),
  );
}
