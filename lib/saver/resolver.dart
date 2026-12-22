import 'dart:async';

import '../core/failure.dart';
import '../core/json.dart';
import 'engine.dart';
import 'extractor.dart';
import 'models.dart';
import 'options.dart';
import 'sign_ins.dart';

/// What two looks at a link gave: at the page itself, and yt-dlp's. Either can be missing.
class _Seen {
  _Seen(this.at);
  final DateTime at;
  PageProbe? page;
  Map<String, Object?>? media;
  ExtractorFailure? failure;
}

/// Finds out what a link leads to, and picks what to save of it.
class Resolver {
  Resolver({
    required this.engine,
    required this.extractor,
    required this.signIns,
    this.ready,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _signs = signIns.changes.listen((_) => _known.clear());
  }
  final SaverEngine engine;
  final Extractor extractor;
  final SignIns signIns;

  /// Starts yt-dlp the first time it is needed.
  final Future<void> Function()? ready;
  final DateTime Function() _now;
  late final StreamSubscription<void> _signs;

  /// Answers are good for a while: the Share page looks, and saving a moment later need not look again. The
  /// addresses in them stop working after some hours at most sites.
  static const _good = Duration(minutes: 10);
  final _known = <String, Future<_Seen>>{};

  /// What is behind [url], with at most [most] lines (null: the best). [soundOnly] keeps songs without their
  /// video. [early] is called with what the page says while yt-dlp still looks. [fresh] looks again.
  /// Throws `needs_sign_in`, `cannot_save` or `no_link`.
  Future<Post> find(
    String url, {
    int? most = 1080,
    bool soundOnly = false,
    bool fresh = false,
    void Function(LinkLook)? early,
  }) => _find(url, _Want(most, soundOnly), fresh, early, 0);

  Future<Post> _find(
    String url,
    _Want want,
    bool fresh,
    void Function(LinkLook)? early,
    int depth,
  ) async {
    final address = Uri.tryParse(url);
    if (address == null ||
        !const {'http', 'https'}.contains(address.scheme) ||
        address.host.isEmpty) {
      throw const AppFailure('cannot_save');
    }
    final seen = await _see(url, fresh, early);
    final target = str(seen.media?['target']);
    if (seen.media?['kind'] == 'redirect' && target.isNotEmpty && target != url) {
      if (depth < 3) return _find(target, want, fresh, early, depth + 1);
      throw const AppFailure('cannot_save');
    }
    return _judge(url, seen, want);
  }

  Future<_Seen> _see(String url, bool fresh, void Function(LinkLook)? early) async {
    final old = fresh ? null : _known[url];
    if (old != null) {
      final seen = await old;
      if (_now().difference(seen.at).abs() < _good) return seen;
    }
    final mine = _look(url, early);
    if (_known.length > 20) _known.remove(_known.keys.first);
    _known[url] = mine;
    final seen = await mine;
    // Something that failed is asked again the next time.
    if (seen.media == null && identical(_known[url], mine)) unawaited(_known.remove(url));
    return seen;
  }

  Future<_Seen> _look(String url, void Function(LinkLook)? early) async {
    final seen = _Seen(_now());
    final media = _ask(url).then<void>(
      (m) => seen.media = m,
      onError: (Object e) =>
          seen.failure = e is ExtractorFailure ? e : const ExtractorFailure('failed'),
    );
    final page = engine.probe(url).then<void>((p) {
      seen.page = p;
      if (seen.media == null && p.status < 400) early?.call(_quick(url, p));
    }, onError: (Object _) {});
    // A file needs no second opinion.
    await Future.any([
      media,
      page.then((_) => seen.page?.kind == 'file' && seen.page!.status < 400 ? null : media),
    ]);
    final m = seen.media;
    final settled = const {'media', 'several'}.contains(m?['kind']) && !_loose(m!);
    if (!settled) await page;
    return seen;
  }

  /// yt-dlp only looked through the page, it does not know the site.
  static bool _loose(Map<String, Object?> m) =>
      const {'Generic', 'HTML5MediaEmbed'}.contains(m['site']);

  Future<Map<String, Object?>> _ask(String url) async {
    await ready?.call();
    try {
      return await extractor.probe(url, cookies: signIns.cookieFile);
    } on ExtractorFailure catch (e) {
      final b = signIns.browser;
      if (e.code != 'login' || b == null) rethrow;
      // The person's own browser is asked only when the site wants a sign-in.
      return extractor.probe(url, cookies: signIns.cookieFile, browser: b);
    }
  }

  LinkLook _quick(String url, PageProbe p) => switch (p.kind) {
    'file' => LinkLook.of(_file(p)),
    'stream' => LinkLook(url: url, kind: 'video', site: hostOf(url)),
    _ => LinkLook(
      url: url,
      kind: p.videoPage ? 'video' : 'link',
      title: clean(p.title, 300),
      site: p.site.isEmpty ? hostOf(url) : clean(p.site, 100),
      picture: p.picture.isEmpty ? null : p.picture,
    ),
  };

  Future<Post> _judge(String url, _Seen seen, _Want want) async {
    final page = seen.page;
    final there = page != null && page.status < 400;
    if (there && page.kind == 'file') return _file(page);
    if (there && page.kind == 'stream') return _stream(page.url, want);

    final m = seen.media;
    if (m != null) {
      final post = _post(url, m, want);
      switch (m['kind']) {
        case 'media' || 'several':
          if (post == null) throw const AppFailure('cannot_save');
          // yt-dlp also finds an advertisement in the middle of an article. The article is what was meant.
          if (_loose(m) && there && !page.videoPage) return _page(page, spare: post.items);
          return post;
        case 'playlist' when there:
          return _page(page);
      }
      if (!there) throw _unreachable(url, page);
      return _page(page);
    }

    final e = seen.failure ?? const ExtractorFailure('failed');
    if (page == null) {
      throw switch (e) {
        ExtractorFailure(code: 'login', known: true) => const AppFailure('needs_sign_in'),
        ExtractorFailure(code: 'unavailable' || 'protected' || 'geo', known: true) =>
          const AppFailure('cannot_save'),
        _ => const AppFailure('no_link'),
      };
    }
    if (e.known) {
      switch (e.code) {
        case 'login':
          throw const AppFailure('needs_sign_in');
        case 'unavailable' || 'protected' || 'geo':
          throw const AppFailure('cannot_save');
        case 'network' || 'timeout':
          throw const AppFailure('no_link');
      }
    }
    if (!there) throw _unreachable(url, page);
    final picture = _pagePicture(url, page);
    if (picture != null) return picture;
    // The site has films and yt-dlp could not read this one: an article of it would only look like success.
    if (e.known && e.code == 'failed') throw const AppFailure('cannot_save');
    final found = _inPage(page);
    if (page.videoPage) {
      if (found.isEmpty && e.code == 'offline') throw const AppFailure('cannot_save');
      if (found.isNotEmpty) {
        return Post(
          url: page.url,
          title: _title(page.title, page.about),
          caption: clean(page.about, 20000, lines: true),
          site: page.site,
          kind: found.first.kind == MediaKind.sound ? 'sound' : 'video',
          pictures: [if (page.picture.isNotEmpty) page.picture],
          items: found,
        );
      }
    }
    return _page(page, spare: found);
  }

  AppFailure _unreachable(String url, PageProbe? page) => switch (page?.status ?? 0) {
    401 || 403 when signInSites.any((s) => s.owns(Uri.parse(url).host)) => const AppFailure(
      'needs_sign_in',
    ),
    0 || >= 500 || 429 || 408 => const AppFailure('no_link'),
    _ => const AppFailure('cannot_save'),
  };

  Post _page(PageProbe p, {List<Item> spare = const []}) => Post(
    url: p.url,
    title: clean(p.title, 300),
    site: p.site.isEmpty ? hostOf(p.url) : clean(p.site, 100),
    kind: 'link',
    pictures: [if (p.picture.isNotEmpty) p.picture],
    spare: spare,
  );

  /// The film or sound that a page itself points to, when yt-dlp has nothing for the site.
  List<Item> _inPage(PageProbe p) {
    for (final m in p.media) {
      final sound = m.kind == 'audio';
      final stream = m.kind == 'stream';
      final ext = stream ? 'mp4' : extOf(m.url, sound ? 'mp3' : 'mp4');
      return [
        Item(
          kind: sound ? MediaKind.sound : MediaKind.video,
          get: Pick(
            key: 'page',
            parts: [
              Part(
                kind: stream ? PartKind.hls : PartKind.http,
                url: m.url,
                ext: ext,
                headers: {'Referer': p.url},
              ),
            ],
            ext: ext,
          ),
          pictures: [if (p.picture.isNotEmpty) p.picture],
        ),
      ];
    }
    return const [];
  }

  /// A post that is one picture, at sites that yt-dlp reads for videos only.
  Post? _pagePicture(String url, PageProbe p) {
    final at = Uri.tryParse(p.picture);
    if (at == null || at.host.isEmpty) return null;
    final u = Uri.parse(url);
    final (host, path) = (u.host, u.path);
    bool of(String d) => host == d || host.endsWith('.$d');
    final post =
        of('instagram.com') && path.contains('/p/') ||
        of('tiktok.com') && path.contains('/photo/') ||
        host.contains('pinterest.') && path.contains('/pin/') ||
        of('imgur.com') && path.length > 1 ||
        of('flickr.com') && path.startsWith('/photos/') ||
        (of('x.com') || of('twitter.com')) &&
            at.host == 'pbs.twimg.com' &&
            at.path.startsWith('/media') ||
        of('reddit.com') && const {'preview.redd.it', 'i.redd.it'}.contains(at.host);
    if (!post) return null;
    return Post(
      url: p.url,
      title: _title(p.title, p.about),
      caption: clean(p.about, 20000, lines: true),
      site: p.site,
      kind: 'photo',
      pictures: [p.picture],
      items: [_photo(p.picture, const {}, null, null, p.url)],
    );
  }

  Item _photo(String url, Map<String, String> headers, int? w, int? h, String from) {
    final ext = extOf(url, 'jpg');
    return Item(
      kind: MediaKind.photo,
      get: Pick(
        key: 'photo',
        parts: [
          Part(
            kind: PartKind.http,
            url: url,
            ext: ext,
            headers: headers.isEmpty ? {'Referer': from} : headers,
          ),
        ],
        ext: ext,
        w: w,
        h: h,
      ),
      pictures: [url],
    );
  }

  Post _file(PageProbe p) {
    final name = p.fileName.isEmpty ? hostOf(p.url) : clean(p.fileName, 300);
    final dot = name.lastIndexOf('.');
    final named = dot > 0 && name.length - dot <= 9;
    final ext = named ? name.substring(dot + 1).toLowerCase() : 'bin';
    final mime = p.mime.toLowerCase();
    final kind = mime.startsWith('image/') && !mime.contains('svg')
        ? MediaKind.photo
        : mime.startsWith('video/')
        ? MediaKind.video
        : mime.startsWith('audio/')
        ? MediaKind.sound
        : MediaKind.file;
    return Post(
      url: p.url,
      title: named ? name.substring(0, dot) : name,
      site: hostOf(p.url),
      kind: kind.name,
      items: [
        Item(
          kind: kind,
          name: named ? name.substring(0, dot) : name,
          get: Pick(
            key: 'file',
            parts: [Part(kind: PartKind.http, url: p.url, ext: ext, size: p.size)],
            ext: ext,
            size: p.size,
          ),
        ),
      ],
    );
  }

  Future<Post> _stream(String url, _Want want) async {
    var parts = [Part(kind: PartKind.hls, url: url, ext: 'mp4')];
    int? w, h;
    try {
      final all = await engine.variants(url);
      final fit = all.where((v) {
        final n = whole(v['height']);
        return want.most == null || n == 0 || n <= want.most! * 1.09;
      });
      final v = fit.firstOrNull ?? all.lastOrNull;
      if (v != null) {
        (w, h) = (wholeOr(v['width']), wholeOr(v['height']));
        parts = [
          Part(kind: PartKind.hls, url: str(v['url']), ext: 'mp4'),
          if (str(v['audio_url']).isNotEmpty)
            Part(kind: PartKind.hls, url: str(v['audio_url']), ext: 'm4a'),
        ];
      }
    } on EngineFailure {
      // The engine picks the best one itself, or says what is wrong.
    }
    final segments = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty);
    return Post(
      url: url,
      title: segments.isEmpty ? hostOf(url) : clean(segments.last, 300),
      site: hostOf(url),
      kind: 'video',
      items: [
        Item(
          kind: MediaKind.video,
          get: Pick(
            key: 'stream-${h ?? 0}',
            parts: parts,
            ext: 'mp4',
            join: parts.length > 1,
            w: w,
            h: h,
          ),
        ),
      ],
    );
  }

