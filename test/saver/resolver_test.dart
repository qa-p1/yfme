import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/saver/models.dart';
import 'package:yfme/saver/resolver.dart';
import 'package:yfme/saver/sign_ins.dart';

import 'support.dart';

Matcher fails(String code) => throwsA(AppFailure(code));

void main() {
  late Bench b;
  Resolver r() => b.saver.resolver;
  setUp(() => b = Bench()..make());

  const reel = 'https://www.instagram.com/reel/Cxyzreel001/';

  test('a reel: what it is called, who made it, when, and its file', () async {
    b.link(reel, 'reel');
    final post = await r().find(reel);
    expect(post.kind, 'reel');
    expect(post.title, 'One-pot tomato pasta, 15 minutes', reason: '"Video by" says nothing');
    expect(post.caption, startsWith('One-pot tomato pasta, 15 minutes\n400 g pasta'));
    expect(post.creator, '@nonna.cooks');
    expect(post.posted, '2026-03-07');
    expect(post.url, reel);
    expect(post.items.single.length, const Duration(milliseconds: 42300));
    expect(post.size, 15862500 + 349500);
    expect(post.pictures.first, endsWith('t1080.jpg'));
  });

  test('a post with several keeps all of them, in order', () async {
    b.link('https://www.instagram.com/p/CpostAll/', 'carousel');
    final post = await r().find('https://www.instagram.com/p/CpostAll/');
    expect(post.items.map((i) => i.kind), [MediaKind.video, MediaKind.photo, MediaKind.photo]);
    expect(post.title, 'Four days in Lisbon');
    expect(post.kind, 'reel');
    b.link('https://x.com/NASA/status/9', 'two_videos');
    final two = await r().find('https://x.com/NASA/status/9');
    expect((two.items.length, two.kind), (2, 'video'));
  });

  test('a song is sound, and a music video only when the person wants that', () async {
    b.link('https://soundcloud.com/forss/slow-sunday', 'song');
    final s = await r().find('https://soundcloud.com/forss/slow-sunday');
    expect((s.kind, s.items.single.kind, s.sound), ('sound', MediaKind.sound, ''));
    const clip = 'https://www.youtube.com/watch?v=Music000001';
    b.link(clip, 'music_video');
    final v = await r().find(clip);
    expect((v.kind, v.sound), ('video', 'Slow Sunday, Forss'));
    expect((await r().find(clip, soundOnly: true)).kind, 'sound');
    expect(b.python.probes, 2, reason: 'the second look at the same link needs no new question');
  });

  test('a talk is never cut down to its sound', () async {
    const talk = 'https://www.youtube.com/watch?v=LongTitle01';
    b.link(talk, 'long_title');
    expect((await r().find(talk, soundOnly: true)).kind, 'video');
  });

  test('a private post asks for signing in, and a removed one cannot be saved', () async {
    b.link('https://www.instagram.com/p/Cprivate01/', 'private_post');
    await expectLater(r().find('https://www.instagram.com/p/Cprivate01/'), fails('needs_sign_in'));
    b.link('https://www.youtube.com/watch?v=gone', 'removed_post');
    await expectLater(r().find('https://www.youtube.com/watch?v=gone'), fails('cannot_save'));
    b.link('https://films.example/1', 'protected');
    await expectLater(r().find('https://films.example/1'), fails('cannot_save'));
    b.link('https://www.youtube.com/watch?v=live', 'live');
    await expectLater(r().find('https://www.youtube.com/watch?v=live'), fails('cannot_save'));
  });

  test('a failure is not remembered: signing in or a network helps the next time', () async {
    await expectLater(r().find(reel), fails('no_link'));
    b.link(reel, 'reel');
    expect((await r().find(reel)).kind, 'reel');
  });

  test('an answer is good for ten minutes, and gone after signing in', () async {
    b.link(reel, 'reel');
    b.at = DateTime(2026, 12, 22, 12);
    await r().find(reel);
    b.at = DateTime(2026, 12, 22, 12, 9);
    await r().find(reel);
    expect(b.python.probes, 1);
    b.at = DateTime(2026, 12, 22, 12, 11);
    await r().find(reel);
    expect(b.python.probes, 2);
    await b.saver.signIns.keep(signInSites.first, const [
      SiteCookie(name: 'sessionid', value: 'secret'),
    ]);
    await r().find(reel);
    expect(b.python.probes, 3);
    expect(b.python.asked.last['cookies'], b.saver.signIns.cookieFile);
  });

  test('a page is a page: an article, a site nobody knows, a list of videos', () async {
    const news = 'https://news.example/harbour';
    b.link(
      news,
      'article',
      at: page(news, title: 'Harbour opens again', site: 'News'),
    );
    final a = await r().find(news);
    expect((a.isPage, a.kind, a.title, a.site), (true, 'link', 'Harbour opens again', 'News'));
    expect(a.spare, hasLength(1), reason: 'for when there is nothing to read');

    b.engine.pages['https://a.example/x'] = page('https://a.example/x', title: 'X');
    expect((await r().find('https://a.example/x')).isPage, true);

    b.link('https://www.youtube.com/playlist?list=PL1', 'playlist');
    expect((await r().find('https://www.youtube.com/playlist?list=PL1')).isPage, true);
  });

  test('a page about its film gives the film', () async {
    const film = 'https://films.example/a';
    b.engine.pages[film] = page(
      film,
      title: 'A film',
      video: true,
      media: [
        {'url': 'https://films.example/a.mp4', 'kind': 'video'},
      ],
    );
    final post = await r().find(film);
    expect(
      (post.kind, post.items.single.get.parts.single.url),
      ('video', 'https://films.example/a.mp4'),
    );
  });

  test('a film site that yt-dlp cannot read is not saved as an article', () async {
    b.python.answers[reel] = {
      'info': null,
      'error': {'code': 'failed', 'known': true},
    };
    b.engine.pages[reel] = page(reel, title: 'Instagram');
    await expectLater(r().find(reel), fails('cannot_save'));
  });

  test('a post with one picture, where yt-dlp reads videos only', () async {
    const pin = 'https://www.pinterest.com/pin/1/';
    b.engine.pages[pin] = page(pin, title: 'A chair', picture: 'https://i.pinimg.example/c.jpg');
    final post = await r().find(pin);
    expect((post.kind, post.items.single.kind), ('photo', MediaKind.photo));
    expect(post.items.single.get.parts.single.headers, {'Referer': pin});
  });

  test('a file is a file, with its name and size, and needs no yt-dlp', () async {
    const pdf = 'https://a.example/d/rent%20contract.pdf';
    b.engine.pages[pdf] = page(
      pdf,
      kind: 'file',
      mime: 'application/pdf',
      size: 1200,
      name: 'rent contract.pdf',
    );
    final post = await r().find(pdf);
    expect((post.kind, post.title, post.size), ('file', 'rent contract', 1200));
    expect(post.items.single.get.ext, 'pdf');
    for (final (mime, kind) in [
      ('image/png', 'photo'),
      ('video/mp4', 'video'),
      ('audio/mpeg', 'sound'),
      ('image/svg+xml', 'file'),
    ]) {
      final u = 'https://a.example/$kind.$kind';
      b.engine.pages[u] = page(u, kind: 'file', mime: mime, name: 'x.bin');
      expect((await r().find(u)).kind, kind);
    }
  });

  test('a bare stream: the best quality up to the setting, with its sound', () async {
    const s = 'https://a.example/live/master.m3u8';
    b.engine.pages[s] = page(s, kind: 'stream');
    b.engine.streams[s] = [
      for (final h in [2160, 1080, 720])
        {'url': 'https://a.example/$h.m3u8', 'height': h, 'width': h * 16 ~/ 9},
    ];
    b.engine.streams[s]![1]['audio_url'] = 'https://a.example/a.m3u8';
    final get = (await r().find(s)).items.single.get;
    expect(get.parts.map((x) => x.url), [
      'https://a.example/1080.m3u8',
      'https://a.example/a.m3u8',
    ]);
    expect((get.join, get.h), (true, 1080));
    expect((await r().find(s, most: 720)).items.single.get.h, 720);
  });

  test('what is wrong with the way there', () async {
    await expectLater(r().find('ftp://a.example/x'), fails('cannot_save'));
    await expectLater(r().find('not a link'), fails('cannot_save'));
    for (final (status, code) in [(404, 'cannot_save'), (503, 'no_link'), (429, 'no_link')]) {
      final u = 'https://a.example/$status';
      b.engine.pages[u] = page(u, status: status);
      await expectLater(r().find(u), fails(code));
    }
    const x = 'https://www.reddit.com/r/a';
    b.engine.pages[x] = page(x, status: 403);
    await expectLater(r().find(x), fails('needs_sign_in'));
  });

  test('a short link goes on to the real one, but not for ever', () async {
    const short = 'https://vm.tiktok.com/x/';
    b.python.answers[short] = {'kind': 'redirect', 'target': reel};
    b.engine.pages[short] = page(reel);
    b.link(reel, 'reel');
    expect((await r().find(short)).kind, 'reel');
    const round = 'https://a.example/1';
    b.python.answers[round] = {'kind': 'redirect', 'target': 'https://a.example/2'};
    b.python.answers['https://a.example/2'] = {'kind': 'redirect', 'target': round};
    await expectLater(r().find(round), fails('cannot_save'));
  });

  test('the own browser is asked only when the site wants a sign-in', () async {
    await b.saver.signIns.pickBrowser('firefox');
    b.link(reel, 'reel');
    await r().find(reel);
    expect(b.python.asked.single['browser'], null);
    const private = 'https://www.instagram.com/p/Cprivate01/';
    b.link(private, 'private_post');
    await expectLater(r().find(private), fails('needs_sign_in'));
    expect(b.python.asked.map((q) => q['browser']), [null, null, 'firefox']);
  });

  test('a very long title, and one that looks like a path', () async {
    const url = 'https://www.youtube.com/watch?v=LongTitle01';
    b.link(url, 'long_title');
    final t = (await r().find(url)).title;
    expect(t.runes.length, lessThanOrEqualTo(300));
    expect(t, endsWith('…'));
    expect(t, startsWith('../../../etc/passwd'), reason: 'a title may say that. A file name not.');
    expect(clean('a\u202egpj.exe\n\x00b', 90), 'agpj.exe b');
    expect(clean('🎬' * 50, 10), '${'🎬' * 9}…');
    expect(clean('a\r\nb\u0007', 90, lines: true), 'a\nb');
  });

  test('without Python a page is still saved, and a film is not called a page', () async {
    b.python.dead = true;
    b.engine.pages['https://a.example/x'] = page('https://a.example/x', title: 'X');
    expect((await r().find('https://a.example/x')).isPage, true);
    b.engine.pages[reel] = page(reel, video: true);
    await expectLater(r().find(reel), fails('cannot_save'));
  });
}
