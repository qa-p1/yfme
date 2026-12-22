/// Turns an extractor's raw format list into a few clear choices:
/// a quality ladder for video, the best audio, and video without sound.
library;

import 'models.dart';

class Fmt {
  Fmt(this.j);
  final Map<String, Object?> j;

  String get id => '${j['format_id'] ?? ''}';
  String get ext => ('${j['ext'] ?? ''}').toLowerCase();
  String get protocol => '${j['protocol'] ?? 'https'}';
  String get url => '${j['url'] ?? ''}';
  String? get vcodec => j['vcodec'] as String?;
  String? get acodec => j['acodec'] as String?;
  int? get height => (j['height'] as num?)?.toInt();
  int? get width => (j['width'] as num?)?.toInt();
  double get fps => (j['fps'] as num?)?.toDouble() ?? 0;
  double get tbr => (j['tbr'] as num?)?.toDouble() ?? 0;
  double get abr => (j['abr'] as num?)?.toDouble() ?? tbr;
  String? get language => j['language'] as String?;
  String? get note => j['format_note'] as String?;
  String? get dynamicRange => j['dynamic_range'] as String?;
  Map<String, String> get headers =>
      (j['headers'] as Map? ?? {}).map((k, v) => MapEntry('$k', '$v'));

  static const _audioExts = {
    'm4a',
    'mp3',
    'aac',
    'opus',
    'ogg',
    'oga',
    'flac',
    'wav',
    'weba',
    'mka',
  };

  bool get hasVideo {
    final v = vcodec;
    if (v == 'none') return false;
    if (v == null && _audioExts.contains(ext)) return false;
    if (v == null &&
        (acodec != null && acodec != 'none') &&
        height == null &&
        width == null) {
      // Codec info only for audio: an audio-only stream.
      return false;
    }
    return true;
  }

  bool get hasAudio {
    final a = acodec;
    if (a == 'none') return false;
    if (a == null &&
        vcodec != null &&
        vcodec != 'none' &&
        (j['protocol'] == 'http_dash_segments')) {
      return false;
    }
    return true;
  }

  int? sizeFor(double? duration) {
    final s = (j['filesize'] as num?) ?? (j['filesize_approx'] as num?);
    if (s != null && s > 0) return s.toInt();
    if (duration != null && tbr > 0) return (tbr * 1000 / 8 * duration).round();
    return null;
  }

  bool get isMp4Family => const {'mp4', 'm4a', 'm4v', 'mov'}.contains(ext);
  bool get isHls => protocol.startsWith('m3u8');
  bool get isDashFragments =>
      protocol.startsWith('http_dash_segments') && j['fragments'] is List;

  /// Can the app's engine fetch this format by itself?
  bool get engineCanFetch {
    if (url.isEmpty) return false;
    if (isDashFragments) return true;
    return protocol == 'https' || protocol == 'http' || isHls;
  }

  bool get vIsAvc => (vcodec ?? '').startsWith('avc');
  bool get vIsHevc =>
      (vcodec ?? '').startsWith('hev') || (vcodec ?? '').startsWith('hvc');
  bool get vIsAv1 => (vcodec ?? '').startsWith('av01');
  bool get aIsAac => (acodec ?? '').startsWith('mp4a');

  PartData toPart() {
    if (isDashFragments) {
      final base = j['fragment_base_url'] as String?;
      final frags = (j['fragments'] as List).cast<Map>();
      final urls = <String>[];
      for (final f in frags) {
        final u = f['url'] as String?;
        final p = f['path'] as String?;
        if (u != null) {
          urls.add(u);
        } else if (p != null) {
          urls.add(base == null ? p : Uri.parse(base).resolve(p).toString());
        }
      }
      return PartData(
        kind: PartKindData.segments,
        url: url,
        headers: headers,
        ext: ext,
        segmentUrls: urls,
      );
    }
    if (isHls) {
      return PartData(
        kind: PartKindData.hls,
        url: url,
        headers: headers,
        ext: ext == 'mp4' ? 'mp4' : 'ts',
      );
    }
    return PartData(
      kind: PartKindData.http,
      url: url,
      headers: headers,
      ext: ext,
      sizeHint: (j['filesize'] as num?)?.toInt(),
    );
  }
}

