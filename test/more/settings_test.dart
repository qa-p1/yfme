import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/log.dart';
import 'package:yfme/more/about.dart';
import 'package:yfme/more/keys_sheet.dart';
import 'package:yfme/more/settings.dart';
import 'package:yfme/system/about_app.dart';
import 'package:yfme/system/computer.dart';
import 'package:yfme/system/disk_lock.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/site_keeper.dart';

import '../support/pump.dart';
import '../support/shots.dart';
import '../support/sites.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

class FakeComputer implements ComputerWays {
  bool menu = true;
  AppFailure? fails;
  @override
  bool can = true;
  @override
  String? commandLine;
  @override
  bool startsUp = true;
  @override
  String? noRightClick;
  @override
  void startUp({required bool on}) => fails == null ? startsUp = on : throw fails!;
  @override
  Future<bool> get rightClick async => menu;
  @override
  Future<void> setRightClick({required bool on}) async => fails == null ? menu = on : throw fails!;
}

/// A Mac that says yes when it is asked.
class MacCore extends ToldCore {
  MacCore() : super(on: 'pc');
  bool asked = false;

  @override
  Future<Map<String, Object?>> ask(Ask a) async {
    if (a.name != 'may_paste') return super.ask(a);
    asked = asked || a.args['ask'] == true;
    return {'may': asked};
  }
}

/// A core whose system says no to one shortcut.
class KeysCore extends ToldCore {
  KeysCore() : super(on: 'pc');
  Map<String, String> bad = const {};
  bool works = true;

  @override
  Future<Map<String, Object?>> run(Command c) async {
    final out = await super.run(c);
    if (c is! SetShortcuts) return out;
    final keys = object(now.settings['shortcuts']);
    return {
      'works': works,
      'bad': {
        for (final e in keys.entries)
          if (bad.containsKey(e.value)) e.key: bad[e.value],
      },
    };
  }
}

