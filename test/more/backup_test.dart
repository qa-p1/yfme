import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake/story.dart' show recoveryWords;
import 'package:yfme/more/backup.dart';
import 'package:yfme/system/folders.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/unlock.dart';

import '../support/fake_folders.dart';
import '../support/fake_lock.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

/// Answers a long command only when the test says so.
class SlowCore extends ToldCore {
  SlowCore({super.empty});
  Completer<Map<String, Object?>>? slow;

  @override
  Future<Map<String, Object?>> run(Command c) async {
    if (slow != null && (c is Bring || c is TakeOut || c is RestoreBackup)) {
      told.add(c);
      return slow!.future;
    }
    return super.run(c);
  }
}

void main() {
  late SlowCore core;
  late FakeFolders folders;
  late FakePicker picker;
  late FakeOpener opener;
  late List<Override> overrides;
  setUp(() {
    core = SlowCore();
    folders = FakeFolders();
    picker = FakePicker()..picks = const [DropFile(path: '/tmp/WhatsApp Mum.txt', take: true)];
    opener = FakeOpener();
    overrides = [
      foldersProvider.overrideWithValue(folders),
      pickerProvider.overrideWithValue(picker),
      fileOpenerProvider.overrideWithValue(opener),
      systemLockProvider.overrideWithValue(FakeLock(has: null)),
    ];
  });

  Future<void> open(
    WidgetTester t, {
    String? tab,
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
  }) => pumpScreen(
    t,
    behind(BackupPage(tab: tab)),
    core: core,
    size: size,
    dark: dark,
    text: text,
    overrides: overrides,
  );

  testWidgets('looks as pictured, all tabs', (t) async {
    await shoot(t, 'Backup', behind(const BackupPage()), core: core, overrides: overrides);
    await shoot(
      t,
      'Backup-in',
      behind(const BackupPage(tab: 'in')),
      core: core,
      overrides: overrides,
    );
    await shoot(
      t,
      'Backup-out',
      behind(const BackupPage(tab: 'out')),
      core: core,
      overrides: overrides,
    );
  });

  testWidgets('fits small screens and large letters', (t) async {
    for (final tab in ['backup', 'in', 'out', 'restore']) {
      await squeeze(t, ({required size, required text, required dark}) async {
        await open(t, tab: tab, size: size, text: text, dark: dark);
        checkButtons(t);
      });
    }
  });

  testWidgets('backs up now, shows how far it is, and stops', (t) async {
    await open(t);
    expect(find.text('Backed up yesterday'), findsOneWidget);
    await t.tap(find.text('Back up now'));
    await settle(t);
    expect(core.last<Backup>().folder, '/media/Blue disk');
    core
      ..tick()
      ..tick();
    await settle(t);
    expect(find.text('Backing up, 20%'), findsOneWidget);
    await t.tap(find.text('Stop'));
    await settle(t);
    expect(core.now.backup, isNull);
    expect(find.textContaining('The last one was stopped'), findsOneWidget);
  });

  testWidgets('every night, and the words written down once', (t) async {
    await open(t);
    await t.tap(find.text('Every night'));
    await settle(t);
    expect(core.last<BackupSet>().nightly, isFalse);
    expect(t.widget<YfSwitch>(find.byType(YfSwitch)).value, isFalse);
    await t.tap(find.text('Your recovery words'));
    await settle(t);
    for (final w in recoveryWords.split(' ')) {
      expect(find.text(w), findsOneWidget);
    }
    await t.tap(find.text('I wrote them down'));
    await settle(t);
    expect(core.last<BackupSet>().written, isTrue);
    expect(find.text('You wrote them down'), findsOneWidget);
  });

  testWidgets('a disk that is away says so', (t) async {
    core.story.backup = {...core.story.backup, 'there': false};
    await open(t);
    expect(find.textContaining('The disk is not here now'), findsOneWidget);
    expect(find.text('Back up now'), findsNothing);
    core.story.backup = {...core.story.backup, 'there': true};
    await t.tap(find.text('Look again'));
    await settle(t);
    expect(find.text('Back up now'), findsOneWidget);
  });

  testWidgets('the first backup: a disk, a password twice, then the words', (t) async {
    core.story.backup = {'folder': null, 'running': null};
    folders.first = true;
    await open(t);
    await t.tap(find.text('Pick a disk'));
    await settle(t);
    expect(find.text('Android asks first'), findsOneWidget);
    await t.tap(find.text('Go on'));
    await settle(t);
    final fields = find.byType(TextField);
    await t.enterText(fields.first, 'short');
    await t.tap(find.text('Back up'));
    await settle(t);
    expect(find.text('At least 8 letters or numbers'), findsOneWidget);
    await t.enterText(fields.first, 'long enough');
    await t.enterText(fields.last, 'long enouhg');
    await t.tap(find.text('Back up'));
    await settle(t);
    expect(find.text('They are not the same'), findsOneWidget);
    await t.enterText(fields.last, 'long enough');
    core.fails = const AppFailure('wrong_password');
    await t.tap(find.text('Back up'));
    await settle(t);
    expect(find.textContaining('with another password'), findsOneWidget);
    await t.tap(find.text('Back up'));
    await settle(t);
    expect(core.last<Backup>().password, 'long enough');
    expect(core.last<Backup>().folder, '/media/Other disk');
    expect(find.text('Your recovery words'), findsWidgets);
    expect(find.text('violin'), findsOneWidget);
  });

  testWidgets('a place without a path is refused in words', (t) async {
    folders.fails = const AppFailure('not_supported');
    await open(t);
    await t.scrollUntilVisible(find.text('Use another disk'), 100);
    await t.tap(find.text('Use another disk'));
    await settle(t);
    expect(find.textContaining('cannot write to that place'), findsOneWidget);
  });

  testWidgets('brings a chat in, after saying what is in it, and takes it back', (t) async {
    await open(t, tab: 'bring');
    await t.tap(find.text('Pick').first);
    await settle(t);
    expect(find.text('A WhatsApp chat'), findsOneWidget);
    expect(find.textContaining('3 things with their dates'), findsOneWidget);
    core.slow = Completer();
    await t.tap(find.text('Bring it in'));
    await settle(t);
    core.raise(const LongStep('bringing', 1, 4));
    await settle(t);
    expect(find.text('Bringing it in, 25%'), findsOneWidget);
    expect(picker.did, ['files']);
    core.slow!.complete({'from': 'whatsapp', 'batch': 'b1', 'came': 3, 'there': 2, 'left_out': 1});
    core.slow = null;
    await settle(t);
    expect(core.last<Bring>().path, '/tmp/WhatsApp Mum.txt');
    expect(folders.gone, hasLength(1), reason: 'the copy the picker made goes');
    expect(find.text('3 things came'), findsOneWidget);
    expect(find.text('A WhatsApp chat, 2 were here already, 1 could not be read'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(core.last<UndoBring>().batch, 'b1');
    expect(find.text('3 things came'), findsNothing);
  });

  testWidgets('a folder for the last one, and stopping', (t) async {
    await open(t, tab: 'in');
    await t.tap(find.text('Pick').last);
    await settle(t);
    core.slow = Completer();
    await t.tap(find.text('Bring it in'));
    await settle(t);
    await t.tap(find.text('Stop'));
    await settle(t);
    expect(core.told.last, isA<StopLong>());
    core.slow!.complete({'from': 'folder', 'batch': 'b1', 'came': 1, 'there': 0, 'left_out': 0});
    await settle(t);
    expect(core.last<Bring>().path, '/media/Other disk');
    expect(find.text('1 thing came, then you stopped it'), findsOneWidget);
  });

  testWidgets('takes it all out, with hidden things only after the PIN', (t) async {
    await open(t, tab: 'out');
    await t.tap(find.text('Hidden things too'));
    await settle(t);
    await t.tap(find.text('Take it all out'));
    await settle(t);
    await t.enterText(find.byType(TextField), '2580');
    await t.tap(find.text('Unlock'));
    await settle(t);
    expect(core.last<TakeOut>().hidden, isTrue);
    expect(core.last<TakeOut>().to, '/media/Other disk');
    expect(core.now.lock.open, isFalse, reason: 'it locks again by itself');
    await t.scrollUntilVisible(find.text('Show the folder'), 100);
    await t.tap(find.text('Show the folder'));
    await settle(t);
    expect(opener.did, ['show /media/Other disk/yfme']);
  });

  testWidgets('a wrong recovery word is named', (t) async {
    await open(t, tab: 'restore');
    await t.tap(find.text('Pick'));
    await settle(t);
    await t.tap(find.text('Recovery words'));
    await settle(t);
    final words = recoveryWords.split(' ');
    await t.enterText(find.byType(TextField), 'maple rivr ');
    await settle(t);
    expect(find.text('Word 2, “rivr”, is not one of them.'), findsOneWidget);
    await t.enterText(find.byType(TextField), words.take(11).join(' '));
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(find.text('There are 12 words. You wrote 11.'), findsOneWidget);
    await t.enterText(find.byType(TextField), words.reversed.join(' '));
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(find.textContaining('Compare their order'), findsOneWidget);
    await t.enterText(find.byType(TextField), recoveryWords.toUpperCase());
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(find.text('4,218 things, 2.1 TB'), findsOneWidget);
  });

  testWidgets('brings a backup back on a new device', (t) async {
    core = SlowCore(empty: true);
    await open(t);
    expect(
      find.text('Bring a backup back'),
      findsOneWidget,
      reason: 'there is nothing to back up yet',
    );
    await t.tap(find.text('Pick'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'red disk');
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(find.text('That password is wrong.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'blue disk');
    await t.tap(find.text('Open it'));
    await settle(t);
    expect(find.textContaining('by Desk PC'), findsOneWidget);
    core.slow = Completer();
    await t.tap(find.text('Bring it all back'));
    await settle(t);
    core.raise(const LongStep('restoring', 1, 2));
    await settle(t);
    expect(find.text('Coming back, 50%'), findsOneWidget);
    core.slow!.complete(const {'things': 4218, 'damaged': 1, 'devices': 1});
    core.slow = null;
    core.become(
      (s) => s.copyWith(
        devices: const [Device(id: 'old', name: 'Old phone', kind: DeviceKind.android)],
        settings: {
          ...s.settings,
          'old_devices': ['old'],
        },
      ),
    );
    await settle(t);
    expect(find.text('4,218 things are back'), findsOneWidget);
    expect(find.textContaining('1 file on the disk is damaged'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Remove'), 100);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(core.last<RemoveDevice>().id, 'old');
    expect(core.now.settings['old_devices'], isEmpty);
    expect(find.text('Do you still have these?'), findsNothing);
  });

  testWidgets('a full disk is known before anything comes', (t) async {
    core = _Full();
    await open(t, tab: 'restore');
    await t.tap(find.text('Pick'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'blue disk');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(find.textContaining('are free here. Make room'), findsOneWidget);
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
  });

  test('a folder of Android has a path when it lies on the phone, a card or a disk', () {
    String? at(String s) => pathOfTree(Uri.parse(s));
    const own = 'content://com.android.externalstorage.documents/tree/';
    expect(at('${own}primary%3ADownload%2FyfmeStuff'), '/storage/emulated/0/Download/yfmeStuff');
    expect(at('${own}1A2B-3C4D%3A'), '/storage/1A2B-3C4D');
    expect(at('${own}home%3APapers'), '/storage/emulated/0/Documents/Papers');
    expect(at('${own}primary%3A..%2F..%2Fdata'), isNull);
    expect(at('content://com.google.android.apps.docs/tree/x%3Ay'), isNull);
    expect(at(''), isNull);
  });
}

class _Full extends SlowCore {
  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    final r = await super.ask(a);
    return a.name == 'restore_look' ? {...r, 'free': 1024 * 1024 * 1024} : r;
  }
}