  Post? _post(String url, Map<String, Object?> m, _Want want) {
    final from = str(m['webpage_url']).isEmpty ? url : str(m['webpage_url']);
    final items = m['kind'] == 'several'
        ? [for (final x in listOf(m['items'], object)) ?_item(from, x, want)]
        : [?_item(from, m, want)];
    if (items.isEmpty) return null;
    final caption = clean(str(m['caption']), 20000, lines: true);
    final kind = _kind(from, items);
    final title = _title(str(m['title']), caption);
    final track = clean(str(m['track']), 200);
    final artist = clean(str(m['artist']), 200);
    return Post(
      url: from,
      title: title,
      caption: caption,
      creator: clean(str(m['creator']), 200),
      sound: track.isEmpty || (kind == 'sound' && track == title)
          ? ''
          : [track, if (artist.isNotEmpty) artist].join(', '),
      posted: str(m['posted']),
      site: str(m['site']),
      kind: kind,
      pictures: listOf(m['pictures'], str).where((s) => s.isNotEmpty).toList(),
      items: items,
    );
  }

  Item? _item(String from, Map<String, Object?> m, _Want want) {
    final picture = object(m['picture']);
    if (picture.isNotEmpty) {
      return _photo(
        str(picture['url']),
        {for (final e in object(picture['headers']).entries) e.key: '${e.value}'},
        wholeOr(picture['width']),
        wholeOr(picture['height']),
        from,
      );
    }
    // What goes on now has no end that could be saved.
    if (yes(m['is_live'])) return null;
    final all = formatsOf(m['formats']);
    final seconds = real(m['duration']);
    final length = seconds > 0 ? Duration(milliseconds: (seconds * 1000).round()) : null;
    final video = bestVideo(
      all,
      most: want.most,
      length: length,
      page: from,
      joiner: yes(extractor.info['ffmpeg']),
    );
    final sound = bestSound(all, length: length, page: from);
    final justSound =
        sound != null && (video == null || _musicSite(from) || want.soundOnly && _song(m, from));
    final get = justSound ? sound : video;
    if (get == null) return null;
    return Item(
      kind: justSound ? MediaKind.sound : MediaKind.video,
      get: get,
      pictures: listOf(m['pictures'], str).where((s) => s.isNotEmpty).toList(),
      headers: {'Referer': from},
      length: length,
    );
  }

