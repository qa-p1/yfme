import 'package:flutter/foundation.dart';

import '../core/failure.dart';

/// How a part of a file is fetched. The names are the ones `rust/saver` reads.
enum PartKind { http, hls, segments }

@immutable
class Part {
  const Part({
    required this.kind,
    required this.url,
    this.headers = const {},
    this.size,
    this.ext = 'bin',
    this.segments = const [],
  });
  final PartKind kind;
  final String url;
  final Map<String, String> headers;
  final int? size;
  final String ext;
  final List<String> segments;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'url': url,
    'headers': [
      for (final e in headers.entries) [e.key, e.value],
    ],
    'size_hint': size,
    'ext': ext,
    'init_url': null,
    'segment_urls': segments,
  };
}

/// What to fetch for one file, already chosen.
@immutable
class Pick {
  const Pick({
    required this.key,
    required this.parts,
    required this.ext,
    this.join = false,
    this.size,
    this.w,
    this.h,
    this.format,
    this.page = '',
  });

  /// Says which version of a file this is. A stopped download goes on only with the same one.
  final String key;
  final List<Part> parts;
  final String ext;

  /// Picture and sound come apart and are joined without re-encoding.
  final bool join;
  final int? size;
  final int? w;
  final int? h;

  /// Set when yt-dlp itself has to fetch it, with the [page] it is on.
  final String? format;
  final String page;
}

enum MediaKind { video, sound, photo, file }

/// One file of a post.
@immutable
class Item {
  const Item({
    required this.kind,
    required this.get,
    this.sound,
    this.pictures = const [],
    this.headers = const {},
    this.length,
    this.name = '',
  });
  final MediaKind kind;
  final Pick get;

  /// The sound that belongs to a picture or a silent video.
  final Pick? sound;

  /// Addresses of its small picture, best first.
  final List<String> pictures;
  final Map<String, String> headers;
  final Duration? length;
  final String name;

  bool get tall => (get.h ?? 0) > (get.w ?? 0);
}

/// Everything known about what a link leads to.
@immutable
class Post {
  const Post({
    required this.url,
    this.title = '',
    this.caption = '',
    this.creator = '',
    this.sound = '',
    this.posted = '',
    this.site = '',
    this.kind = '',
    this.pictures = const [],
    this.items = const [],
    this.spare = const [],
  });

  /// The site's own address of it.
  final String url;
  final String title;
  final String caption;
  final String creator;

  /// The name of the song or sound in it.
  final String sound;

  /// The day it was posted, as `2026-03-07`.
  final String posted;
  final String site;

  /// The kind of thing it becomes: `reel`, `video`, `photo`, `sound`, `file`, or `link` for a page.
  final String kind;
  final List<String> pictures;
  final List<Item> items;

  /// Films and sounds that are only a part of a page. For when the page itself has nothing to read.
  final List<Item> spare;

  /// Nothing to download as media: the core saves the page.
  bool get isPage => items.isEmpty;

  /// Null when one of its files does not say how large it is.
  int? get size {
    var sum = 0;
    for (final i in items) {
      final (a, b) = (i.get.size, i.sound == null ? 0 : i.sound!.size);
      if (a == null || b == null) return null;
      sum += a + b;
    }
    return items.isEmpty ? null : sum;
  }
}

/// A quick look at a link, for the Share page. Shown before anything is saved.
@immutable
class LinkLook {
  const LinkLook({
    required this.url,
    this.kind = 'link',
    this.title = '',
    this.creator = '',
    this.site = '',
    this.picture,
    this.size,
    this.length,
    this.count = 1,
    this.sure = false,
    this.problem,
  });
  factory LinkLook.of(Post p) => LinkLook(
    url: p.url,
    kind: p.kind,
    title: p.title,
    creator: p.creator,
    site: p.site,
    picture: p.pictures.firstOrNull,
    size: p.size,
    length: p.items.length == 1 ? p.items.first.length : null,
    count: p.items.isEmpty ? 1 : p.items.length,
    sure: true,
  );
  final String url;

  /// As in [Post.kind].
  final String kind;
  final String title;
  final String creator;
  final String site;

  /// The address of a picture at the site, or null.
  final String? picture;

  /// In bytes, or null while it is not known, or when the site does not say.
  final int? size;
  final Duration? length;

  /// How many files the post has.
  final int count;

  /// False for the first, quick answer: [size] and [kind] may still change.
  final bool sure;

  /// Why it cannot be saved as it is now: `needs_sign_in`, `cannot_save` or `no_link`. The link can still be kept.
  final AppFailure? problem;
}
