import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// A site that shows some or all of its posts only to people who are signed in.
@immutable
class Site {
  const Site(this.id, this.name, this._start, this.domains, this.proof, {this.needed = true});
  final String id;
  final String name;
  final String _start;

  /// The site's own domains. Its cookies are kept from these only.
  final List<String> domains;

  /// Cookies that are there only after signing in. One of these groups has to be complete.
  /// Empty for a site that yfme does not know: then the person says that they are done.
  final List<List<String>> proof;

  /// False when most of it can be saved without signing in.
  final bool needed;

  /// Where signing in starts.
  Uri get start => Uri.parse(_start);

  /// A site that is not in the list. It is shown once somebody signed in there.
  factory Site.other(String host) {
    final parts = host.toLowerCase().split('.');
    final short =
        parts.length > 2 &&
        RegExp(r'^(co|com|org|net|ac|gov|edu)$').hasMatch(parts[parts.length - 2]);
    final keep = short ? 3 : 2;
    final name = parts.length <= keep
        ? parts.join('.')
        : parts.sublist(parts.length - keep).join('.');
    return Site(name, name, 'https://$name/', [name], const []);
  }

  bool owns(String host) {
    final h = host.toLowerCase();
    return domains.any((d) => h == d || h.endsWith('.$d'));
  }
}

const signInSites = [
  Site(
    'instagram',
    'Instagram',
    'https://www.instagram.com/accounts/login/',
    ['instagram.com'],
    [
      ['sessionid'],
    ],
  ),
  Site(
    'tiktok',
    'TikTok',
    'https://www.tiktok.com/login',
    ['tiktok.com'],
    [
      ['sessionid'],
    ],
    needed: false,
  ),
  Site(
    'x',
    'X',
    'https://x.com/i/flow/login',
    ['x.com', 'twitter.com'],
    [
      ['auth_token'],
    ],
  ),
  Site(
    'facebook',
    'Facebook',
    'https://m.facebook.com/login/',
    ['facebook.com'],
    [
      ['c_user', 'xs'],
    ],
  ),
  Site(
    'youtube',
    'YouTube',
    'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F',
    ['youtube.com', 'google.com'],
    [
      ['LOGIN_INFO'],
    ],
    needed: false,
  ),
  Site(
    'reddit',
    'Reddit',
    'https://www.reddit.com/login/',
    ['reddit.com'],
    [
      ['reddit_session'],
    ],
    needed: false,
  ),
  Site(
    'vimeo',
    'Vimeo',
    'https://vimeo.com/log_in',
    ['vimeo.com'],
    [
      ['vimeo'],
    ],
    needed: false,
  ),
];

/// One cookie, as the web view gives it.
@immutable
class SiteCookie {
  const SiteCookie({
    required this.name,
    required this.value,
    this.domain = '',
    this.path = '/',
    this.secure = true,
    this.expires,
  });
  final String name;
  final String value;

  /// Empty when the system does not say it, as on Android. Then it is the site's own.
  final String domain;
  final String path;
  final bool secure;
  final DateTime? expires;

  /// Never the value: this can end up in a log.
  @override
  String toString() => 'SiteCookie';
}

/// The person's sign-ins at sites. They are in one cookie file in the data folder, which only its owner can
/// read. They are never synced, never in a backup and never in the log.
///
/// Where a web view works, the site's own page is opened at [Site.start]; after each page the screen asks
/// [worked] with the cookies of [addresses], and then calls [keep]. On Linux the person picks a browser they are
/// signed in with ([pickBrowser]) and yt-dlp reads the sign-in from it.
class SignIns {
  SignIns({
    required this.folder,
    required Future<void> Function(String path, String text) writePrivate,
    DateTime Function()? now,
  }) : _write = writePrivate,
       _now = now ?? DateTime.now {
    _read();
  }

  /// The data folder. The core wipes `cookies.txt` in it when this device is removed.
  final String folder;
  final Future<void> Function(String path, String text) _write;
  final DateTime Function() _now;

  // At once: whoever saves right after signing in must not get an old answer.
  final _changes = StreamController<void>.broadcast(sync: true);
  List<_Line> _lines = const [];
  String? _browser;
  Future<void> _busy = Future.value();

  File get _file => File('$folder/cookies.txt');
  File get _picked => File('$folder/saver/browser');

  /// Tells when somebody signed in or out.
  Stream<void> get changes => _changes.stream;

  /// The sites in the list, and others where somebody signed in.
  List<Site> get sites => [
    ...signInSites,
    for (final h in {
      for (final l in _lines)
        if (!signInSites.any((s) => s.owns(l.host))) Site.other(l.host).id,
    })
      Site.other(h),
  ];

  /// The site a link belongs to: where to sign in when it says `needs_sign_in`.
  Site siteOf(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return signInSites.where((s) => s.owns(host)).firstOrNull ?? Site.other(host);
  }

  bool signedIn(Site s) {
    final names = [
      for (final l in _lines)
        if (s.owns(l.host) && !l.over(_now())) l.name,
    ];
    return s.proof.isEmpty ? names.isNotEmpty : _proves(s, names);
  }

