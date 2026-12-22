import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/log.dart';
import 'package:yfme/saver/sign_ins.dart';

import 'support.dart';

void main() {
  late Directory dir;
  late List<String> written;
  var now = DateTime(2026, 12, 22);
  SignIns make() => SignIns(
    folder: dir.path,
    writePrivate: (path, text) async {
      written.add(path);
      await File(path).writeAsString(text);
    },
    now: () => now,
  );
  setUp(() {
    dir = folderFor();
    written = [];
    now = DateTime(2026, 12, 22);
  });

  Site site(String id) => signInSites.firstWhere((s) => s.id == id);
  final instagram = site('instagram');

  test('which address belongs to which site', () {
    final s = make();
    expect(s.siteOf('https://www.instagram.com/reel/1/').id, 'instagram');
    expect(s.siteOf('https://twitter.com/a/status/1').id, 'x');
    expect(s.siteOf('https://notinstagram.com/').id, 'notinstagram.com');
    expect(s.siteOf('https://videos.bbc.co.uk/1').id, 'bbc.co.uk');
    expect(s.siteOf('https://a.b.example.org/1').start.toString(), 'https://example.org/');
    for (final x in signInSites) {
      expect(x.start.scheme, 'https');
      expect(x.owns(x.start.host), true, reason: x.id);
      expect(x.proof, isNotEmpty);
    }
  });

  test('cookies show whether it worked', () {
    final s = make();
    bool worked(Site x, List<String> names, {String domain = '', String value = 'v'}) =>
        s.worked(x, [for (final n in names) SiteCookie(name: n, value: value, domain: domain)]);
    expect(worked(instagram, ['csrftoken', 'mid']), false);
    expect(worked(instagram, ['csrftoken', 'sessionid']), true);
    expect(worked(instagram, ['sessionid'], value: ''), false);
    expect(worked(instagram, ['sessionid'], domain: '.facebook.com'), false);
    expect(worked(site('facebook'), ['c_user']), false, reason: 'both are needed');
    expect(worked(site('facebook'), ['c_user', 'xs']), true);
    expect(worked(Site.other('a.example'), ['anything']), false, reason: 'the person says so');
    expect(s.addresses(site('x')).map((u) => u.host), contains('www.twitter.com'));
  });

  test('a sign-in is kept, read again, and taken away', () async {
    final s = make();
    var told = 0;
    s.changes.listen((_) => told++);
    expect((s.cookieFile, s.signedIn(instagram)), (null, false));
    await s.keep(instagram, [
      const SiteCookie(name: 'sessionid', value: 'secret', domain: '.instagram.com'),
      const SiteCookie(name: 'mid', value: 'm'),
      const SiteCookie(name: 'ds_user', value: 'd', domain: 'www.instagram.com', path: '/a'),
      const SiteCookie(name: 'other', value: 'x', domain: 'evil.example'),
      const SiteCookie(name: 'bad', value: 'a\tb\n.x.com\tTRUE'),
    ]);
    expect(s.signedIn(instagram), true);
    final lines = File(s.cookieFile!).readAsLinesSync();
    expect(lines.first, '# Netscape HTTP Cookie File');
    expect(lines, hasLength(4));
    expect(lines[1], startsWith('.instagram.com\tTRUE\t/\tTRUE\t'));
    expect(lines[1], endsWith('\tsessionid\tsecret'));
    expect(lines[3], startsWith('www.instagram.com\tFALSE\t/a\t'));

    await s.keep(site('x'), const [SiteCookie(name: 'auth_token', value: 'y')]);
    final again = make();
    expect((again.signedIn(instagram), again.signedIn(site('x'))), (true, true));
    await again.signOut(instagram);
    expect((again.signedIn(instagram), again.signedIn(site('x'))), (false, true));
    expect(File(again.cookieFile!).readAsStringSync(), isNot(contains('secret')));
    await again.signOut(site('x'));
    expect(again.cookieFile, null);
    expect(File('${dir.path}/cookies.txt').existsSync(), false);
    expect(told, 2);
    expect(written.toSet(), {'${dir.path}/cookies.txt'}, reason: 'only through the private way');
  });

  test('signing in again replaces the old one', () async {
    final s = make();
    await s.keep(instagram, const [
      SiteCookie(name: 'sessionid', value: 'old'),
      SiteCookie(name: 'extra', value: 'old'),
    ]);
    await s.keep(instagram, const [SiteCookie(name: 'sessionid', value: 'new')]);
    expect(File(s.cookieFile!).readAsStringSync(), allOf(contains('new'), isNot(contains('old'))));
  });

  test('two changes at once lose nothing', () async {
    final s = make();
    await Future.wait([
      s.keep(instagram, const [SiteCookie(name: 'sessionid', value: 'a')]),
      s.keep(site('x'), const [SiteCookie(name: 'auth_token', value: 'b')]),
      s.keep(site('reddit'), const [SiteCookie(name: 'reddit_session', value: 'c')]),
    ]);
    expect(signInSites.where(s.signedIn).map((x) => x.id), ['instagram', 'x', 'reddit']);
  });

  test('a sign-in ends by itself', () async {
    final s = make();
    await s.keep(instagram, [
      SiteCookie(name: 'sessionid', value: 'a', expires: DateTime(2026, 12, 24)),
    ]);
    expect(s.signedIn(instagram), true);
    now = DateTime(2026, 12, 25);
    expect(s.signedIn(instagram), false);
  });

  test('another site shows up once somebody signed in there', () async {
    final s = make();
    expect(s.sites, signInSites);
    await s.keep(Site.other('members.tube.example'), const [SiteCookie(name: 'a', value: 'b')]);
    expect(s.sites.last.id, 'tube.example');
    expect(s.signedIn(s.sites.last), true);
  });

  test('the browser on Linux is remembered, and only one that is known', () async {
    final s = make();
    await s.pickBrowser('firefox');
    expect(make().browser, 'firefox');
    await expectLater(s.pickBrowser('firefox --evil'), throwsArgumentError);
    await s.pickBrowser(null);
    expect(make().browser, null);
    await s.pickBrowser('brave');
    await s.signOutEverywhere();
    expect((s.browser, make().browser), (null, null));
  });

  test('nothing secret can be printed', () async {
    final s = make();
    const c = SiteCookie(name: 'sessionid', value: 'secret');
    expect('$c', isNot(contains('secret')));
    await s.keep(instagram, const [c]);
    expect(Log.last.join(), isNot(contains('secret')));
  });
}
