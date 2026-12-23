import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake_core.dart';
import 'package:yfme/system/links.dart';
import 'package:yfme/system/share_in.dart';

class _Core extends FakeCore {
  _Core() : super.of(Story.full());
  final drops = <Drop>[];
  AppFailure? fails;

  @override
  Future<String> drop(Drop d) async {
    if (fails case final f?) throw f;
    drops.add(d);
    return super.drop(d);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Drop take(List<SharedItem> items, {String subject = ''}) => ShareIn.take(items, subject: subject);

  group('what becomes of it', () {
    test('a link alone, and one in the middle of a text', () {
      var d = take(const [SharedItem(text: 'https://www.instagram.com/reel/C5/?igsh=x')]);
      expect(d.more['link'], {'url': 'https://www.instagram.com/reel/C5/?igsh=x'});
      expect((d.text, d.kind), (null, ''));
      d = take(const [SharedItem(text: 'Look at this https://a.example/x(1), it is good')]);
      expect(object(d.more['link'])['url'], 'https://a.example/x(1)');
      expect(d.text, 'Look at this , it is good');
      d = take(const [SharedItem(text: 'Tiny house (https://a.example/x).')], subject: 'A page');
      expect(object(d.more['link'])['url'], 'https://a.example/x');
      expect(d.title, 'A page');
    });

    test('text stays text, with a title it is a note', () {
      expect(take(const [SharedItem(text: 'Buy basil')]).toJson(), {
        'kind': '',
        'text': 'Buy basil',
      });
      final d = take(const [SharedItem(text: 'Buy basil')], subject: 'Sunday');
      expect((d.kind, d.title), ('note', 'Sunday'));
    });

    test('files, several of them, a folder, and words beside them', () {
      final d = take(const [
        SharedItem(uri: 'content://media/1', name: 'a.jpg', mime: 'image/jpeg'),
        SharedItem(path: '/tmp/b.mp4', take: true),
        SharedItem(text: 'From the cabin'),
      ]);
      expect([for (final f in d.files) f.role], ['main', 'main']);
      expect(
        (d.files.first.uri, d.files.last.path, d.files.last.take),
        ('content://media/1', '/tmp/b.mp4', true),
      );
      expect(d.note, 'From the cabin');
      expect(
        take(const [SharedItem(path: '/home/me/Project', folder: true)]).files.single.folder,
        isTrue,
      );
    });

    test('what is no address', () {
      expect(linkIn('at 10.30, e.g. there'), isNull);
      expect(linkIn('https://'), isNull);
      expect(linkIn('see HTTPS://A.example/b.'), 'HTTPS://A.example/b');
    });
  });

  group('from the system', () {
    const channel = MethodChannel('io.github.qap1.yfme/share');
    late _Core core;
    late List<MethodCall> calls;
    late ShareIn into;
    Object? Function(MethodCall)? answer;
    setUp(() {
      core = _Core()..still();
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (c) async {
          calls.add(c);
          return answer?.call(c);
        },
      );
      into = ShareIn(core, channel: channel);
    });
    tearDown(() {
      into.close();
      answer = null;
    });

    test('an address of Android is opened when it is kept, and closed after', () async {
      answer = (c) => c.method == 'open'
          ? {'path': '/proc/self/fd/77', 'take': false, 'name': 'film.mp4', 'size': 6 << 30}
          : null;
      const s = Shared([SharedItem(uri: 'content://media/9', mime: 'video/mp4', size: 6 << 30)]);
      into.offer(s);
      expect(calls, isEmpty, reason: 'nothing is opened before it is kept');
      final id = await into.keep(s, ShareIn.take(s.items));
      expect(id, isNotNull);
      final f = core.drops.single.files.single;
      expect((f.path, f.name, f.take), ('/proc/self/fd/77', 'film.mp4', false));
      expect(into.now.value, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(calls.last.method, 'close');
    });

    test('what could not be kept comes back with what was chosen', () async {
      core.fails = const AppFailure('disk_full');
      const s = Shared([SharedItem(text: 'Buy basil')]);
      into.offer(s);
      final id = await into.keep(s, const Drop(text: 'Buy basil', note: 'For Sunday'));
      expect(id, isNull);
      expect(into.now.value!.problem!.code, 'disk_full');
      expect(into.now.value!.drop!.note, 'For Sunday');
    });

    test('words that came with a link wait for the page, once', () async {
      final to = SystemLinks.handOver(Uri.parse('yfme://share?text=Buy%20basil'));
      expect('$to', 'yfme://share');
      expect(into.now.value!.words, 'Buy basil');
      into.now.value = null;
      final later = ShareIn(core, channel: channel);
      expect(later.now.value, isNull);
      later.close();
      final pair = Uri.parse('yfme://x/#p=abc');
      expect(SystemLinks.handOver(pair), pair);
    });

    test('forgetting leaves nothing in the cache, and touches no file of the person', () async {
      final d = Directory.systemTemp.createTempSync('yfme-share');
      addTearDown(() => d.deleteSync(recursive: true));
      final (mine, theirs) = (File('${d.path}/a.jpg'), File('${d.path}/b.jpg'));
      mine.writeAsStringSync('x');
      theirs.writeAsStringSync('x');
      final s = Shared([SharedItem(path: mine.path, take: true), SharedItem(path: theirs.path)]);
      into.offer(s);
      await into.forget(s);
      expect((mine.existsSync(), theirs.existsSync()), (false, true));
      expect(core.drops, isEmpty);
    });

    test('the Inbox: kept there, asked here, and one that is still written', () async {
      final box = Directory.systemTemp.createTempSync('yfme-inbox');
      addTearDown(() => box.existsSync() ? box.deleteSync(recursive: true) : null);
      void put(String name, Map<String, Object?>? list) {
        final d = Directory('${box.path}/$name')..createSync();
        File('${d.path}/a.jpg').writeAsStringSync('x');
        if (list != null) File('${d.path}/share.json').writeAsStringSync(jsonEncode(list));
      }

      put('1', {
        'items': [
          {'path': '../../etc/a.jpg', 'name': 'House.jpg'},
        ],
        'keep': {
          'note': 'The house',
          'collections': ['cabin'],
          'remind': {'at': 1773500000000, 'text': 'The house'},
        },
      });
      put('2', {
        'items': [
          {'text': 'https://a.example/x'},
        ],
      });
      put('0', {
        'items': [
          {'text': 'from the keyboard'},
        ],
        'clip': true,
      });
      put('3', null);
      File('${(Directory('${box.path}/4')..createSync()).path}/share.json').writeAsStringSync('{');
      into.inbox = box.path;
      await Future.wait([into.look(), into.look()]); // the start and coming to the front, at once
      final d = core.drops.single;
      expect(d.files.single.path, '${box.path}/1/a.jpg', reason: 'never outside of its folder');
      expect((d.note, d.collections.single, d.files.single.take), ('The house', 'cabin', true));
      expect(d.remind!.at!.millisecondsSinceEpoch, 1773500000000);
      expect(core.now.clip!.text, 'from the keyboard');
      expect(Directory('${box.path}/0').existsSync(), isFalse);
      expect(into.now.value!.link, 'https://a.example/x');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(Directory('${box.path}/1').existsSync(), isFalse);
      expect(Directory('${box.path}/3').existsSync(), isTrue);
      expect(Directory('${box.path}/4').existsSync(), isTrue);
    });

    test('what was dropped into the window is asked about once, and one after the other', () async {
      final box = Directory.systemTemp.createTempSync('yfme-inbox');
      addTearDown(() => box.existsSync() ? box.deleteSync(recursive: true) : null);
      for (final n in ['1', '2', '3']) {
        final d = Directory('${box.path}/$n')..createSync();
        File('${d.path}/0.jpg').writeAsStringSync('x');
        File('${d.path}/share.json').writeAsStringSync(
          jsonEncode({
            'items': [
              {'path': '0.jpg', 'name': '$n.jpg'},
            ],
          }),
        );
      }
      into.inbox = box.path;
      final came = <String>[];
      final sub = into.came.listen((s) => came.add(s.items.single.fileName));
      addTearDown(sub.cancel);
      String now() => into.now.value!.items.single.fileName;
      Future<void> moment() => Future<void>.delayed(const Duration(milliseconds: 1300));

      await into.look();
      await into.look(); // coming to the front again
      expect(came, ['1.jpg']);
      expect(now(), '1.jpg');

      // What did not work is asked again, and is still the same one.
      core.fails = const AppFailure('disk_full');
      expect(await into.keep(into.now.value!, ShareIn.take(into.now.value!.items)), isNull);
      expect((now(), into.now.value!.problem!.code), ('1.jpg', 'disk_full'));
      core.fails = null;
      expect(await into.keep(into.now.value!, ShareIn.take(into.now.value!.items)), isNotNull);
      await moment();
      expect(Directory('${box.path}/1').existsSync(), isFalse);

      expect(now(), '2.jpg');
      await into.forget(into.now.value!);
      expect(Directory('${box.path}/2').existsSync(), isFalse);
      await moment();
      expect((now(), core.drops.length), ('3.jpg', 1));
      expect(came, ['1.jpg', '1.jpg', '2.jpg', '3.jpg']);
    });
  });
}