  /// Whether cookies of the web view show that signing in worked.
  bool worked(Site s, Iterable<SiteCookie> cookies) => _proves(s, [
    for (final c in cookies)
      if (c.value.isNotEmpty && (c.domain.isEmpty || s.owns(_bare(c.domain)))) c.name,
  ]);

  static bool _proves(Site s, List<String> names) => s.proof.any((g) => g.every(names.contains));

  /// The addresses to ask the web view's cookies for.
  List<Uri> addresses(Site s) => [
    for (final d in s.domains) ...[Uri.https(d), Uri.https('www.$d')],
  ];

  /// Keeps a sign-in. What was kept of this site before is replaced.
  Future<void> keep(Site s, Iterable<SiteCookie> cookies) => _change(() async {
    final later = _now().add(const Duration(days: 180));
    final fresh = <_Line>[];
    for (final c in cookies) {
      final host = c.domain.isEmpty ? s.domains.first : _bare(c.domain);
      final odd = '${c.name}${c.value}${c.path}'.contains(RegExp('[\t\r\n]'));
      if (c.name.isEmpty || odd || !s.owns(host)) continue;
      final wide = c.domain.isEmpty || c.domain.startsWith('.');
      final line = _Line(
        wide ? '.$host' : host,
        c.path.isEmpty ? '/' : c.path,
        c.secure,
        (c.expires ?? later).millisecondsSinceEpoch ~/ 1000,
        c.name,
        c.value,
      );
      fresh.removeWhere((l) => l.same(line));
      fresh.add(line);
    }
    await _put([..._lines.where((l) => !s.owns(l.host)), ...fresh]);
  });

  Future<void> signOut(Site s) => _change(() async {
    await _put([..._lines.where((l) => !s.owns(l.host))]);
  });

  Future<void> signOutEverywhere() => _change(() async {
    await _put(const []);
    if (_picked.existsSync()) _picked.deleteSync();
    _browser = null;
  });

  /// The cookie file for the saver, or null when there is no sign-in.
  String? get cookieFile => _lines.isEmpty ? null : _file.path;

  // ---- Linux: the browser the person is signed in with ----

  /// The names yt-dlp knows them by, and what to show.
  static const browsers = {
    'firefox': 'Firefox',
    'chrome': 'Chrome',
    'chromium': 'Chromium',
    'brave': 'Brave',
    'edge': 'Edge',
    'opera': 'Opera',
    'vivaldi': 'Vivaldi',
  };

  /// True where signing in goes over the person's own browser, not over a web view.
  static bool get overBrowser => Platform.isLinux;

  String? get browser => _browser;

  Future<void> pickBrowser(String? id) => _change(() async {
    if (id != null && !browsers.containsKey(id)) throw ArgumentError('unknown browser');
    if (id == null) {
      if (_picked.existsSync()) _picked.deleteSync();
    } else {
      await _picked.parent.create(recursive: true);
      await _picked.writeAsString(id);
    }
    _browser = id;
  });

  /// What the extractor needs to look for sign-ins in a browser: names of cookies, nothing secret.
  static Map<String, Object?> get question => {
    for (final s in signInSites) s.id: {'domains': s.domains, 'proof': s.proof},
  };

  // ---- the file ----

  /// One change after the other, so that two never write over each other.
  Future<void> _change(Future<void> Function() what) {
    final mine = _busy.then((_) => what()).whenComplete(() {
      if (!_changes.isClosed) _changes.add(null);
    });
    _busy = mine.catchError((Object _) {});
    return mine;
  }

  static String _bare(String domain) =>
      (domain.startsWith('.') ? domain.substring(1) : domain).toLowerCase();

  void _read() {
    if (_file.existsSync()) {
      _lines = [for (final l in _file.readAsLinesSync()) ?_Line.read(l)];
    }
    if (_picked.existsSync()) {
      final b = _picked.readAsStringSync().trim();
      if (browsers.containsKey(b)) _browser = b;
    }
  }

  Future<void> _put(List<_Line> lines) async {
    if (lines.isEmpty) {
      if (_file.existsSync()) await _file.delete();
    } else {
      await _write(_file.path, '# Netscape HTTP Cookie File\n${lines.join('\n')}\n');
    }
    _lines = lines;
  }

  Future<void> dispose() => _changes.close();
}

class _Line {
  _Line(this.domain, this.path, this.secure, this.expires, this.name, this.value);
  final String domain;
  final String path;
  final bool secure;
  final int expires;
  final String name;
  final String value;

  static _Line? read(String line) {
    final f = line.split('\t');
    if (line.startsWith('# ') || f.length < 7) return null;
    return _Line(f[0], f[2], f[3] == 'TRUE', int.tryParse(f[4]) ?? 0, f[5], f[6]);
  }

  String get host => SignIns._bare(domain);
  bool over(DateTime now) => expires > 0 && expires * 1000 < now.millisecondsSinceEpoch;
  bool same(_Line o) => domain == o.domain && path == o.path && name == o.name;

  @override
  String toString() => [
    domain,
    domain.startsWith('.') ? 'TRUE' : 'FALSE',
    path,
    secure ? 'TRUE' : 'FALSE',
    '$expires',
    name,
    value,
  ].join('\t');
}
