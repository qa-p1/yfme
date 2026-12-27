import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/chat/backup_note.dart';
import 'package:yfme/chat/welcome.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/backup.dart';
import 'package:yfme/more/phone_copy.dart';
import 'package:yfme/system/background.dart';
import 'package:yfme/system/outside.dart';

import '../support/fake_outside.dart';
import '../support/pump.dart';
import '../support/told.dart';

const _in = FakeOutside.documents;

class _Quiet implements Staying {
  @override
  bool get canStay => false;
  @override
  Future<void> nowAndThen({required bool on}) async {}
  @override
  Future<bool> stay({required bool on}) async => false;
}

void main() {
  late ToldCore core;
  late FakeOutside outside;
  setUp(() {
    core = ToldCore();
    outside = FakeOutside(place: const OutsidePlace(_in, sees: false, files: true));
  });

  Future<void> open(
    WidgetTester t, {
    String? tab,
    Size size = const Size(390, 1400),
    double text = 1,
    bool dark = false,
  }) => pumpScreen(
    t,
    behind(BackupPage(tab: tab)),
    core: core,
    size: size,
    text: text,
    dark: dark,
    overrides: [outsideProvider.overrideWithValue(outside)],
  );

  group('by itself', () {
    test('as soon as there is something to lose', () async {
      final new_ = ToldCore(empty: true);
      final c = CopyOutside(new_, outside);
      await c.start();
      expect(new_.told.whereType<CopyOn>(), isEmpty);
      await new_.run(const Setting('set_up', true));
      await new_.drop(const Drop(kind: 'note', text: 'the first'));
      await pumpEventQueue();
      final on = new_.last<CopyOn>();
      expect((on.folder, on.files, on.sees, on.beside), (_in, true, false, true));
      expect(new_.now.settings['note'], isNull);
      await c.dispose();
    });

    test('a backup goes on where an iPhone has its folder now', () async {
      final was = str((await core.ask(const Ask('backup')))['folder']);
      outside
        ..picks = true
        ..moved = {was: '/new/disk', '/other': '/else'};
      final c = CopyOutside(core, outside);
      await c.start();
      await pumpEventQueue();
      expect(core.last<BackupSet>().folder, '/new/disk');
      await c.dispose();
    });

    test('not when it was turned off, and not where yfme may not write', () async {
      core.story.copy = {'on': false, 'off': true};
      await CopyOutside(core, outside).start();
      core.story.copy = {'on': false, 'off': false};
      outside.place = const OutsidePlace(_in, sees: false, writes: false, files: true);
      await CopyOutside(core, outside).start();
      await CopyOutside(core, FakeOutside(can: false)).start();
      expect(core.told.whereType<CopyOn>(), isEmpty);
    });

    test('a chat from before is said once, and the new one is safe next to it', () async {
      core.story.before = {
        _in: {'hidden': true},
      };
      await CopyOutside(core, outside).start();
      expect(core.story.copy['folder'], '$_in 2');
      expect(core.now.settings['note'], 'old_chat');
      await core.run(const Setting('note', null));
      core.story.copy = {'on': false, 'off': false};
      await CopyOutside(core, outside).start();
      expect(core.now.settings['note'], isNull);
    });

    test('an iPhone tells on each start where the folder is now', () async {
      core.story.copy = {'on': true, 'off': false, 'folder': '/old'};
      final phone = FakeOutside(picks: true, place: const OutsidePlace('/new'));
      await CopyOutside(core, phone).start();
      final on = core.last<CopyOn>();
      expect((on.folder, on.files, on.beside), ('/new', false, false));
      core.told.clear();
      // Android's stays where it is.
      await CopyOutside(core, outside).start();
      expect(core.told.whereType<CopyOn>(), isEmpty);
    });

    test('what is new is copied when yfme goes to the back', () async {
      final life = PhoneLife(core, _Quiet(), iphone: false);
      await life.start();
      await life.behind();
      expect(core.told.whereType<CopyNow>(), hasLength(1));
      await life.dispose();
    });
  });

  test('folders of an earlier yfme are found by their names', () {
    final d = Directory.systemTemp.createTempSync('yfme_outside');
    addTearDown(() => d.deleteSync(recursive: true));
    for (final n in ['yfme/yfme-backup', 'yfme 3/yfme-backup', 'Papers']) {
      Directory(path.join(d.path, n)).createSync(recursive: true);
    }
    expect(chatsIn(d.path), [path.join(d.path, 'yfme'), path.join(d.path, 'yfme 3')]);
    expect(chatsIn(path.join(d.path, 'nowhere')), isEmpty);
  });

  test('a folder has the name that a person sees', () {
    for (final (path, name) in [
      ('/storage/emulated/0/Documents/yfme', 'Documents/yfme'),
      (
        '/private/var/mobile/Containers/Shared/AppGroup/1A/File Provider Storage/yfme',
        'On My iPhone/yfme',
      ),
      ('/private/var/mobile/Containers/Shared/AppGroup/1A/File Provider Storage', 'On My iPhone'),
      ('/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/a/yfme', 'a/yfme'),
      (
        '/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/yfme',
        'iCloud Drive/yfme',
      ),
      ('', ''),
    ]) {
      expect(outsideName(path), name);
    }
  });

  test('what the phone said becomes a place', () {
    final a = placeOf({'folder': '/s/Documents', 'sees': false, 'writes': true}, android: true)!;
    expect((a.folder, a.sees, a.writes, a.files), ('/s/Documents/yfme', false, true, true));
    final i = placeOf({'folder': '/f/yfme'}, android: false)!;
    expect((i.folder, i.sees, i.writes, i.files), ('/f/yfme', true, true, false));
    expect(placeOf({'gone': true}, android: false), isNull);
  });

  group('the page Backup', () {
    testWidgets('turns it on without a question where yfme may write', (t) async {
      await open(t);
      expect(find.textContaining('Off. When you delete yfme'), findsOneWidget);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      expect(outside.asked, 0);
      expect(core.last<CopyOn>().folder, _in);
      expect(find.textContaining('On, after every change, in “Documents/yfme”'), findsOneWidget);
      expect(find.textContaining('Saved '), findsOneWidget);
    });

    testWidgets('asks an older Android first, and says why', (t) async {
      outside
        ..place = const OutsidePlace(_in, sees: false, writes: false, files: true)
        ..after = const OutsidePlace(_in, files: true);
      await open(t);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      expect(find.text('Android asks first'), findsOneWidget);
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(outside.asked, 1);
      expect(core.last<CopyOn>().sees, isTrue);
    });

    testWidgets('an iPhone picks a folder, and the switch says that it is saved', (t) async {
      outside
        ..picks = true
        ..place = null
        ..after = const OutsidePlace('/f/yfme');
      await open(t);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      await t.tap(find.text('Go on'));
      await settle(t);
      final on = core.last<CopyOn>();
      expect((on.folder, on.files, on.beside, on.inside), ('/f/yfme', false, false, true));
      expect(t.widget<YfSwitchRow>(find.byType(YfSwitchRow)).value, isTrue);
      expect(find.textContaining('in “f/yfme”'), findsOneWidget);
    });

    testWidgets('a chat from before in that folder is not touched, and can come back', (t) async {
      outside
        ..picks = true
        ..place = null
        ..after = const OutsidePlace('/f/yfme');
      core.story.before = {
        '/f/yfme': {'at': 1},
      };
      await open(t);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(core.story.copy['on'], isFalse);
      expect(find.text('Your chat from before is in there'), findsOneWidget);
      await t.tap(find.text('Bring it back'));
      await settle(t);
      expect(find.text('/backup?tab=restore'), findsOneWidget);
    });

    testWidgets('saves at once when it is told to, and says so', (t) async {
      core.story.copy = {'on': true, 'off': false, 'folder': _in, 'at': 1, 'things': 3, 'bytes': 5};
      await open(t);
      expect(find.textContaining('3 things'), findsOneWidget);
      await t.tap(find.text('Back up'));
      await settle(t);
      expect(core.last<CopyNow>().again, isTrue);
      expect(find.textContaining('Saved today, '), findsOneWidget);
    });

    testWidgets('says what the other devices have, and where the one on a disk is', (t) async {
      await open(t);
      expect(find.text('Desk PC'), findsOneWidget);
      expect(find.textContaining('Has '), findsWidgets);
      expect(find.text('Add a computer'), findsNothing);
      await t.tap(find.text('Backup on a disk'));
      await settle(t);
      expect(find.text('/backup?tab=disk'), findsOneWidget);
      core.become((s) => s.copyWith(devices: const []));
      await open(t);
      expect(find.text('Add a computer'), findsOneWidget);
    });

    testWidgets('the one on a disk has its own page', (t) async {
      await open(t, tab: 'disk');
      expect(find.text('Backup on a disk'), findsOneWidget);
      expect(find.text('Back up now'), findsOneWidget);
      expect(find.text('Backup on this phone'), findsNothing);
    });

    testWidgets('takes it away only after a question', (t) async {
      core.story.copy = {'on': true, 'off': false, 'folder': _in, 'at': 1, 'bytes': 5};
      await open(t);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      await t.tap(find.text('Keep it'));
      await settle(t);
      expect(core.told.whereType<CopyOff>(), isEmpty);
      await t.tap(find.text('Backup on this phone'));
      await settle(t);
      await t.tap(find.text('Take it away'));
      await settle(t);
      expect(core.told.whereType<CopyOff>(), hasLength(1));
      expect(find.textContaining('Off. When you delete yfme'), findsOneWidget);
    });

    testWidgets('says why it does not go on, and sets it up again', (t) async {
      core.story.copy = {
        'on': true,
        'off': false,
        'folder': _in,
        'at': 1,
        'problem': 'no_permission',
      };
      outside.after = const OutsidePlace(_in, files: true);
      await open(t);
      expect(find.textContaining('It does not go on. yfme may not do that yet'), findsOneWidget);
      await t.tap(find.text('Set it up again'));
      await settle(t);
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(core.last<CopyOn>().sees, isTrue);
      expect(find.textContaining('It does not go on'), findsNothing);
    });

    testWidgets('fits small screens and large letters', (t) async {
      core.story.copy = {'on': true, 'off': false, 'folder': _in, 'at': 1, 'problem': 'disk_full'};
      outside.chats = const ['$_in 2'];
      await squeeze(t, ({required size, required text, required dark}) async {
        await open(t, size: size, text: text, dark: dark);
        checkButtons(t);
      });
    });

    testWidgets('a computer does not show it', (t) async {
      outside.can = false;
      await open(t);
      expect(find.text('Backup on this phone'), findsNothing);
    });
  });

  group('bringing it back', () {
    final old = {'at': 1700000000000, 'things': 4218, 'bytes': 1000, 'device': 'Phone'};

    testWidgets('the newest is there without looking for it, and needs no password', (t) async {
      outside.chats = const [_in, '$_in 2'];
      core.story.before = {
        _in: old,
        '$_in 2': {...old, 'at': 1800000000000},
      };
      await open(t, tab: 'restore');
      await settle(t);
      expect(find.text('“yfme 2”'), findsOneWidget);
      expect(find.text('Password of the backup'), findsNothing);
      await t.tap(find.text('Bring it all back'));
      await settle(t);
      final r = core.last<RestoreBackup>();
      expect((r.folder, r.here), ('$_in 2', true));
      expect(find.text('4,218 things are back'), findsOneWidget);
      expect(core.story.copy['folder'], '$_in 2');
    });

    testWidgets('Android is asked when yfme may not read it yet', (t) async {
      outside
        ..chats = const [_in]
        ..after = const OutsidePlace(_in, files: true);
      core.story.before = {
        _in: {'hidden': true},
      };
      await open(t, tab: 'restore');
      await settle(t);
      expect(find.text('A chat from before is on this phone'), findsOneWidget);
      await t.tap(find.text('Open'));
      await settle(t);
      core.story.before = {_in: old};
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(find.text('Bring it all back'), findsOneWidget);
    });

    testWidgets('an iPhone finds it by itself, and saves there again', (t) async {
      outside
        ..picks = true
        ..chats = const ['/f/yfme'];
      core.story.before = {'/f/yfme': old};
      await open(t, tab: 'restore');
      await settle(t);
      await t.tap(find.text('Bring it all back'));
      await settle(t);
      final r = core.last<RestoreBackup>();
      expect((r.folder, r.here, r.stays), ('/f/yfme', false, true));
      expect(find.textContaining('This is the same device as before'), findsOneWidget);
      expect(core.story.copy['on'], isTrue);
    });

    testWidgets('a new phone is asked whether it takes the place of the old one', (t) async {
      outside
        ..picks = true
        ..chats = const ['/f/yfme'];
      core.story.before = {
        '/f/yfme': {...old, 'same': 'ask'},
      };
      await open(t, tab: 'restore');
      await settle(t);
      expect(find.text('Is this “Phone”?'), findsOneWidget);
      await t.tap(find.text('No, another one'));
      await settle(t);
      expect(find.textContaining('Both are on the list then'), findsOneWidget);
      await t.tap(find.text('Bring it all back'));
      await settle(t);
      expect(core.last<RestoreBackup>().same, isFalse);
      expect(find.textContaining('This is the same device as before'), findsNothing);
    });

    testWidgets('an iPhone that asks again says which folder it was', (t) async {
      outside
        ..picks = true
        ..place = null
        ..knew = 'yfme'
        ..after = const OutsidePlace('/f/yfme');
      core.story.before = {'/f/yfme': old};
      await open(t, tab: 'restore');
      await settle(t);
      expect(find.textContaining('In the folder “yfme”'), findsOneWidget);
      await t.tap(find.text('Open'));
      await settle(t);
      expect(find.textContaining('so the iPhone asks once more'), findsOneWidget);
      outside.chats = const ['/f/yfme'];
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(find.text('Bring it all back'), findsOneWidget);
    });

    testWidgets('the welcome offers it, and nothing when there is none', (t) async {
      Future<void> welcome() => pumpScreen(
        t,
        const WelcomePage(),
        core: ToldCore(empty: true),
        overrides: [outsideProvider.overrideWithValue(outside)],
      );
      await welcome();
      await settle(t);
      expect(find.text('Bring your chat back'), findsNothing);
      await t.pumpWidget(const SizedBox());
      outside.chats = const [_in];
      await welcome();
      await settle(t);
      expect(find.text('Bring your chat back'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await squeeze(t, ({required size, required text, required dark}) async {
        await pumpScreen(
          t,
          const WelcomePage(),
          core: ToldCore(empty: true),
          size: size,
          text: text,
          dark: dark,
          overrides: [outsideProvider.overrideWithValue(outside)],
        );
        await settle(t);
        checkButtons(t);
      });
    });
  });

  testWidgets('the chat says each of them until the person took note', (t) async {
    for (final (note, says) in [
      ('one_phone', 'both on this phone'),
      ('copy_stands', 'does not go on'),
      ('old_chat', 'from before is on this phone'),
    ]) {
      core.run(Setting('note', note)).ignore();
      await t.pump(const Duration(seconds: 1));
      await pumpScreen(t, const BackupNote(edge: EdgeInsets.zero), core: core);
      await settle(t);
      expect(find.textContaining(says), findsOneWidget, reason: note);
      await t.tap(find.bySemanticsLabel('Got it'));
      await settle(t);
      expect(find.byType(YfCard), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });
}