/// Standard rungs for the quality ladder.
const ladder = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144];

int rungFor(int h) {
  for (final r in ladder) {
    if (h >= r * 0.92) return r;
  }
  return h;
}

String qualityLabel(int rung) => switch (rung) {
  4320 => '8K',
  2160 => '4K',
  1440 => '1440p',
  _ => '${rung}p',
};

String _codecName(Fmt f) {
  if (f.vIsAv1) return 'AV1';
  if (f.vIsHevc) return 'HEVC';
  if (f.vIsAvc) return 'H.264';
  final v = f.vcodec ?? '';
  if (v.startsWith('vp09') || v.startsWith('vp9')) return 'VP9';
  return f.ext.toUpperCase();
}

String _audioName(Fmt f) {
  final a = f.acodec ?? '';
  if (a.startsWith('mp4a')) return 'AAC';
  if (a.startsWith('opus')) return 'Opus';
  if (a.startsWith('mp3')) return 'MP3';
  if (a.startsWith('vorbis')) return 'Vorbis';
  if (a.startsWith('flac')) return 'FLAC';
  return f.ext.toUpperCase();
}

/// Score how good a video stream is for a given rung (higher is better).
/// Prefers H.264 > AV1 > HEVC for playback everywhere, then frame rate, then bitrate.
double _videoScore(Fmt f) {
  final codec = f.vIsAvc
      ? 3
      : f.vIsAv1
      ? 2
      : f.vIsHevc
      ? 1
      : 0;
  final hdr = (f.dynamicRange ?? 'SDR') == 'SDR'
      ? 1
      : 0; // SDR plays correctly everywhere
  return hdr * 1e7 + codec * 1e6 + f.fps * 1e3 + f.tbr;
}

double _audioScore(Fmt f) {
  final aac = f.aIsAac ? 1 : 0;
  final original = (f.note ?? '').toLowerCase().contains('original') ? 1 : 0;
  final dub = (f.note ?? '').toLowerCase().contains('dubbed') ? 1 : 0;
  return original * 1e7 - dub * 1e7 + aac * 1e6 + f.abr;
}

