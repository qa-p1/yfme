import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/chat.dart';
import 'package:yfme/chat/first.dart';
import 'package:yfme/chat/kinds.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/system/sound.dart';

import '../support/checks.dart';
import '../support/pump.dart';
import '../support/stand_ins.dart';

void main() {
  late FakeCore core;
  late FakeRecorder mic;
  late FakePaste paste;
  late FakeSound sound;
  late FakeOpener opener;

  setUp(() {
    core = FakeCore.full();
    mic = FakeRecorder();
    paste = FakePaste();
    sound = FakeSound();
    opener = FakeOpener();
  });

  List<Object> stand() => [
    recorderProvider.overrideWithValue(mic),
    pasteProvider.overrideWithValue(paste),
    soundProvider.overrideWithValue(sound),
    fileOpenerProvider.overrideWithValue(opener),
  ];

  Future<void> show(WidgetTester t, {Size size = const Size(390, 844), Widget? screen}) =>
      pumpScreen(t, screen ?? const ChatPage(), core: core, size: size, overrides: stand().cast());

  Future<List<Thing>> newest([int n = 1]) async =>
      (await core.things(const Query(), limit: n)).things;
  Thing at(String id) => core.story.things[id]!;

  group('the welcome', () {
    testWidgets('Start sets yfme up and opens the empty chat', (t) async {
      core = FakeCore.empty()..still();
      await show(t, screen: const WelcomePage());
      await t.tap(find.text('Start'));
      await settle(t);
      expect(core.now.setUp, isTrue);
      expect(find.text('/first'), findsOneWidget);
    });

    testWidgets('another device leads to pairing', (t) async {
      core = FakeCore.empty()..still();
      await show(t, screen: const WelcomePage());
      await t.tap(find.text('I use yfme on another device'));
      await settle(t);
      expect(find.text('/pair'), findsOneWidget);
    });

    testWidgets('fits everywhere', (t) => everywhere(t, WelcomePage.new, core: FakeCore.empty));
  });

  group('the first thing', () {
    setUp(() => core = FakeCore.empty());

    testWidgets('each way begins somewhere', (t) async {
      for (final (label, to) in [
        ('Add photos', '/drop?way=photos'),
        ('Write a note', '/note'),
        ('Bring in old chats', '/backup?tab=bring'),
        ('Add your computer', '/pair'),
      ]) {
        await show(t, screen: const FirstPage());
        await t.tap(find.text(label));
        await settle(t);
        expect(find.text(to), findsOneWidget);
      }
      await show(t, screen: const FirstPage());
      await t.tap(find.text('Share a reel'));
      await settle(t);
      expect(find.text('Show me the list of apps'), findsOneWidget);
    });

    testWidgets('a way goes when it is done, and all after the third thing', (t) async {
      await show(t);
      expect(find.text('Drop your first thing'), findsOneWidget);
      await core.drop(const Drop(text: 'Hello me'));
      await settle(t);
      expect(find.text('Hello me'), findsOneWidget);
      expect(find.text('Drop your first thing'), findsNothing);
      expect(find.text('Write a note'), findsNothing);
      expect(find.text('Add photos'), findsOneWidget);
      await core.drop(const Drop(text: 'two'));
      await core.drop(const Drop(text: 'three'));
      await settle(t);
      expect(find.text('Add photos'), findsNothing);
      expect(find.text('Hello me'), findsOneWidget);
    });

    testWidgets('fits everywhere', (t) => everywhere(t, FirstPage.new, core: FakeCore.empty));
  });

  group('the drop box', () {
    final field = find.byType(TextField);

    testWidgets('Enter drops at once and the new thing is in view', (t) async {
      await show(t);
      await t.enterText(field, 'Milk and bread');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect((await newest()).single.words, 'Milk and bread');
      expect(t.widget<TextField>(field).controller!.text, '');
      expect(find.text('Milk and bread').hitTestable(), findsOneWidget);
      // The field keeps the cursor for the next one.
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });

    testWidgets('so do the key of the phone and the arrow', (t) async {
      await show(t);
      await t.enterText(field, 'one');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await settle(t);
      await t.enterText(field, 'two');
      await t.pump();
      await t.tap(find.byIcon(Ph.arrowUp));
      await settle(t);
      expect([for (final x in await newest(2)) x.words], ['two', 'one']);
    });

    testWidgets('Shift Enter begins a new line', (t) async {
      await show(t);
      await t.enterText(field, 'one');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
      expect(t.widget<TextField>(field).controller!.text, 'one\n');
    });

    testWidgets('a link is saved like a shared one, a sum says its answer', (t) async {
      await show(t);
      await t.enterText(field, 'https://www.instagram.com/reel/Cxyz/');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect((await newest()).single.kind, 'reel');
      expect(find.text('Saving it now'), findsOneWidget);
      await t.enterText(field, '12 * 4');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(find.text('48'), findsOneWidget);
    });

    testWidgets('pasting puts text in the box, and pictures and files in the chat', (t) async {
      await show(t);
      paste.holds = const Pasted(text: 'copied');
      await t.tap(find.byIcon(Ph.clipboardText));
      await settle(t);
      expect(t.widget<TextField>(field).controller!.text, 'copied');
      paste.holds = const Pasted(files: [DropFile(path: '/tmp/a.png')]);
      await t.sendKeyDownEvent(LogicalKeyboardKey.control);
      await t.tap(field);
      await t.sendKeyEvent(LogicalKeyboardKey.keyV);
      await t.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(t);
      expect((await newest()).single.kind, 'photo');
      paste.holds = const Pasted();
      await t.tap(find.byIcon(Ph.clipboardText));
      await settle(t);
      expect(find.text('Nothing is copied on this device'), findsOneWidget);
    });

    testWidgets('the microphone records while it is held', (t) async {
      await show(t);
      final g = await t.startGesture(t.getCenter(find.byIcon(Ph.microphone).last));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      mic.hear(.5);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(YfLive), findsOneWidget);
      await g.up();
      await settle(t);
      expect(mic.did, ['start', 'stop']);
      expect((await newest()).single.kind, 'voice');
    });

    testWidgets('sliding away throws the recording away', (t) async {
      final before = core.now.counts.of('voice');
      await show(t);
      final g = await t.startGesture(t.getCenter(find.byIcon(Ph.microphone).last));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      await g.moveBy(const Offset(-120, 0));
      await t.pump();
      expect(find.text('Let go to throw it away'), findsOneWidget);
      await g.up();
      await settle(t);
      expect(mic.did, ['start', 'cancel']);
      expect(core.now.counts.of('voice'), before);
    });

    testWidgets('it says why before it asks for the microphone', (t) async {
      mic.may = false;
      await show(t);
      await t.longPress(find.byIcon(Ph.microphone).last);
      await settle(t);
      expect(find.text('Record your voice'), findsOneWidget);
      mic.refuses = true;
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(find.text(const AppFailure('no_permission').text), findsOneWidget);
    });

    testWidgets('its buttons lead on', (t) async {
      for (final (icon, to) in [(Ph.plus, '/drop'), (Ph.microphone, '/voice')]) {
        await show(t);
        await t.tap(find.byIcon(icon).last);
        await settle(t);
        expect(find.text(to), findsOneWidget);
      }
      await show(t);
      await t.longPress(find.byIcon(Ph.clipboardText));
      await settle(t);
      expect(find.text('/clipboard'), findsOneWidget);
    });
  });

  group('the chat', () {
    testWidgets('its head leads on', (t) async {
      for (final (what, to) in [
        (find.text('4 devices'), '/devices'),
        (find.byIcon(Ph.squaresFour), '/menu'),
        (find.text('Search everything'), '/search'),
      ]) {
        await show(t);
        await t.tap(what);
        await settle(t);
        expect(find.text(to), findsOneWidget);
      }
    });

    testWidgets('a chip shows one kind only', (t) async {
      await show(t);
      await t.tap(find.text('Reels'));
      await settle(t);
      expect(find.text('Holiday videos'), findsNothing);
      expect(find.text('One-pot tomato pasta, 15 minutes'), findsOneWidget);
      // A chip without anything on it says so.
      core = FakeCore.empty()..still();
      await core.drop(const Drop(text: 'x'));
      await show(t);
      await t.tap(find.text('Photos'));
      await settle(t);
      expect(find.text('No photos yet'), findsOneWidget);
    });

    testWidgets('tap opens, long press opens Hold', (t) async {
      await show(t);
      await t.tap(find.text('For Sunday. Buy basil.'));
      await settle(t);
      expect(find.text('/thing/pasta'), findsOneWidget);
      await show(t);
      await t.longPress(find.text('For Sunday. Buy basil.'));
      await settle(t);
      expect(find.text('/hold/pasta'), findsOneWidget);
    });

    testWidgets('right reminds, left pins', (t) async {
      await show(t);
      await t.drag(find.text('Wi-Fi at the cabin: pinecone-742'), const Offset(-150, 0));
      await settle(t);
      expect(at('wifi').pinned, isTrue);
      expect(find.byIcon(PhFill.pushPin), findsOneWidget);
      // A short pull does nothing.
      await t.drag(find.text('Wi-Fi at the cabin: pinecone-742'), const Offset(-50, 0));
      await settle(t);
      expect(at('wifi').pinned, isTrue);
      await t.drag(find.text('Wi-Fi at the cabin: pinecone-742'), const Offset(150, 0));
      await settle(t);
      expect(find.text('/remind?thing=wifi'), findsOneWidget);
    });

    testWidgets('a file on its way stops and goes on', (t) async {
      await show(t);
      await t.tap(find.byIcon(Ph.pause));
      await settle(t);
      expect(core.now.transfers.first.state, TransferState.paused);
      await t.tap(find.byIcon(Ph.play));
      await settle(t);
      expect(core.now.transfers.first.state, TransferState.moving);
    });

    testWidgets('yesterday opens, and a line is ticked there', (t) async {
      await show(t, size: const Size(390, 2400));
      await t.tap(find.text('Show yesterday'));
      await settle(t);
      await t.tap(find.text('Basil'));
      await settle(t);
      expect(at('shopping').yes(tickLines('Basil').first.$1), isTrue);
      await t.tap(find.text('git stash pop'));
      await settle(t);
      expect(paste.got, {'text': 'git stash pop'});
      expect(find.text('Copied'), findsOneWidget);
    });

    testWidgets('a voice note plays in its place and remembers where it was stopped', (t) async {
      await show(t, screen: Scaffold(body: ChatThing(at('voice'))));
      await t.tap(find.byIcon(PhFill.play));
      await t.pump();
      expect(sound.now.value.at, const Duration(seconds: 16));
      await sound.seek(const Duration(seconds: 20));
      await t.pump();
      await t.tap(find.byIcon(PhFill.pause));
      await settle(t);
      expect(at('voice').f['played'], 20000);
    });

    testWidgets('what could not be saved leads to the sign-in and tries again', (t) async {
      await show(t, screen: Scaffold(body: ChatThing(at('failed'))));
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(at('failed').saveState, 'saving');
      await show(t, screen: Scaffold(body: ChatThing(at('dentist'))));
      expect(find.text('Made from your voice note'), findsOneWidget);
    });

    testWidgets('copies of an hour are one line when wanted', (t) async {
      await show(t);
      expect(find.text('Copied on iPad'), findsNothing);
      await core.run(const Setting('clip_lines', true));
      await show(t, size: const Size(390, 1600));
      expect(find.text('Copied on iPad'), findsOneWidget);
      await t.tap(find.text('Copied on iPad'));
      await settle(t);
      expect(find.text('/clipboard'), findsOneWidget);
    });

    testWidgets('it says when the disk is full', (t) async {
      core.become((s) => s.copyWith(problem: 'disk_full'));
      await show(t);
      await t.tap(find.text('Free up space'));
      await settle(t);
      expect(find.text('/storage'), findsOneWidget);
    });

    testWidgets('it says that there is one copy of everything, until it was read', (t) async {
      await show(t);
      expect(find.textContaining('on this device only'), findsNothing);
      await core.run(const Setting('note', 'one_copy'));
      await settle(t);
      await t.tap(find.textContaining('on this device only'));
      await settle(t);
      expect(find.text('/backup'), findsOneWidget);
      expect(core.now.settings['note'], isNull);
      await core.run(const Setting('note', 'old_backup'));
      await show(t);
      expect(find.textContaining('two weeks'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Got it'));
      await settle(t);
      expect(find.textContaining('two weeks'), findsNothing);
    });

    testWidgets('fits everywhere', (t) => everywhere(t, ChatPage.new, overrides: stand().cast()));
  });

  group('beside the chat', () {
    setUp(() => core = FakeCore.full(on: 'pc'));
    const wide = Size(1100, 900);

    Future<void> open(WidgetTester t, String text) async {
      await show(t, size: wide);
      expect(find.text('Nothing is open'), findsOneWidget);
      await t.tap(find.text(text));
      await settle(t);
    }

    testWidgets('an open thing stands at the side', (t) async {
      await open(t, 'For Sunday. Buy basil.');
      expect(find.text('@nonna.cooks'), findsOneWidget);
      expect(find.text('Recipes'), findsOneWidget);
      expect(
        find.text('400 g pasta, 600 g tomatoes, a handful of basil, 2 cloves of garlic'),
        findsOneWidget,
      );
      await t.tap(find.text('Show file'));
      await settle(t);
      expect(opener.did.single, startsWith('show '));
      await t.tap(find.text('Continue on phone'));
      await settle(t);
      expect(find.text('It is open on your phone'), findsOneWidget);
    });

    testWidgets('its buttons lead on', (t) async {
      for (final (label, to) in [
        ('Trim', '/edit/pasta?tool=trim'),
        ('Remind me', '/remind?thing=pasta'),
      ]) {
        await open(t, 'For Sunday. Buy basil.');
        await t.tap(find.text(label));
        await settle(t);
        expect(find.text(to), findsOneWidget);
      }
    });

    testWidgets('a text can be copied from there', (t) async {
      await open(t, 'Wi-Fi at the cabin: pinecone-742');
      await t.tap(find.text('Copy'));
      await settle(t);
      expect(find.text('Copied'), findsOneWidget);
    });

    testWidgets('the arrow and Ctrl K are there', (t) async {
      await show(t, size: wide);
      expect(find.text('Ctrl K'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'by mouse');
      await t.tap(find.byIcon(Ph.arrowUp));
      await settle(t);
      expect((await newest()).single.words, 'by mouse');
      await t.sendKeyDownEvent(LogicalKeyboardKey.control);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(t);
      expect(find.text('/search'), findsOneWidget);
    });

    testWidgets('a right click opens Hold', (t) async {
      await show(t, size: wide);
      await t.tap(find.text('For Sunday. Buy basil.'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('/hold/pasta'), findsOneWidget);
    });

    testWidgets(
      'fits from 860 to 1920',
      (t) => everywhere(
        t,
        ChatPage.new,
        core: () => FakeCore.full(on: 'pc'),
        overrides: stand().cast(),
        sizes: const [Size(860, 700), Size(1280, 820), Size(1920, 1080)],
      ),
    );
  });
}