  static bool _musicSite(String url) => Uri.tryParse(url)?.host == 'music.youtube.com';

  static bool _song(Map<String, Object?> m, String url) =>
      !_short.hasMatch(url) &&
      (listOf(m['categories'], str).contains('Music') ||
          str(m['site']).startsWith('Youtube') &&
              str(m['track']).isNotEmpty &&
              str(m['artist']).isNotEmpty);

  static final _short = RegExp(r'/(reels?|shorts|tv|stories|clips?)/|tiktok\.com/|fb\.watch/');

  static String _kind(String url, List<Item> items) {
    final films = items.where((i) => i.kind == MediaKind.video).toList();
    if (films.isEmpty) return items.first.kind.name;
    final f = films.first;
    final small = f.length == null || f.length! <= const Duration(minutes: 3);
    return small && (f.tall || _short.hasMatch(url)) ? 'reel' : 'video';
  }

  /// Some sites call every post "Video by" somebody. Then its first words say more.
  static String _title(String title, String caption) {
    final t = clean(title, 300);
    final dull = RegExp(
      r'^((video|post|photo|reel|story|clip) by |(tiktok|instagram|facebook|twitter|x) ?(video|photo|post|reel)?\b ?#?\d*$)',
      caseSensitive: false,
    ).hasMatch(t);
    if (t.isNotEmpty && !dull) return t;
    final first = caption
        .split('\n')
        .map((l) => clean(l, 90))
        .where((l) => l.isNotEmpty)
        .firstOrNull;
    return first ?? t;
  }

