import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/keyboard.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/phone_extras.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/widgets.dart';

import '../support/told.dart';

class _Phone extends PhoneChannel {
  _Phone() : super(can: true);
  final puts = <Map<String, Object?>>[];
  Map<String, Object?>? has;
  @override
  Future<bool> put(Map<String, Object?> copy) async {
    puts.add(copy);
    return true;
  }

  @override
  Future<Map<String, Object?>?> read() async => has;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ToldCore core;
  setUp(() => core = ToldCore()..still());
  tearDown(Clock.reset);

  group('a folder on an iPhone', () {
    Object? answer;
    final asked = <Object?>[];
    setUp(() {
      asked.clear();
      messenger.setMockMethodCallHandler(PhoneChannel.channel, (c) async {
        asked.add((c.arguments as Map)['what']);
        return answer;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(PhoneChannel.channel, null));

    test('is picked for the copy or for something else', () async {
      final phone = PhoneChannel(can: true);
      answer = {'folder': '/stick'};
      expect(await phone.pickFolder(), '/stick');
      expect(await phone.pickFolder(copy: true), '/stick');
      expect(asked, ['folder', 'pick']);
      answer = null;
      expect(await phone.pickFolder(), isNull);
    });

    test('says what to do when nothing came of it', () async {
      final phone = PhoneChannel(can: true);
      for (final (key, code) in [('held', 'folder_held'), ('failed', 'folder_failed')]) {
        answer = {key: true};
        await expectLater(phone.pickFolder(), throwsA(AppFailure(code)));
        expect(AppFailure(code).text, isNot(const AppFailure('unknown').text));
      }
    });
  });

  group('copies from other devices', () {
    var n = 0;
    void copied(String by, String text) {
      core.story.add('new${n++}', 'clip', Clock.now().add(Duration(seconds: n)), {
        'clip': 'text',
        'text': text,
      }, by: by);
      core.become((s) => s);
    }

    late _Phone phone;
    late FollowClip follow;
    setUp(() {
      phone = _Phone();
      follow = FollowClip(core, phone);
    });
    tearDown(() => follow.stop());

    test('go on the clipboard, and what was there before the start does not', () async {
      await pumpEventQueue();
      expect(phone.puts, isEmpty);
      copied('pc', 'DE12   3456');
      await pumpEventQueue();
      expect(phone.puts.single['text'], 'DE12   3456');
      expect(phone.puts.single['say'], endsWith('copied “DE12 3456”'));
      expect(phone.puts.single['follow'], isTrue);
      core.become((s) => s);
      await pumpEventQueue();
      expect(phone.puts, hasLength(1));
    });

    test('not its own, not while several wait, and not when it is switched off', () async {
      copied(core.me, 'mine');
      await core.run(const PasteInOrder(['copy1', 'copy2']));
      copied('pc', 'while two wait');
      await core.run(const PasteInOrder([]));
      await core.run(const Setting('clip_watch', false));
      copied('pc', 'switched off');
      await pumpEventQueue();
      expect(phone.puts, isEmpty);
    });
  });

  group('the list of the keyboard', () {
    test('has reels with their address, and never a hidden one', () async {
      final all = await KeyboardLists.reels(core);
      expect(all, isNotEmpty);
      expect(all.length, lessThanOrEqualTo(KeyboardLists.most));
      for (final r in all) {
        expect(str(r['url']), startsWith('http'));
        expect(str(r['title']), isNotEmpty);
      }
      final first = str(all.first['id']);
      final t = core.story.things[first]!;
      core.story.things[first] = t.copyWith(f: {...t.f, 'hidden': true});
      expect((await KeyboardLists.reels(core)).map((r) => r['id']), isNot(contains(first)));
      expect(await KeyboardLists.reels(ToldCore(empty: true)), isEmpty);
    });

    test('the share sheet gets the collections and the other devices', () async {
      final into = await KeyboardLists.into(core);
      expect(listOf(into['collections'], object).map((c) => c['name']), contains('Recipes'));
      final devices = listOf(into['devices'], object).map((d) => d['id']);
      expect(devices, contains('pc'));
      expect(devices, isNot(contains(core.me)));
    });

    test('is written whole, and only when it is another one', () async {
      final dir = Directory.systemTemp.createTempSync('yfme-keys');
      addTearDown(() => dir.deleteSync(recursive: true));
      var told = 0;
      final lists = KeyboardLists(core, folder: () async => dir, changed: () async => told++);
      await lists.write();
      final file = File('${dir.path}/keyboard/reels.json');
      expect(jsonDecode(file.readAsStringSync()), isA<List<Object?>>());
      expect(Directory('${dir.path}/keyboard').listSync(), hasLength(2));
      file.deleteSync();
      await lists.write();
      expect(file.existsSync(), isFalse, reason: 'nothing new, nothing written');
      expect(told, 2, reason: 'the copies may be new all the same');
      await lists.stop();
    });
  });

  group('the widgets', () {
    test('show the last copy, and nothing while yfme is locked', () async {
      final now = await PhoneWidgets.shown(core);
      expect(now['text'], isNotEmpty);
      expect(now['by'], isNotEmpty);
      await core.run(const Setting('lock', true));
      expect((await PhoneWidgets.shown(core)).values.toSet(), {''});
    });

    test('never a code from a text message', () async {
      await core.run(const Setting('codes_to_pc', true));
      await core.drop(
        const Drop(
          kind: 'clip',
          text: '482913',
          more: {
            'clip': 'text',
            'facts': [
              {'f': 'code', 'v': '482913'},
            ],
          },
        ),
      );
      expect(core.now.clip!.text, '482913');
      expect((await PhoneWidgets.shown(core))['text'], isEmpty);
    });

    test('are told only what is new', () async {
      final given = <Map<String, String>>[];
      final w = PhoneWidgets(core, give: (m) async => given.add(m));
      await w.look();
      await w.look();
      expect(given, hasLength(1));
      await core.run(const Setting('lock', true));
      await w.look();
      expect(given, hasLength(2));
      await w.stop();
    });
  });

  group('the channel', () {
    tearDown(() {
      messenger
        ..setMockMethodCallHandler(PhoneChannel.channel, null)
        ..setMockMethodCallHandler(const MethodChannel('io.github.qap1.yfme/share'), null);
    });
    Future<Object?> tell(String what, Map<String, Object?> about) async {
      const codec = StandardMethodCodec();
      ByteData? got;
      await messenger.handlePlatformMessage(
        PhoneChannel.channel.name,
        codec.encodeMethodCall(MethodCall(what, about)),
        (d) => got = d,
      );
      return got == null ? null : codec.decodeEnvelope(got!);
    }

    test('places, "Stop", and all of a long copy', () async {
      final said = <PhoneSays>[];
      final sub = PhoneChannel(can: true).says.listen(said.add);
      await tell('place', {'thing': 'keys', 'inside': true});
      await tell('stay', {'on': false});
      await tell('something new', {});
      await pumpEventQueue();
      expect(said, hasLength(2));
      expect((said.first as PhonePlace).inside, isTrue);
      PhoneChannel.whole = (id) async => 'all of $id';
      addTearDown(() => PhoneChannel.whole = null);
      expect(await tell('whole', {'id': 'copy6'}), 'all of copy6');
      await sub.cancel();
    });

    test(
      'a folder that has only an address is brought in, and says when the phone is full',
      () async {
        var answer = <String, Object?>{'path': '/data/Inbox/1/Trip', 'take': true, 'name': 'Trip'};
        var full = false;
        messenger.setMockMethodCallHandler(const MethodChannel('io.github.qap1.yfme/share'), (
          c,
        ) async {
          if (full) throw PlatformException(code: 'disk_full');
          return answer;
        });
        const f = DropFile(uri: 'content://x/tree/1', folder: true);
        final got = await SystemPicker.readable(f);
        expect((got.path, got.folder, got.take, got.uri), ('/data/Inbox/1/Trip', true, true, null));
        const there = DropFile(path: '/a');
        expect(await SystemPicker.readable(there), there);
        full = true;
        await expectLater(
          SystemPicker.readable(f),
          throwsA(isA<AppFailure>().having((e) => e.code, 'code', 'disk_full')),
        );
        answer = const {};
        full = false;
        await expectLater(SystemPicker.readable(f), throwsA(isA<AppFailure>()));
      },
    );

    test('Paste takes a picture as a file of its own, and text as text', () async {
      final phone = _Phone()..has = {'picture': '/data/Inbox/clip-1/a.png'};
      final paste = SystemPaste(core, phone: phone);
      final f = (await paste.read()).files.single;
      expect((f.path, f.take), ('/data/Inbox/clip-1/a.png', true));
      phone.has = {'text': 'hello'};
      expect((await paste.read()).text, 'hello');
      expect(await paste.put({'text': 'back'}), isTrue);
      expect(phone.puts.single['text'], 'back');
    });
  });
}
