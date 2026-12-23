import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/desk/frame.dart';
import 'package:yfme/more/plugins.dart';
import 'package:yfme/more/rule_when_sheet.dart';
import 'package:yfme/more/rules.dart';
import 'package:yfme/system/albums.dart';
import 'package:yfme/system/computer.dart';
import 'package:yfme/system/folders.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/plugin_keys.dart';
import 'package:yfme/ui/rule_sentence.dart';

import '../support/fake_folders.dart';
import '../support/pump.dart';
import '../support/shots.dart';
import '../support/stand_ins.dart';
import '../support/told.dart';

class FakeAlbums implements Albums {
  bool may = true;
  int opened = 0;
  @override
  bool get can => true;
  @override
  Future<bool> get allowed async => may;
  @override
  Future<List<Album>> list() async => may
      ? const [Album('1', 'Camera', 4102, all: true), Album('2', 'Screenshots', 212)]
      : throw const AppFailure('no_permission');
  @override
  Future<void> openSettings() async => opened++;
}

class FakeKeys implements PluginKeys {
  final all = <String, Map<String, String>>{};
  @override
  Future<Set<String>> namesOf(String plugin) async => {...?all[plugin]?.keys};
  @override
  Future<void> keep(CoreApi core, String plugin, String name, String value) async {
    await core.run(PluginSecret(plugin, name, value));
    (all[plugin] ??= {})[name] = value;
  }

  @override
  Future<void> forget(String plugin) async => all.remove(plugin);
  @override
  Future<void> giveAll(CoreApi core) async {}
}