void main() {
  late ToldCore core;
  late FakeComputer computer;
  late List<Override> overrides;
  setUp(() {
    core = ToldCore();
    overrides = [
      computerProvider.overrideWithValue(computer = FakeComputer()),
      siteKeeperProvider.overrideWithValue(FakeSites()),
      pickerProvider.overrideWithValue(FakePicker()),
      versionProvider.overrideWith((ref) async => '1.0.0'),
      licencesProvider.overrideWith(
        (ref) async => const [
          Licence(['ffmpeg'], 'GNU LESSER GENERAL PUBLIC LICENSE'),
          Licence(['a', 'b', 'c', 'd', 'e'], 'MIT License'),
        ],
      ),
    ];
  });

  Future<void> open(WidgetTester t, {Size size = const Size(390, 1800)}) =>
      pumpScreen(t, const SettingsPage(), core: core, overrides: overrides, size: size);
  Future<void> wide(WidgetTester t) => open(t, size: const Size(1040, 1400));

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await settle(t);
    await t.tap(find.text(text).last);
    await settle(t);
  }

  testWidgets('pictures', (t) async {
    await shoot(
      t,
      'Settings',
      behind(const SettingsPage()),
      core: core,
      overrides: overrides,
      size: const Size(390, 1560),
    );
    await shoot(
      t,
      'PCSettings',
      const SettingsPage(),
      core: ToldCore(on: 'pc'),
      overrides: overrides,
      size: const Size(1040, 1200),
    );
    await shoot(
      t,
      'About',
      behind(const AboutPage()),
      overrides: overrides,
      size: const Size(390, 1200),
    );
  });

  testWidgets('small and large', (t) async {
    final names = t.ensureSemantics();
    for (final on in ['phone', 'pc']) {
      for (final page in const [SettingsPage(), AboutPage(), LicencesPage()]) {
        await squeeze(
          t,
          ({required size, required text, required dark}) => pumpScreen(
            t,
            page,
            core: ToldCore(on: on),
            overrides: overrides,
            size: size,
            text: text,
            dark: dark,
          ),
        );
        checkButtons(t);
      }
    }
    await pumpScreen(
      t,
      const SettingsPage(),
      core: ToldCore(on: 'pc'),
      overrides: overrides,
      size: const Size(900, 700),
      text: 1.6,
    );
    expect(t.takeException(), isNull);
    checkButtons(t);
    names.dispose();
  });

  testWidgets('a Mac is asked whether yfme may paste into other apps', (t) async {
    final mac = MacCore();
    mac.become((s) => s.copyWith(me: s.me.copyWith(kind: DeviceKind.macos)));
    core = mac;
    await wide(t);
    await t.ensureVisible(find.text('Paste into other apps'));
    await t.tap(find.text('Allow'));
    await settle(t);
    expect(mac.asked, true);
    expect(find.text('Paste into other apps'), findsNothing);
  });

  group('phone', () {
    testWidgets('look and size', (t) async {
      await open(t);
      await tapText(t, 'Dark');
      expect(core.last<Setting>().toJson(), containsPair('value', 'dark'));
      await t.drag(find.byType(Slider), const Offset(60, 0));
      await settle(t);
      final size = core.last<Setting>();
      expect((size.name, size.value! as double > 1), ('text_size', true));
      await tapText(t, 'Your week starts on');
      await tapText(t, 'Sunday');
      expect(core.now.settings['week_start'], 'sunday');
      expect(find.text('Sunday'), findsOneWidget);
    });

    testWidgets('every switch does what it says', (t) async {
      await open(t);
      for (final (title, name) in [
        ('Buzz on a tap', 'haptics'),
        ('Hide it among the open apps', 'blur'),
        ('Skip passwords in the clipboard', 'clip_skip_secrets'),
        ('Save the real video', 'save_video'),
      ]) {
        final was = core.now.on(name);
        await tapText(t, title);
        expect(core.now.on(name), !was, reason: name);
      }
      // Nothing is saved, so how it is saved is no question.
      expect(find.text('How videos are saved'), findsNothing);
      await tapText(t, 'Turn speech into words');
      expect(core.last<JobOn>().toJson(), {'t': 'job.on', 'job': 'speech', 'on': false});
      await tapText(t, 'Find things by what they mean');
      expect(core.told.whereType<JobOn>().skip(1).map((j) => j.job), ['meaning', 'picture']);
    });

    testWidgets('a model on its way, and one that did not come', (t) async {
      core.become(
        (s) => s.copyWith(
          jobs: {
            ...s.jobs,
            'speech': const JobState(on: true, size: 100, here: 45, getting: true),
            'words': const JobState(on: true, problem: 'offline'),
          },
        ),
      );
      await open(t);
      expect(find.textContaining('Getting it, 45%'), findsOneWidget);
      expect(find.text(const AppFailure('offline').text), findsOneWidget);
    });

    testWidgets('the small model or the large one', (t) async {
      core.become(
        (s) => s.copyWith(
          settings: {...s.settings, 'speech': true, 'ear': false},
          jobs: {
            ...s.jobs,
            'ear': const JobState(size: 641 * 1024 * 1024),
          },
        ),
      );
      await open(t);
      expect(find.text('Small, 57 MB'), findsOneWidget);
      await tapText(t, 'How well it hears');
      expect(find.text('Keep it so'), findsOneWidget);
      await tapText(t, 'Large, 641 MB');
      await tapText(t, 'Download it');
      expect(core.last<JobOn>().toJson(), {'t': 'job.on', 'job': 'ear', 'on': true});
      expect(find.textContaining('until the large one is here'), findsOneWidget);
      await tapText(t, 'How well it hears');
      await tapText(t, 'Small, 57 MB');
      await tapText(t, 'Use the small one');
      expect(core.now.on('ear'), isFalse);
    });

    testWidgets('videos', (t) async {
      await open(t);
      await tapText(t, 'How videos are saved');
      await tapText(t, '4K');
      expect(core.now.settings['video_size'], '2160');
      await tapText(t, 'Keep the words of a post');
      expect(core.now.settings['save_captions'], false);
      await tapText(t, 'Only the sound');
      expect(core.now.on('sound_only'), isTrue);
      expect(find.text('4K'), findsNothing);
    });

    testWidgets('what you copy', (t) async {
      await open(t);
      await tapText(t, 'What you copy');
      await tapText(t, '90 days');
      expect(core.now.settings['clip_days'], 90);
      await tapText(t, 'Show copies in the chat');
      expect(core.now.on('clip_lines'), isTrue);
      await tapText(t, 'Keep what I copy');
      expect(core.now.on('clip_watch'), isFalse);
    });

    testWidgets('the lock needs a PIN first', (t) async {
      core.become((s) => s.copyWith(lock: const LockState()));
      await open(t);
      await tapText(t, 'Lock yfme');
      expect(core.now.on('lock'), isFalse);
      Future<void> pin(String text, String button) async {
        await t.enterText(find.byType(TextField), text);
        await tapText(t, button);
      }

      await pin('12', 'Go on');
      expect(find.text('At least 4 numbers'), findsOneWidget);
      await pin('1234', 'Go on');
      await pin('1235', 'Use this PIN');
      expect(find.textContaining('not the same'), findsOneWidget);
      await pin('1234', 'Go on');
      await pin('1234', 'Use this PIN');
      expect(core.last<SetPin>().pin, '1234');
      expect(core.now.on('lock'), isTrue);
      await tapText(t, 'When it locks');
      await tapText(t, '15 minutes');
      expect(core.now.settings['lock_after'], 900);
      expect(find.text('After 15 minutes'), findsOneWidget);
    });

    testWidgets('what leads on', (t) async {
      for (final (title, route) in [
        ('Sites you signed in to', '/sites'),
        ('Bring in WhatsApp or Telegram', '/backup?tab=in'),
        ('Backup', '/backup'),
        ('Take everything out', '/backup?tab=out'),
        ('Phone extras', '/extras'),
      ]) {
        await open(t);
        await tapText(t, title);
        expect(find.text(route), findsOneWidget);
      }
      await open(t);
      await tapText(t, 'Away from home');
      expect(find.text('Connect outside your own network'), findsOneWidget);
    });

    testWidgets('about', (t) async {
      final copies = watchCopies(t);
      Log.info('a line');
      await open(t);
      await tapText(t, 'About');
      expect(find.text('Version 1.0.0'), findsOneWidget);
      expect(find.text('The European Central Bank'), findsOneWidget);
      await tapText(t, 'Copy');
      expect(copies.single, contains('a line'));
      await tapText(t, 'Licences');
      expect(find.text('a, b, c and 2 more'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'ffm');
      await settle(t);
      expect(find.text('a, b, c and 2 more'), findsNothing);
      await tapText(t, 'ffmpeg');
      expect(find.text('GNU LESSER GENERAL PUBLIC LICENSE'), findsOneWidget);
    });
  });

  group('computer', () {
    late KeysCore pc;
    setUp(() => core = pc = KeysCore());

    Future<void> press(WidgetTester t, List<LogicalKeyboardKey> held, LogicalKeyboardKey k) async {
      for (final h in held) {
        await t.sendKeyDownEvent(h);
      }
      await t.sendKeyEvent(k);
      for (final h in held.reversed) {
        await t.sendKeyUpEvent(h);
      }
      await settle(t);
    }

    const ctrl = LogicalKeyboardKey.controlLeft;
    const alt = LogicalKeyboardKey.altLeft;

    testWidgets('a shortcut is changed by pressing it', (t) async {
      await wide(t);
      await tapText(t, 'Ctrl Shift V');
      await press(t, const [], LogicalKeyboardKey.keyB);
      expect(find.text('Hold Ctrl or Alt as well'), findsOneWidget);
      await press(t, const [ctrl, LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.keyY);
      expect(find.text('Ctrl Shift Y is “Open the chat” already'), findsOneWidget);
      await press(t, const [ctrl, alt], LogicalKeyboardKey.keyB);
      await tapText(t, 'Use these keys');
      expect(object(pc.now.settings['shortcuts']), {
        'picker': 'Ctrl+Alt+B',
        'popup': 'Ctrl+Shift+Y',
        'shot': 'Ctrl+Shift+S',
      });
      expect(find.byType(KeysSheet), findsNothing);
      expect(find.text('Ctrl Alt B'), findsOneWidget);
    });

    testWidgets('keys another program has', (t) async {
      pc.bad = const {'Ctrl+Alt+B': 'taken', 'F24': 'unknown'};
      await wide(t);
      await tapText(t, 'Ctrl Shift V');
      await press(t, const [ctrl, alt], LogicalKeyboardKey.keyB);
      await tapText(t, 'Use these keys');
      expect(find.text('Another program uses Ctrl Alt B. Try other keys.'), findsOneWidget);
      expect(object(pc.now.settings['shortcuts'])['picker'], 'Ctrl+Shift+V');
      expect(pc.told.last, isA<SetShortcuts>());
    });

    testWidgets('none at all, and a desktop that gives no keys', (t) async {
      pc.works = false;
      await wide(t);
      await tapText(t, 'Ctrl Shift S');
      await press(t, const [ctrl], LogicalKeyboardKey.f5);
      await tapText(t, 'Use these keys');
      expect(find.textContaining('“yfme open shot”'), findsOneWidget);
      await tapText(t, 'Ctrl F5');
      await tapText(t, 'No shortcut');
      expect(object(pc.now.settings['shortcuts'])['shot'], '');
      expect(find.text('None'), findsOneWidget);
    });

    testWidgets('right-click and starting', (t) async {
      await wide(t);
      await tapText(t, '“Send to yfme” on right-click');
      expect(computer.menu, isFalse);
      await tapText(t, 'Start with the computer');
      expect((computer.startsUp, pc.now.on('start_with_system')), (false, false));
      computer.fails = const AppFailure('no_permission');
      await tapText(t, 'Start with the computer');
      expect(computer.startsUp, isFalse);
      expect(find.text(const AppFailure('no_permission').text), findsOneWidget);
    });

    testWidgets('an AppImage cannot be on right-click', (t) async {
      computer
        ..menu = false
        ..noRightClick = 'Not with the AppImage';
      await wide(t);
      await tapText(t, '“Send to yfme” on right-click');
      expect(computer.menu, isFalse);
      expect(find.text('Not with the AppImage'), findsOneWidget);
    });

    testWidgets('files move, clipboard, backup', (t) async {
      await wide(t);
      expect(find.text('640 GB used, stop at 1 TB'), findsOneWidget);
      expect(find.text(r'D:\yfme'), findsOneWidget);
      await tapText(t, 'Move');
      expect(pc.last<Setting>().toJson(), containsPair('value', '/home/me/Project'));
      expect(find.text('Your files are there now'), findsOneWidget);
      await tapText(t, 'Choose');
      expect(find.text('What you copy'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await settle(t);
      await tapText(t, 'Back up');
      expect(pc.last<Backup>().folder, '/media/Blue disk');
    });

    testWidgets('its own windows', (t) async {
      for (final (title, route) in [('Open the chat', '/popup'), ('Paste anything', '/picker')]) {
        await wide(t);
        await tapText(t, title);
        expect(find.text(route), findsOneWidget);
      }
    });
  });

  group('a disk that is not encrypted', () {
    Future<void> on(WidgetTester t, bool? locked) async {
      core = ToldCore(on: 'pc');
      overrides = [
        ...overrides,
        diskLockedProvider.overrideWith((ref) async => locked),
        diskLockProvider.overrideWithValue(DiskLock(system: 'linux')),
      ];
      await wide(t);
      await settle(t);
    }

    testWidgets('is said on a computer, with what helps', (t) async {
      await on(t, false);
      await tapText(t, 'This disk is not encrypted');
      expect(find.textContaining('Windows'), findsWidgets);
    });
    for (final locked in [true, null]) {
      testWidgets('nothing is said when it is $locked', (t) async {
        await on(t, locked);
        expect(find.text('This disk is not encrypted'), findsNothing);
      });
    }
  });
}