  Future<void> dispose() => _signs.cancel();
}

class _Want {
  const _Want(this.most, this.soundOnly);
  final int? most;
  final bool soundOnly;
}

String hostOf(String url) {
  final h = Uri.tryParse(url)?.host ?? '';
  return h.startsWith('www.') ? h.substring(4) : h;
}

/// The ending of the file an address names, or [other] when that is no ending.
String extOf(String url, String other) {
  final path = Uri.tryParse(url)?.path ?? '';
  final i = path.lastIndexOf('.');
  if (i < 0 || i < path.lastIndexOf('/')) return other;
  final e = path.substring(i + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(e) ? e : other;
}

/// Words from a site: without control characters and marks that turn the direction of writing around, and not
/// longer than [most] characters.
String clean(String s, int most, {bool lines = false}) {
  var t = s
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(lines ? r'[\x00-\x08\x0b-\x1f\x7f-\x9f]' : r'[\x00-\x1f\x7f-\x9f]'), ' ')
      .replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]'), '');
  if (!lines) t = t.replaceAll(RegExp(r'\s+'), ' ');
  t = t.trim();
  final runes = t.runes;
  if (runes.length <= most) return t;
  final cut = String.fromCharCodes(runes.take(most - 1));
  final space = lines ? -1 : cut.lastIndexOf(' ');
  return '${(space > most * 0.6 ? cut.substring(0, space) : cut).trimRight()}…';
}
