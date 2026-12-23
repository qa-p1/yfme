import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/app.dart';
import 'package:yfme/app/services.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/more/devices.dart';
import 'package:yfme/system/links.dart';
import 'package:yfme/system/phone_extras.dart';
import 'package:yfme/system/save_again.dart';

import '../support/pump.dart';
import '../support/told.dart';

class FakeLinks implements LinksIn {
  final link = StreamController<Uri>.broadcast(sync: true);
  final action = StreamController<String>.broadcast(sync: true);
  @override
  Stream<Uri> get links => link.stream;
  @override
  Stream<String> get actions => action.stream;
}

class QuietPhone extends PhoneChannel {
  QuietPhone() : super(can: true);
  final did = <String>[];
  final talk = StreamController<PhoneSays>.broadcast(sync: true);
  @override
  Future<void> secure({required bool on}) async => did.add('secure $on');
  @override
  Stream<PhoneSays> get says => talk.stream;
}

void main() {
  setUpAll(loadFonts);
  late ToldCore core;
  late FakeLinks links;
  late QuietPhone phone;
  setUp(() {
    core = ToldCore()..still();
    links = FakeLinks();
    phone = QuietPhone();
  });

  Future<void> open(WidgetTester t) async {
    addTearDown(Clock.reset);
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      Yfme(
        key: UniqueKey(),
        core: core,
        overrides: [
          linksInProvider.overrideWithValue(links),
          phoneExtrasProvider.overrideWithValue(phone),
        ],
      ),
    );
    await settle(t);
  }

  test('each part stands alone, and they end in the other order', () async {
    final did = <String>[];
    final s = AppServices([
      Service('a', start: () => did.add('a'), stop: () => did.add('a ends')),
      Service('b', start: () => throw StateError('no')),
      Service('c', start: () async => did.add('c'), stop: () => throw StateError('no')),
    ]);
    await s.start();
    await s.dispose();
    expect(did, ['a', 'c', 'a ends']);
  });

  testWidgets('they start after the first page, and end before the core', (t) async {
    final did = <String>[];
    String? saved;
    await t.pumpWidget(
      Start(
        boot: () async => core,
        services: (_) async => AppServices(
          [Service('x', start: () => did.add('start'), stop: () => did.add('stop'))],
          overrides: [saveAgainProvider.overrideWithValue((id, url) async => saved = url)],
        ),
      ),
    );
    addTearDown(Clock.reset);
    await settle(t);
    expect(did, ['start']);
    final ref = ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
    await ref.read(saveAgainProvider)('a', 'https://x.example');
    expect(saved, 'https://x.example');
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(did, ['start', 'stop']);
  });

  testWidgets('using it is told once a minute; another clock and language too', (t) async {
    var zone = [
      [0, 60],
    ];
    var locale = 'en_GB';
    final a = Activity(core, zone: () => zone, locale: () => locale)..start();
    addTearDown(a.dispose);
    addTearDown(Clock.reset);
    expect(core.told.whereType<Using>(), hasLength(1));
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.tapAt(const Offset(5, 5));
    expect(core.told.whereType<Using>(), hasLength(1));
    Clock.start(Clock.now().add(const Duration(minutes: 2)));
    await t.tapAt(const Offset(5, 5));
    expect(core.told.whereType<Using>(), hasLength(2));
    await a.look();
    expect(core.told.whereType<Setting>(), isEmpty);
    zone = [
      [0, 120],
    ];
    locale = 'hi_IN';
    await a.look();
    expect(core.told.whereType<Setting>().map((s) => s.name), ['zone', 'locale']);
  });

  testWidgets('a link opens its page, with the chat behind it', (t) async {
    await open(t);
    links.link.add(Uri.parse('yfme://devices'));
    await settle(t);
    expect(find.byType(DevicesPage), findsOneWidget);
    links.link.add(Uri.parse('https://evil.example/yfme/#p=x'));
    await settle(t);
    expect(find.textContaining('Join'), findsNothing);
    links.action.add('/search');
    await settle(t);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('a link to join asks first', (t) async {
    await open(t);
    links.link.add(Uri.parse('yfme:#p=abc'));
    await settle(t);
    expect(find.text('Join this chat?'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(core.told.whereType<Join>(), isEmpty);
    links.link.add(Uri.parse('yfme:#p=abc'));
    await settle(t);
    await t.tap(find.text('It is mine, join'));
    await settle(t);
    expect(core.last<Join>().link, 'yfme:#p=abc');
  });

  testWidgets('a gift asks first, and then stands in front', (t) async {
    await open(t);
    links.link.add(Uri.parse('yfme:#g=abc'));
    await settle(t);
    await t.tap(find.text('Keep it'));
    await settle(t);
    expect(core.last<TakeGift>().link, 'yfme:#g=abc');
    expect(find.text('It is in your chat'), findsOneWidget);
    core.fails = const AppFailure('old_code');
    links.link.add(Uri.parse('yfme:#g=abc'));
    await settle(t);
    await t.tap(find.text('Keep it'));
    await settle(t);
    expect(find.text(const AppFailure('old_code').text), findsOneWidget);
  });

  testWidgets('what the phone tells, and hiding yfme among the open apps', (t) async {
    await open(t);
    phone.talk.add(const PhoneCopied({'text': 'hello'}));
    await settle(t);
    expect(core.told.whereType<TakeCopy>(), hasLength(1));
    phone.talk.add(const PhoneOpens('/clipboard'));
    await settle(t);
    expect(find.text('Clipboard'), findsWidgets);
    final was = core.now.on('blur');
    await core.run(Setting('blur', !was));
    await settle(t);
    expect(phone.did.last, 'secure ${!was}');
    await core.run(Setting('blur', was));
    await settle(t);
    expect(phone.did.last, 'secure $was');
  });

  testWidgets('a second start hands over a link, or files to be kept', (t) async {
    await open(t);
    core.raise(const OpenLink('yfme://search?q=basil'));
    await settle(t);
    expect(find.text('basil'), findsWidgets);
    core.raise(const OpenFiles(['/tmp/Rent contract.pdf']));
    await settle(t);
    expect(find.text('Keep it'), findsOneWidget);
    expect(find.textContaining('Rent contract.pdf'), findsWidgets);
  });

  test('one that never answers holds up nobody', () async {
    final came = <String>[];
    final services = AppServices([
      Service('network', start: () => Completer<void>().future),
      Service('shortcuts', start: () async => {'works': <String>[]}),
      Service('saver', start: () => came.add('saver')),
    ], patience: const Duration(milliseconds: 20));
    await services.start();
    expect(came, ['saver']);
    await services.dispose();
  });

  test('what yfme was started with', () {
    final dir = Directory.systemTemp.createTempSync('yfme given');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/a b.pdf')..writeAsStringSync('x');
    final g = Given.of([
      '--hidden',
      file.path,
      file.uri.toString(),
      'gone.txt',
      'yfme://chat',
      'https://a.example',
    ]);
    expect(g.link, Uri.parse('yfme://chat'));
    expect(g.paths, [file.path, file.path]);
  });
}