LinkResult buildMediaResult(
  Map<String, Object?> info, {
  required bool hasFfmpeg,
}) {
  final duration = (info['duration'] as num?)?.toDouble();
  final page = '${info['webpage_url'] ?? ''}';
  final fmts = (info['formats'] as List? ?? [])
      .map((f) => Fmt((f as Map).cast<String, Object?>()))
      .toList();

  final muxed = fmts
      .where((f) => f.hasVideo && f.hasAudio && f.engineCanFetch)
      .toList();
  final videoOnly = fmts
      .where((f) => f.hasVideo && !f.hasAudio && f.engineCanFetch)
      .toList();
  final audioOnly = fmts
      .where((f) => !f.hasVideo && f.hasAudio && f.engineCanFetch)
      .toList();

  // Best audio that can be joined into an MP4 (AAC in M4A).
  final mp4Audio = audioOnly.where((f) => f.isMp4Family && !f.isHls).toList()
    ..sort((a, b) => _audioScore(b).compareTo(_audioScore(a)));
  final anyAudio = [...audioOnly]
    ..sort((a, b) => _audioScore(b).compareTo(_audioScore(a)));

  final video = <Choice>[];
  final byRung = <int, Choice>{};
  for (final rung in ladder) {
    Choice? best;
    double bestScore = -1;
    // Muxed streams at this rung.
    for (final f in muxed.where(
      (f) => f.height != null && rungFor(f.height!) == rung,
    )) {
      final s = _videoScore(f) + (f.isMp4Family ? 5e5 : 0);
      if (s > bestScore) {
        bestScore = s;
        final size = f.sizeFor(duration);
        best = Choice(
          key: 'v:$rung',
          kind: ChoiceKind.video,
          label: qualityLabel(rung),
          detail: _detail(
            f.isHls ? 'MP4' : f.ext.toUpperCase(),
            _codecName(f),
            f.fps,
          ),
          size: size,
          height: rung,
          plan: EnginePlan(
            parts: [f.toPart()],
            ext: f.isHls ? (f.ext == 'mp4' ? 'mp4' : 'ts') : f.ext,
          ),
        );
      }
    }
    // Separate video + audio, joined into one MP4.
    if (mp4Audio.isNotEmpty) {
      final a = mp4Audio.first;
      for (final f in videoOnly.where(
        (f) =>
            f.height != null &&
            rungFor(f.height!) == rung &&
            f.isMp4Family &&
            !f.isHls,
      )) {
        final s = _videoScore(f);
        if (s > bestScore) {
          bestScore = s;
          final vs = f.sizeFor(duration), as = a.sizeFor(duration);
          best = Choice(
            key: 'v:$rung',
            kind: ChoiceKind.video,
            label: qualityLabel(rung),
            detail: _detail('MP4', _codecName(f), f.fps),
            size: (vs == null || as == null) ? null : vs + as,
            height: rung,
            plan: EnginePlan(
              parts: [f.toPart(), a.toPart()],
              ext: 'mp4',
              mux: true,
            ),
          );
        }
      }
    }
    // Only WebM at this rung: the extractor can join it when ffmpeg is present.
    if (best == null && hasFfmpeg) {
      final webm =
          videoOnly
              .where((f) => f.height != null && rungFor(f.height!) == rung)
              .toList()
            ..sort((a, b) => _videoScore(b).compareTo(_videoScore(a)));
      if (webm.isNotEmpty && anyAudio.isNotEmpty) {
        final f = webm.first;
        best = Choice(
          key: 'v:$rung',
          kind: ChoiceKind.video,
          label: qualityLabel(rung),
          detail: _detail('MKV', _codecName(f), f.fps),
          size: _sum(f.sizeFor(duration), anyAudio.first.sizeFor(duration)),
          height: rung,
          plan: YtdlpPlan(
            pageUrl: page,
            format: '${f.id}+${anyAudio.first.id}',
            ext: 'mkv',
          ),
        );
      }
    }
    if (best != null) byRung[rung] = best;
  }
  video.addAll(byRung.values);

  // Muxed formats without a known height (e.g. a single generic file).
  if (video.isEmpty) {
    final unknown = muxed.where((f) => f.height == null).toList()
      ..sort((a, b) => b.tbr.compareTo(a.tbr));
    if (unknown.isNotEmpty) {
      final f = unknown.first;
      video.add(
        Choice(
          key: 'v:best',
          kind: ChoiceKind.video,
          label: 'Best',
          detail: f.isHls ? 'MP4' : f.ext.toUpperCase(),
          size: f.sizeFor(duration),
          plan: EnginePlan(
            parts: [f.toPart()],
            ext: f.isHls ? 'ts' : (f.ext.isEmpty ? 'mp4' : f.ext),
          ),
        ),
      );
    }
  }

  final audio = <Choice>[];
  if (anyAudio.isNotEmpty) {
    final best = mp4Audio.isNotEmpty ? mp4Audio.first : anyAudio.first;
    audio.add(
      Choice(
        key: 'a:best',
        kind: ChoiceKind.audio,
        label: 'Best audio',
        detail: _audioDetail(best),
        size: best.sizeFor(duration),
        plan: EnginePlan(
          parts: [best.toPart()],
          ext: best.ext == 'webm' ? 'webm' : best.ext,
        ),
      ),
    );
    final opus = anyAudio
        .where((f) => (f.acodec ?? '').startsWith('opus') && f != best)
        .toList();
    if (opus.isNotEmpty) {
      final o = opus.first;
      audio.add(
        Choice(
          key: 'a:opus',
          kind: ChoiceKind.audio,
          label: 'Opus',
          detail: _audioDetail(o),
          size: o.sizeFor(duration),
          plan: EnginePlan(parts: [o.toPart()], ext: o.ext),
        ),
      );
    }
    if (hasFfmpeg) {
      audio.add(
        Choice(
          key: 'a:mp3',
          kind: ChoiceKind.audio,
          label: 'MP3',
          detail: 'MP3 · 320 kbps',
          size: duration == null ? null : (320 * 1000 / 8 * duration).round(),
          plan: YtdlpPlan(
            pageUrl: page,
            format: 'bestaudio/best',
            ext: 'mp3',
            audioFormat: 'mp3',
          ),
        ),
      );
    }
  } else if (video.isNotEmpty && hasFfmpeg) {
    // Audio lives inside the video only: pull it out.
    audio.add(
      Choice(
        key: 'a:mp3',
        kind: ChoiceKind.audio,
        label: 'MP3',
        detail: 'MP3 · from video',
        plan: YtdlpPlan(
          pageUrl: page,
          format: 'best',
          ext: 'mp3',
          audioFormat: 'mp3',
        ),
      ),
    );
  }

  final vOnly = <Choice>[];
  final silent = videoOnly.where((f) => f.height != null).toList()
    ..sort((a, b) {
      final h = (b.height ?? 0).compareTo(a.height ?? 0);
      return h != 0 ? h : _videoScore(b).compareTo(_videoScore(a));
    });
  final seenRung = <int>{};
  for (final f in silent) {
    final rung = rungFor(f.height!);
    if (!seenRung.add(rung)) continue;
    vOnly.add(
      Choice(
        key: 'vo:$rung',
        kind: ChoiceKind.videoOnly,
        label: qualityLabel(rung),
        detail: _detail(
          f.isHls ? 'MP4' : f.ext.toUpperCase(),
          _codecName(f),
          f.fps,
        ),
        size: f.sizeFor(duration),
        height: rung,
        plan: EnginePlan(parts: [f.toPart()], ext: f.isHls ? 'ts' : f.ext),
      ),
    );
  }

  // Formats the engine can't fetch at all (rare protocols): let the extractor do it.
  if (video.isEmpty && audio.isEmpty && fmts.isNotEmpty) {
    video.add(
      Choice(
        key: 'v:fallback',
        kind: ChoiceKind.video,
        label: 'Best',
        detail: 'Original format',
        plan: YtdlpPlan(
          pageUrl: page,
          format: hasFfmpeg ? 'bestvideo*+bestaudio/best' : 'best',
          ext: hasFfmpeg ? 'mkv' : 'mp4',
        ),
      ),
    );
  }

  return LinkResult(
    url: page,
    kind: LinkKind.media,
    title: info['title'] as String?,
    site: _siteName(info['site'] as String?),
    uploader: info['uploader'] as String?,
    thumbnail: info['thumbnail'] as String?,
    duration: duration,
    isLive: info['is_live'] == true,
    video: video,
    audio: audio,
    videoOnly: vOnly,
  );
}

