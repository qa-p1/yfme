import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/log.dart';
import 'package:yfme/saver/saver.dart';

import 'support.dart';

const reel = 'https://www.instagram.com/reel/Cxyzreel001/';
const reelFile = 'https://scontent.cdninstagram.example/reel-v1080.mp4';
const post = 'https://www.instagram.com/p/CpostAll/';
const song = 'https://soundcloud.com/forss/slow-sunday';

void main() {
  late Bench b;
  setUp(() => b = Bench());

  List<Map<String, Object?>> files(String id) =>
      (b.core.last(id)['files']! as List).cast<Map<String, Object?>>();
  List<Object?> roles(String id) => [for (final f in files(id)) f['role']];

  test('the core asks, and gets a reel with everything about it', () async {
    b.link(reel, 'reel');
    b.core.put('t1', reel);
    // The core takes the files at once, so they are looked at while they are there.
    final sizes = <int>[];
    b.core.onRun = (c) {
      if (c is Saved && c.result['state'] == 'done') {
        for (final f in c.result['files']! as List) {
          sizes.add(File('${(f as Map)['path']}').lengthSync());
        }
      }
    };
    await b.make().start();
    b.core.add(const SaveWanted('t1', reel));
    await until(() => b.core.told('t1').isNotEmpty && b.core.last('t1')['state'] == 'done');
    expect(b.core.told('t1').first, {'state': 'saving', 'part': 0.0});
    final r = b.core.last('t1');
    expect(r['kind'], 'reel');
    expect(r['title'], 'One-pot tomato pasta, 15 minutes');
    expect(r['caption'], contains('600 g tomatoes'));
    expect((r['creator'], r['posted'], r['canonical']), ('@nonna.cooks', '2026-03-07', reel));
    expect(roles('t1'), ['main', 'thumb']);
    expect(files('t1').first, containsPair('ms', 42300));
    expect(files('t1').first, containsPair('w', 1080));
    expect(files('t1').first['name'], 'One-pot tomato pasta, 15 minutes.mp4');
    expect(files('t1')[1]['path'], endsWith('.jpg'));
    expect(sizes, everyElement(greaterThan(0)));
    final spec = b.engine.started.first;
    expect((spec['mux'], (spec['parts']! as List).length), (true, 2));
    await until(() => !Directory(p.join(b.dir, 'done', 't1')).existsSync(), 'tidying up');
  });

  test('a post with several is one thing with several files, each with its own picture', () async {
    b.link(post, 'carousel');
    await b.make().save('t', post);
    expect(b.core.last('t')['state'], 'done');
    final mains = files('t').where((f) => f['role'] == 'main').toList();
    expect(mains, hasLength(3));
    expect(mains.map((f) => f['name']), [
      'Four days in Lisbon 1.mp4',
      startsWith('Four days in Lisbon 2.'),
      startsWith('Four days in Lisbon 3.'),
    ]);
    expect(files('t').where((f) => f['role'] == 'thumb').single['name'], mains.first['name']);
  });

  test('a song stays sound, with its cover', () async {
    b.link(song, 'song');
    await b.make().save('t', song);
    final r = b.core.last('t');
    expect((r['kind'], r['creator']), ('sound', 'Forss'));
    expect(roles('t'), ['main', 'thumb']);
    expect(files('t').first['path'], anyOf(endsWith('.mp3'), endsWith('.m4a')));
  });

  test('sound that cannot be joined comes as a sound track', () async {
    b.link('https://tube.example/w', 'only_webm');
    b.engine.apart = true;
    await b.make().save('t', 'https://tube.example/w');
    expect(roles('t'), containsAll(['main', 'sound']));
  });

  test('a private post and a removed post', () async {
    b
      ..link('https://www.instagram.com/p/Cprivate01/', 'private_post')
      ..link('https://www.youtube.com/watch?v=gone', 'removed_post');
    final s = b.make();
    await s.save('a', 'https://www.instagram.com/p/Cprivate01/');
    await s.save('b', 'https://www.youtube.com/watch?v=gone');
    expect(b.core.last('a'), {'state': 'failed', 'code': 'needs_sign_in'});
    expect(b.core.last('b'), {'state': 'failed', 'code': 'cannot_save'});
  });

  test('a very long title that looks like a path stays in its folder', () async {
    const url = 'https://www.youtube.com/watch?v=LongTitle01';
    b.link(url, 'long_title');
    await b.make().save('../../t', url);
    final path = files('../../t').first['path']! as String;
    expect(p.isWithin(p.join(b.dir, 'done'), path), true);
    expect(p.normalize(path), path);
    expect((b.core.last('../../t')['title']! as String).runes.length, lessThanOrEqualTo(300));
  });

  test('a page is for the core, and a film on it is the way out', () async {
    const news = 'https://news.example/harbour';
    b.link(news, 'article', at: page(news, title: 'Harbour opens again'));
    final s = b.make();
    await s.save('t', news);
    expect(b.core.ran.last, const SavePage('t', news));
    b.core.onRun = (c) => c is SavePage ? throw const AppFailure('cannot_save') : null;
    await s.save('u', news);
    expect((b.core.last('u')['state'], b.core.last('u')['kind']), ('done', 'video'));
    b.engine.pages['https://a.example/x'] = page('https://a.example/x');
    await s.save('v', 'https://a.example/x');
    expect(b.core.last('v'), {'state': 'failed', 'code': 'cannot_save'});
  });

  test('a link to a file gives the file', () async {
    const pdf = 'https://a.example/rent.pdf';
    b.engine.pages[pdf] = page(pdf, kind: 'file', mime: 'application/pdf', name: 'rent.pdf');
    await b.make().save('t', pdf);
    expect((b.core.last('t')['kind'], files('t').single['name']), ('file', 'rent.pdf'));
  });

  test('two at a time, the others wait', () async {
    final s = b.make();
    for (var i = 0; i < 5; i++) {
      final u = 'https://a.example/$i.pdf';
      b.engine.pages[u] = page(u, kind: 'file', mime: 'application/pdf', name: '$i.pdf');
      b.engine.held.add(u);
    }
    final all = [for (var i = 0; i < 5; i++) s.save('t$i', 'https://a.example/$i.pdf')];
    await until(() => b.engine.started.length == 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(b.engine.started, hasLength(2));
    b.engine.release();
    await Future.wait(all);
    expect(b.engine.most, 2);
    expect([for (var i = 0; i < 5; i++) b.core.last('t$i')['state']], everyElement('done'));
  });

  test('asked twice for the same thing, it is done once', () async {
    b.link(reel, 'reel');
    final s = b.make();
    await Future.wait([s.save('t', reel), s.save('t', reel)]);
    expect(b.core.told('t').where((r) => r['state'] == 'done'), hasLength(1));
  });

  test('progress is told at most twice a second', () async {
    b.link(reel, 'reel');
    b.engine.held.add(reelFile);
    b.at = DateTime(2026, 12, 22);
    final s = b.make(pace: const Duration(milliseconds: 500));
    final over = s.save('t', reel);
    await until(() => b.engine.started.isNotEmpty);
    final id = b.engine.started.first['id']! as String;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    for (var i = 1; i <= 100; i++) {
      b.at = b.at!.add(const Duration(milliseconds: 50));
      b.engine.step(id, i, 100);
      await Future<void>.delayed(Duration.zero);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final parts = [
      for (final r in b.core.told('t'))
        if (r['state'] == 'saving') r['part']! as double,
    ];
    expect(parts.length, inInclusiveRange(8, 11));
    expect(parts, [...parts]..sort());
    b.engine.release();
    await over;
  });

  test('a stop at half goes on where it was, after yfme starts again', () async {
    b.link(reel, 'reel');
    b.engine.held.add(reelFile);
    b.core.put('t', reel, save: {'state': 'wait'});
    await b.make().start();
    await until(() => b.core.told('t').any((r) => r['part'] == 0.5), 'half');
    final id = b.engine.started.single['id'];
    await b.saver.dispose();
    expect(b.engine.stopped, [id], reason: 'stopped, and what is there stays');
    expect(b.engine.forgotten, isEmpty);
    expect(b.core.last('t')['state'], 'saving');

    b.core.put('t', reel, save: {'state': 'saving', 'part': 0.5});
    final next = Bench(core: b.core, dir: b.folder)..link(reel, 'reel');
    await next.make().start();
    await until(() => b.core.last('t')['state'] == 'done');
    expect(next.engine.started.first['id'], id, reason: 'the engine finds its half by the id');
  });

  test('of a post with several, what is there is not fetched again', () async {
    b.link(post, 'carousel');
    b.engine.held.add('https://scontent.cdninstagram.example/c3.jpg');
    b.core.put('t', post, save: {'state': 'wait'});
    await b.make().start();
    await until(() => b.engine.urls.any((u) => u.endsWith('c3.jpg')));
    await b.saver.dispose();
    final next = Bench(core: b.core, dir: b.folder)..link(post, 'carousel');
    await next.make().start();
    await until(() => b.core.last('t')['state'] == 'done');
    expect(next.engine.urls.where((u) => u.endsWith('c1.mp4')), isEmpty);
    expect(files('t').where((f) => f['role'] == 'main'), hasLength(3));
  });

  test('a link that ran out is asked for again, a line that broke tried again', () async {
    b.link(reel, 'reel');
    b.engine.trouble[reelFile] = ['network', 'expired', 'http'];
    await b.make().save('t', reel);
    expect(b.core.last('t')['state'], 'done');
    expect(b.python.probes, 2);
  });

  test('no network: it says so, waits, and goes on by itself', () async {
    b.link(reel, 'reel');
    b.engine.trouble[reelFile] = List.filled(4, 'network', growable: true);
    await b.make(waits: const [Duration(milliseconds: 30)]).save('t', reel);
    expect(b.core.last('t'), {'state': 'failed', 'code': 'no_link'});
    await until(() => b.core.last('t')['state'] == 'done');
  });

  test('a full disk: the same, and tryAgain does not wait', () async {
    b.link(reel, 'reel');
    b.engine.trouble[reelFile] = ['disk'];
    final s = b.make();
    await s.save('t', reel);
    expect(b.core.last('t'), {'state': 'failed', 'code': 'disk_full'});
    s.tryAgain();
    await until(() => b.core.last('t')['state'] == 'done');
  });

  test('the core has no room for the files: that is told too', () async {
    b.link(reel, 'reel');
    b.core.onRun = (c) =>
        c is Saved && c.result['state'] == 'done' ? throw const AppFailure('disk_full') : null;
    await b.make().save('t', reel);
    expect(b.core.last('t'), {'state': 'failed', 'code': 'disk_full'});
  });

  test('removed while it is saved: it stops and leaves nothing', () async {
    b.link(reel, 'reel');
    b.engine.held.add(reelFile);
    b.core.put('t', reel);
    final s = b.make();
    await s.start();
    final over = s.save('t', reel);
    await until(() => b.engine.started.isNotEmpty);
    b.core.put('t', reel, removed: true);
    b.core.change({'t'});
    await over;
    expect(b.engine.forgotten, hasLength(1));
    expect(b.core.told('t').map((r) => r['state']).toSet(), {'saving'});
    expect(Directory(p.join(b.dir, 'done', 't')).existsSync(), false);
  });

  test('a thing the core does not know any more is given up quietly', () async {
    b.link(reel, 'reel');
    b.core.onRun = (_) => throw const AppFailure('not_found');
    await b.make().save('t', reel);
    expect(b.core.told('t'), hasLength(1));
    expect(b.engine.started, isEmpty);
  });

  test('the settings: no video, no captions, sound of songs only', () async {
    b.link(reel, 'reel');
    const clip = 'https://www.youtube.com/watch?v=Music000001';
    b.link(clip, 'music_video');
    b.core.settings = {'save_video': false, 'save_captions': false};
    final s = b.make();
    await s.save('t', reel);
    expect((b.core.last('t')['kind'], roles('t').single), ('link', 'thumb'));
    expect(b.core.last('t').containsKey('caption'), false);
    b.core.settings = {'sound_only': true};
    await s.save('u', clip);
    expect(b.core.last('u')['kind'], 'sound');
    b.core.settings = {'video_size': '720'};
    await s.save('v', clip);
    expect(files('v').first['h'], 720);
  });

  test('a picture without its real ending, and a page where a picture should be', () async {
    b.link(reel, 'reel');
    b.engine.bytes['https://scontent.cdninstagram.example/t1080.jpg'] = 'please log in'.codeUnits;
    b.engine.bytes['https://scontent.cdninstagram.example/t640.jpg'] = webp;
    await b.make().save('t', reel);
    expect(files('t')[1]['path'], endsWith('.webp'));
  });

  test('without a picture from the site, one out of the video', () async {
    const film = 'https://a.example/a.mp4';
    b.engine.pages[film] = page(film, kind: 'file', mime: 'video/mp4', name: 'a.mp4');
    final frame = File('${b.folder.path}/frame.jpg')..writeAsBytesSync(jpeg);
    await b
        .make(inside: (path) async => (w: 640, h: 360, ms: 5000, picture: frame.path))
        .save('t', film);
    expect(files('t').first, allOf(containsPair('w', 640), containsPair('ms', 5000)));
    expect(files('t')[1], {'role': 'thumb', 'path': frame.path, 'name': 'a.mp4'});
  });

  group('a computer helps', () {
    void failOnPhone() {
      b.core.put('t', reel, by: phone.id, save: {'state': 'failed', 'code': 'needs_sign_in'});
      b.link(reel, 'reel');
    }

    test('when a phone could not save it, once', () async {
      b = Bench(
        core: FakeCore(me: desk, devices: const [phone]),
      );
      failOnPhone();
      await b.make().start();
      b.core
        ..change({'t'})
        ..change({'t'});
      await until(() => b.core.told('t').isNotEmpty);
      expect(b.core.told('t').single['state'], 'done', reason: 'only a success is told');
    });

    test('and says nothing when it cannot either', () async {
      b = Bench(
        core: FakeCore(me: desk, devices: const [phone]),
      );
      failOnPhone();
      b.link(reel, 'removed_post');
      await b.make().start();
      b.core.change({'t'});
      await until(() => b.python.probes == 1);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(b.core.told('t'), isEmpty);
    });

    test('one computer only, and never a phone', () async {
      const other = Device(id: 'ab', kind: DeviceKind.windows, way: LinkWay.nearby);
      b = Bench(
        core: FakeCore(me: desk, devices: const [phone, other]),
      );
      failOnPhone();
      await b.make().start();
      b.core.change({'t'});
      final c = b;
      b = Bench(
        core: FakeCore(
          me: const Device(id: 'cc', kind: DeviceKind.iphone),
          devices: const [phone],
        ),
      );
      failOnPhone();
      await b.make().start();
      b.core.change({'t'});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((b.python.probes, c.python.probes), (0, 0));
    });
  });

  test('a look for the Share page: quick first, then all of it, and saving asks no more', () async {
    b.link(
      reel,
      'reel',
      at: page(reel, title: 'Nonna', picture: 'https://a.example/p.jpg'),
    );
    final s = b.make();
    final all = await s.looks(reel).toList();
    expect(all.last.sure, true);
    final l = await s.look(reel);
    expect((l.kind, l.title), ('reel', 'One-pot tomato pasta, 15 minutes'));
    expect((l.creator, l.size), ('@nonna.cooks', 15862500 + 349500));
    expect(l.picture, endsWith('t1080.jpg'));
    expect((l.length, l.count), (const Duration(milliseconds: 42300), 1));
    await s.save('t', reel);
    expect(b.python.probes, 1);
  });

  test('a look that finds a problem still has what the page says', () async {
    const url = 'https://www.instagram.com/p/Cprivate01/';
    b.link(
      url,
      'private_post',
      at: page(url, title: 'A post', picture: 'https://a.example/p.jpg'),
    );
    final l = await b.make().look(url);
    expect((l.problem, l.sure), (const AppFailure('needs_sign_in'), true));
    final none = await b.saver.look('https://nowhere.example/');
    expect(none.problem, const AppFailure('no_link'));
    expect(none.site, 'nowhere.example');
  });

  test(
    'cookies and links are never in the log, and cookies never in what the core is told',
    () async {
      b.link(reel, 'reel');
      b.engine.trouble[reelFile] = ['network', 'expired', 'protected'];
      final s = b.make();
      await s.signIns.keep(signInSites.first, const [
        SiteCookie(name: 'sessionid', value: 'topsecret'),
      ]);
      await s.save('t', reel);
      b.engine.trouble.clear();
      await s.save('t', reel);
      final log = Log.last.join('\n');
      for (final word in ['topsecret', 'instagram', 'nonna', 'pasta', 'https:']) {
        expect(log, isNot(contains(word)));
      }
      expect([for (final c in b.core.ran) '${c.toJson()}'].join(), isNot(contains('topsecret')));
      expect(b.python.asked.last['cookies'], endsWith('cookies.txt'));
    },
  );

  test('which browser is signed in where', () async {
    b.python.other['signed'] = (q) => q['browser'] == 'firefox' ? ['instagram'] : 'failed';
    final s = b.make();
    expect(await s.signedInWith('firefox'), {'instagram'});
    await expectLater(s.signedInWith('chrome'), throwsA(const AppFailure('not_found')));
  });
}
