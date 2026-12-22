/// What a link turned out to be, and what can be downloaded from it.
library;

enum PartKindData { http, hls, segments }

class PartData {
  const PartData({
    required this.kind,
    required this.url,
    this.headers = const {},
    this.sizeHint,
    this.ext = 'bin',
    this.initUrl,
    this.segmentUrls = const [],
  });

  final PartKindData kind;
  final String url;
  final Map<String, String> headers;
  final int? sizeHint;
  final String ext;
  final String? initUrl;
  final List<String> segmentUrls;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'url': url,
    'headers': headers,
    'size': sizeHint,
    'ext': ext,
    'init': initUrl,
    'segments': segmentUrls,
  };

  factory PartData.fromJson(Map<String, Object?> j) => PartData(
    kind: PartKindData.values.byName(j['kind'] as String),
    url: j['url'] as String,
    headers: (j['headers'] as Map? ?? {}).map((k, v) => MapEntry('$k', '$v')),
    sizeHint: (j['size'] as num?)?.toInt(),
    ext: j['ext'] as String? ?? 'bin',
    initUrl: j['init'] as String?,
    segmentUrls: (j['segments'] as List? ?? []).cast<String>(),
  );
}

/// How a choice gets downloaded.
sealed class Plan {
  const Plan();
  String get ext;
  Map<String, Object?> toJson();

  static Plan fromJson(Map<String, Object?> j) => switch (j['type']) {
    'engine' => EnginePlan(
      parts: (j['parts'] as List)
          .map((p) => PartData.fromJson((p as Map).cast()))
          .toList(),
      mux: j['mux'] as bool? ?? false,
      ext: j['ext'] as String,
    ),
    _ => YtdlpPlan(
      pageUrl: j['page'] as String,
      format: j['format'] as String,
      ext: j['ext'] as String,
      audioFormat: j['audio'] as String?,
    ),
  };
}

/// Downloaded by the app's own engine (fast, resumable).
class EnginePlan extends Plan {
  const EnginePlan({required this.parts, required this.ext, this.mux = false});
  final List<PartData> parts;
  final bool mux;
  @override
  final String ext;

  @override
  Map<String, Object?> toJson() => {
    'type': 'engine',
    'parts': parts.map((p) => p.toJson()).toList(),
    'mux': mux,
    'ext': ext,
  };
}

/// Downloaded through the extractor (for formats only it can fetch or convert).
class YtdlpPlan extends Plan {
  const YtdlpPlan({
    required this.pageUrl,
    required this.format,
    required this.ext,
    this.audioFormat,
  });
  final String pageUrl;
  final String format;
  final String? audioFormat;
  @override
  final String ext;

  @override
  Map<String, Object?> toJson() => {
    'type': 'ytdlp',
    'page': pageUrl,
    'format': format,
    'ext': ext,
    'audio': audioFormat,
  };
}

enum ChoiceKind { video, audio, videoOnly, file, image, page }

class Choice {
  const Choice({
    required this.key,
    required this.kind,
    required this.label,
    required this.detail,
    required this.plan,
    this.size,
    this.height,
    this.url,
    this.name,
  });

  /// Stable identity, e.g. `v:1080`, so a download can be re-resolved later.
  final String key;
  final ChoiceKind kind;

  /// Short, human: "1080p", "Best audio", "Field guide.pdf".
  final String label;

  /// Format line: "MP4", "M4A · 129 kbps".
  final String detail;
  final Plan plan;
  final int? size;
  final int? height;

  /// For images and files: the source address and suggested name.
  final String? url;
  final String? name;
}

class PlaylistEntry {
  const PlaylistEntry({
    required this.title,
    required this.url,
    this.thumbnail,
    this.duration,
    this.uploader,
  });
  final String title;
  final String url;
  final String? thumbnail;
  final double? duration;
  final String? uploader;
}

enum LinkKind { media, file, page, playlist, problem }

/// Why a link could not give us media, in the user's terms.
enum Issue { signIn, region, gone, unreachable, nothingFound, protected }

class LinkResult {
  const LinkResult({
    required this.url,
    required this.kind,
    this.title,
    this.site,
    this.uploader,
    this.thumbnail,
    this.duration,
    this.video = const [],
    this.audio = const [],
    this.videoOnly = const [],
    this.files = const [],
    this.images = const [],
    this.page,
    this.entries = const [],
    this.issue,
    this.isLive = false,
  });

  final String url;
  final LinkKind kind;
  final String? title;
  final String? site;
  final String? uploader;
  final String? thumbnail;
  final double? duration;
  final List<Choice> video;
  final List<Choice> audio;
  final List<Choice> videoOnly;
  final List<Choice> files;
  final List<Choice> images;
  final Choice? page;
  final List<PlaylistEntry> entries;
  final Issue? issue;
  final bool isLive;

  bool get hasMedia =>
      video.isNotEmpty || audio.isNotEmpty || videoOnly.isNotEmpty;

  /// Every choice, for re-matching a stored download by key.
  Iterable<Choice> get allChoices sync* {
    yield* video;
    yield* audio;
    yield* videoOnly;
    yield* files;
    yield* images;
    if (page != null) yield page!;
  }

  LinkResult copyWith({
    List<Choice>? files,
    List<Choice>? images,
    Choice? page,
    Issue? issue,
    String? thumbnail,
    String? title,
  }) => LinkResult(
    url: url,
    kind: kind,
    title: title ?? this.title,
    site: site,
    uploader: uploader,
    thumbnail: thumbnail ?? this.thumbnail,
    duration: duration,
    video: video,
    audio: audio,
    videoOnly: videoOnly,
    files: files ?? this.files,
    images: images ?? this.images,
    page: page ?? this.page,
    entries: entries,
    issue: issue ?? this.issue,
    isLive: isLive,
  );
}