int? _sum(int? a, int? b) => (a == null || b == null) ? null : a + b;

String _detail(String container, String codec, double fps) {
  final parts = <String>[container];
  if (codec != container) parts.add(codec);
  if (fps >= 48) parts.add('${fps.round()} fps');
  return parts.join(' · ');
}

String _audioDetail(Fmt f) {
  final kbps = f.abr > 0 ? ' · ${f.abr.round()} kbps' : '';
  final lang =
      (f.language != null && f.language!.isNotEmpty && f.language != 'und')
      ? ' · ${f.language}'
      : '';
  return '${f.ext == 'webm' ? 'WebM' : f.ext.toUpperCase()} · ${_audioName(f)}$kbps$lang';
}

/// "Youtube" -> "YouTube" and friends; unknown names pass through.
String? _siteName(String? key) {
  if (key == null) return null;
  const known = {
    'Youtube': 'YouTube',
    'YoutubeTab': 'YouTube',
    'Instagram': 'Instagram',
    'TikTok': 'TikTok',
    'Twitter': 'X',
    'Facebook': 'Facebook',
    'Reddit': 'Reddit',
    'Vimeo': 'Vimeo',
    'SoundCloud': 'SoundCloud',
    'Twitch': 'Twitch',
    'TwitchVod': 'Twitch',
    'TwitchClips': 'Twitch',
    'Dailymotion': 'Dailymotion',
    'Bandcamp': 'Bandcamp',
    'Pinterest': 'Pinterest',
    'BiliBili': 'Bilibili',
    'Generic': null,
    'HTML5MediaEmbed': null,
  };
  if (known.containsKey(key)) return known[key];
  return key.replaceAll(RegExp(r'(IE|Tab|Video|Clip)$'), '');
}