void main() {
  late ToldCore core;
  late FakeFolders folders;
  late FakeAlbums albums;
  late FakeKeys keys;
  late FakePicker picker;
  late List<Override> overrides;
  setUp(() {
    core = ToldCore();
    folders = FakeFolders();
    albums = FakeAlbums();
    keys = FakeKeys();
    picker = FakePicker()..picks = const [DropFile(path: '/tmp/Weather.zip')];
    overrides = [
      foldersProvider.overrideWithValue(folders),
      albumsProvider.overrideWithValue(albums),
      pluginKeysProvider.overrideWithValue(keys),
      pickerProvider.overrideWithValue(picker),
    ];
  });

  const wide = Size(1280, 820);
  Future<void> open(
    WidgetTester t, {
    Size size = const Size(390, 1047),
    double text = 1,
    bool dark = false,
    Widget page = const RulesPage(),
  }) => pumpScreen(
    t,
    behind(page),
    core: core,
    size: size,
    dark: dark,
    text: text,
    overrides: overrides,
  );
  Finder sheet(Finder f) => find.descendant(of: find.byType(PartSheet), matching: f);
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  testWidgets('looks as pictured, phone and computer', (t) async {
    await shoot(
      t,
      'Rules',
      behind(const RulesPage()),
      core: core,
      size: const Size(390, 1047),
      overrides: overrides,
    );
    core = ToldCore(on: 'pc');
    await shoot(
      t,
      'PCRules',
      DeskFrame(at: Uri.parse('/rules'), child: const RulesPage()),
      core: core,
      size: wide,
      overrides: overrides,
    );
  });

  testWidgets('one rule, large', (t) async {
    await shoot(
      t,
      'Rules-edit',
      behind(const RulesPage()),
      core: core,
      overrides: overrides,
      before: () async {
        await t.tap(find.text('A PDF from my phone'));
        await settle(t);
      },
    );
  });

  testWidgets('fits small screens and large letters', (t) async {
    await squeeze(t, ({required size, required text, required dark}) async {
      await open(t, size: size, text: text, dark: dark);
      checkButtons(t);
      await tap(t, find.text('A PDF from my phone'));
      checkButtons(t);
      expect(t.takeException(), isNull);
    });
    await squeeze(t, ({required size, required text, required dark}) async {
      await open(t, size: size, text: text, dark: dark, page: const PluginsPage());
      checkButtons(t);
    });
  });

  testWidgets('a switch turns a rule on, and leaves the rest of it', (t) async {
    await open(t);
    final last = find.descendant(
      of: find.byType(RuleSentence).last,
      matching: find.byType(YfSwitch),
    );
    await tap(t, last);
    final r = core.last<SaveRule>().rule;
    expect((r.id, r.on), ('smaller', true));
    expect(r.when, {'kind': 'photo', 'larger': 10 * 1024 * 1024});
  });

  testWidgets('a new rule, part by part', (t) async {
    await open(t);
    await tap(t, iconButton('New rule'));
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNull);
    await tap(t, find.text('anything'));
    await tap(t, sheet(find.text('Photo')));
    await tap(t, sheet(find.text('Video')));
    await tap(t, find.text('Use these'));
    expect(find.text('a photo or a video'), findsOneWidget);

    Future<void> more(String field) async {
      await tap(t, iconButton('Say it closer'));
      await tap(t, sheet(find.text(field)));
    }

    await more('From one device');
    await tap(t, sheet(find.text('Desk PC')));
    await more('With a name');
    await t.enterText(find.byType(TextField), 'holiday');
    await tap(t, find.text('Use it'));
    await more('Larger than');
    await t.enterText(find.byType(TextField), '2,5');
    await tap(t, find.text('Use it'));
    await more('From a site');
    await t.enterText(find.byType(TextField), 'no site');
    await tap(t, find.text('Use it'));
    expect(find.text('An address looks like instagram.com'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'https://www.Instagram.com/x');
    await tap(t, find.text('Use it'));
    await more('With something found in it');
    await tap(t, sheet(find.text('With a total')));
    await more('In a collection');
    await tap(t, sheet(find.text('Recipes')));
    expect(iconButton('Say it closer'), findsNothing, reason: 'there is nothing left to add');

    // One is taken away again.
    await tap(t, find.text('named holiday'));
    await tap(t, find.text('Leave this out'));
    expect(find.text('named holiday'), findsNothing);

    await tap(t, find.text('do something'));
    await tap(t, sheet(find.text('Tag it')));
    await t.enterText(find.byType(TextField), '#tax');
    await tap(t, find.text('Use it'));
    await tap(t, find.text('Start this rule'));
    final r = core.last<SaveRule>().rule;
    expect(r.when, {
      'kind': ['photo', 'video'],
      'device': 'pc',
      'larger': (2.5 * 1024 * 1024).round(),
      'site': 'instagram.com',
      'fact': 'total',
      'collection': 'recipes',
    });
    expect(r.then, [
      {'do': 'tag', 'tag': 'tax'},
    ]);
    expect((r.id, r.on), ('', true));
  });

  testWidgets('the other things that can arrive', (t) async {
    await open(t);
    await tap(t, find.text('A PDF from my phone'));
    await tap(t, find.text('a PDF'));
    await tap(t, sheet(find.text('A screenshot')));
    await tap(t, find.text('a screenshot'));
    await tap(t, sheet(find.text('Another ending')));
    await t.enterText(find.byType(TextField), '.ZIP');
    await tap(t, find.text('Use it'));
    expect(find.text('a ZIP file'), findsOneWidget);
    await tap(t, find.text('a ZIP file'));
    await tap(t, sheet(find.text('Anything')));
    await tap(t, find.text('Keep the change'));
    expect(core.last<SaveRule>().rule.when, {'device': 'phone', 'kind': 'any'});
    expect(core.last<SaveRule>().rule.id, 'pdfs');
  });

  testWidgets('everything a rule can do', (t) async {
    await open(t);
    await tap(t, find.text('A PDF from my phone'));
    Future<void> add(String way) async {
      await tap(t, iconButton('One more thing'));
      await tap(t, sheet(find.text(way)).first);
    }

    await add('Put it in a collection');
    await tap(t, sheet(find.text('Recipes')));
    await add('Pin it');
    await add('Remove it after a time');
    await tap(t, sheet(find.text('A month')));
    await add('Send a smaller copy');
    await tap(t, sheet(find.text('iPad')));
    await tap(t, sheet(find.text('1024 wide')));
    await tap(t, find.text('Use it'));
    await add('Print it');
    await tap(t, sheet(find.text('Desk PC')));
    await add('Remind me');
    await tap(t, sheet(find.text('A week')));
    await t.enterText(find.byType(TextField), 'read it');
    await tap(t, sheet(find.text('Remind me')));
    await add('Shout it');
    await add('Put it in a folder');
    await tap(t, sheet(find.text('Desk PC')));
    await t.enterText(find.byType(TextField), 'Documents');
    await tap(t, find.text('Use it'));
    expect(find.text('The whole path, from the start'), findsOneWidget);
    await t.enterText(find.byType(TextField), r'D:\Scans');
    await tap(t, find.text('Use it'));
    // The first one goes.
    await tap(t, find.text('put it in Documents on Desk PC'));
    await tap(t, find.text('Leave this out'));
    await tap(t, find.text('Keep the change'));
    const day = Duration.millisecondsPerDay;
    expect(core.last<SaveRule>().rule.then, [
      {'do': 'collection', 'id': 'recipes'},
      {'do': 'pin'},
      {'do': 'remove', 'ms': 30 * day},
      {'do': 'smaller', 'device': 'ipad', 'most': 1024},
      {'do': 'print', 'device': 'pc'},
      {'do': 'remind', 'ms': 7 * day, 'text': 'read it'},
      {'do': 'plugin', 'plugin': 'shout', 'step': 'go'},
      {'do': 'folder', 'device': 'pc', 'path': r'D:\Scans'},
    ]);
  });

  testWidgets('a folder of this computer is picked', (t) async {
    core = ToldCore(on: 'pc');
    await open(t, size: wide);
    await tap(t, find.text('New rule'));
    await tap(t, find.text('do something'));
    await tap(t, sheet(find.text('Put it in a folder')));
    await tap(t, sheet(find.text('Desk PC, this one')));
    expect(find.text('put it in Other disk here'), findsOneWidget);
  });

  testWidgets('trying it, how often it ran, what went wrong, and removing it', (t) async {
    core.story.rules['shots'] = {
      ...core.story.rules['shots']!,
      'problem': {'do': 'remove', 'code': 'unknown'},
    };
    await open(t);
    expect(find.text('The last time it did not work'), findsOneWidget);
    await tap(t, find.text('A cooking reel'));
    expect(find.text('It ran 29 times'), findsOneWidget);
    await tap(t, find.text('Try it on the last 50 things'));
    expect(find.textContaining('of the last 50 things'), findsOneWidget);
    await tap(t, find.text('Remove this rule'));
    expect(core.last<RemoveRule>().id, 'cooking');
    expect(find.text('A cooking reel'), findsNothing);
  });

  testWidgets('no rules yet, and rules that cannot be read', (t) async {
    core = ToldCore(empty: true);
    await open(t);
    expect(find.text('No rules yet'), findsOneWidget);
    core = _Broken();
    await open(t);
    expect(find.text('The rules could not be read'), findsOneWidget);
  });

  testWidgets('watched folders: on and off, to whom, versions, away, and a new one', (t) async {
    core = ToldCore(on: 'pc');
    await open(t, size: const Size(1280, 1400));
    expect(find.text('Changes go to Home server, older versions kept'), findsOneWidget);
    List<Map<String, Object?>> now() => listOf(core.last<Setting>().value, object);
    await tap(
      t,
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Watch Downloads'),
    );
    expect(now().first, {
      'path': r'C:\Users\me\Downloads',
      'on': false,
      'to': null,
      'versions': false,
    });
    expect(now(), hasLength(3));
    await tap(t, find.text('Screenshots'));
    await tap(t, find.text('iPad').last);
    expect(now()[1]['to'], 'ipad');
    await tap(t, find.text('Keep older versions'));
    expect(now()[1]['versions'], isTrue);
    await tap(t, find.text('Stop watching it'));
    expect(now(), hasLength(2));

    folders.picks = '/data/yfme/files';
    await tap(t, find.text('Add a folder'));
    expect(find.textContaining('yfme writes into this folder itself'), findsOneWidget);
    folders.picks = '/home/me/Scans';
    await tap(t, find.text('Add a folder'));
    expect(now().last['path'], '/home/me/Scans');
  });

  testWidgets('the camera of the phone: albums, and a right that is missing', (t) async {
    await open(t);
    await tap(t, find.text('Camera on this phone'));
    await tap(t, find.text('Screenshots, 212'));
    expect(core.now.settings['albums'], [
      {'id': '2', 'name': 'Screenshots'},
    ]);
    await tap(t, find.text('Screenshots, 212'));
    expect(core.now.settings['albums'], isEmpty);
    await t.tapAt(const Offset(10, 10));
    await settle(t);
    albums.may = false;
    await tap(t, find.text('Camera on this phone'));
    await tap(t, find.text('Choose albums'));
    await tap(t, find.text('Open the settings'));
    expect(albums.opened, 1);
    albums.may = true;
    await tap(t, find.text('I allowed it'));
    expect(find.text('Camera, 4,102'), findsOneWidget);
  });

  testWidgets('plugins: add, allow, key, off, remove', (t) async {
    core.story.plugins = [
      {
        ...core.story.plugins.first,
        'asks': ['net:api.notion.com', 'secret:key'],
      },
      ...core.story.plugins.skip(1),
    ];
    await open(t);
    expect(find.text('Notion export, print, 2 more'), findsOneWidget);
    await tap(t, find.text('Plugins'));
    expect(find.text('Waits until you allow what it wants'), findsOneWidget);
    await tap(
      t,
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Use Notion export'),
    );
    expect(find.text('Send to and read from api.notion.com'), findsOneWidget);
    await tap(t, find.text('Allow it'));
    expect(core.last<AllowPlugin>().permissions, contains('secret:key'));
    await tap(t, find.text('Keep it'));
    expect(find.text('Paste or write it here'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'ntn_1');
    await tap(t, find.text('Keep it'));
    await t.enterText(find.byType(TextField), 'page');
    await tap(t, find.text('Keep it'));
    expect(keys.all['notion'], {'key': 'ntn_1', 'page': 'page'});
    expect(core.last<PluginSecret>().value, 'page');

    await tap(t, find.text('Shout'));
    expect(find.textContaining('1 button on a thing: “Shout it”.'), findsOneWidget);
    await tap(t, find.text('Remove it'));
    expect(core.last<RemovePlugin>().id, 'shout');
    await tap(
      t,
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Use Print'),
    );
    expect((core.last<SwitchPlugin>().id, core.last<SwitchPlugin>().on), ('print', false));

    await tap(t, find.text('Add from a zip'));
    expect(core.last<AddPlugin>().path, '/tmp/Weather.zip');
    expect(find.text('Weather wants to'), findsOneWidget);
    await tap(t, find.text('Not now'));
    core.fails = const AppFailure('not_supported');
    await tap(t, find.text('Add from a zip'));
    expect(find.textContaining('That is no plugin'), findsOneWidget);
  });

  testWidgets('the command line can be copied', (t) async {
    final copied = watchCopies(t);
    await open(t);
    await tap(t, find.text('Command line'));
    await tap(t, iconButton('Copy yfme find invoice'));
    expect(copied, ['yfme find invoice']);
  });

  testWidgets('a terminal that does not know yfme gets the whole path', (t) async {
    final copied = watchCopies(t);
    const at = '/Applications/yfme.app/Contents/Resources/bin/yfme';
    overrides.add(
      computerProvider.overrideWithValue(
        SystemComputer(system: 'macos', app: '/Applications/yfme.app/Contents/MacOS/yfme'),
      ),
    );
    core = ToldCore(on: 'pc');
    await open(t, size: wide);
    await tap(t, find.text('Command line'));
    await tap(t, iconButton('Copy $at'));
    expect(copied, [at]);
  });
}

class _Broken extends ToldCore {
  @override
  Future<Map<String, Object?>> ask(Ask a) async =>
      a.name == 'rules' ? throw const AppFailure('unknown') : super.ask(a);
}
