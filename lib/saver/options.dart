import '../core/json.dart';
import 'models.dart';

/// One format as yt-dlp lists it.
class Fmt {
  Fmt(this.j);
  final Map<String, Object?> j;

  String get id => str(j['format_id']);
  String get ext => str(j['ext']).toLowerCase();
  String get protocol => str(j['protocol']).isEmpty ? 'https' : str(j['protocol']);
  String get url => str(j['url']);
  String? get vcodec => j['vcodec'] as String?;
  String? get acodec => j['acodec'] as String?;
  int? get height => wholeOr(j['height']);
  int? get width => wholeOr(j['width']);
  double get fps => real(j['fps']);
  double get tbr => real(j['tbr']);
  double get abr => realOr(j['abr']) ?? tbr;
  String get note => str(j['format_note']).toLowerCase();
  Map<String, String> get headers => {
    for (final e in object(j['headers']).entries) e.key: '${e.value}',
  };

  static const _sounds = {'m4a', 'mp3', 'aac', 'opus', 'ogg', 'oga', 'flac', 'wav', 'weba', 'mka'};

  bool get hasVideo {
    final v = vcodec;
    if (v == 'none') return false;
    if (v != null) return true;
    // Nothing is said about a picture. Then a sound, by its name or by all that is said, has none.
    if (_sounds.contains(ext)) return false;
    return acodec == null || acodec == 'none' || height != null || width != null;
  }

  bool get hasSound {
    final a = acodec;
    if (a != null) return a != 'none';
    // Fragments of a picture alone often leave the sound out without saying so.
    return !(vcodec != null && vcodec != 'none' && protocol == 'http_dash_segments');
  }

  bool get isStream => protocol.startsWith('m3u8');
  bool get isPieces => protocol.startsWith('http_dash_segments') && j['fragments'] is List;

  /// Can `rust/saver` fetch it?
  bool get ours =>
      url.isNotEmpty && (isPieces || isStream || protocol == 'https' || protocol == 'http');

  /// Streams are put into an MP4 after they came.
  bool get mp4 => isStream || const {'mp4', 'm4a', 'm4v', 'mov'}.contains(ext);

  /// The shorter side: what people call 1080p, also for a video that stands upright.
  int? get lines {
    final (w, h) = (width, height);
    if (w == null || h == null) return h;
    return w < h ? w : h;
  }

  int? size(Duration? length) {
    final s = wholeOr(j['filesize']) ?? wholeOr(j['filesize_approx']);
    if (s != null && s > 0) return s;
    if (length == null || tbr <= 0) return null;
    return (tbr * 1000 / 8 * length.inMilliseconds / 1000).round();
  }

  /// H.264 plays everywhere, AV1 and HEVC on newer devices.
  int get _codec {
    final v = vcodec ?? '';
    if (v.startsWith('avc') || v.startsWith('h264')) return 3;
    if (v.startsWith('av01')) return 2;
    if (v.startsWith('hev') || v.startsWith('hvc') || v.startsWith('h265')) return 1;
    return v.isEmpty ? 2 : 0;
  }

  double get _videoScore {
    final plain = str(j['dynamic_range']).isEmpty || j['dynamic_range'] == 'SDR';
    final marked = note.contains('watermark') ? 0 : 1;
    // Some sites say "sd" and "hd" and no size at all, and put them in order with this number.
    final order = height == null ? real(j['quality']).clamp(-20, 20) * 1e5 : 0;
    return marked * 1e8 + (plain ? 1e7 : 0) + _codec * 1e6 + order + fps * 1e3 + tbr;
  }

  double get _soundScore {
    final first = note.contains('original') || note.contains('default') ? 1 : 0;
    final other = note.contains('dubbed') || note.contains('descriptive') ? 1 : 0;
    final aac = (acodec ?? '').startsWith('mp4a') ? 1 : 0;
    return (first - other) * 1e7 + aac * 1e6 + abr;
  }

  Part part() {
    if (isPieces) {
      final base = str(j['fragment_base_url']);
      return Part(
        kind: PartKind.segments,
        url: url,
        headers: headers,
        ext: ext,
        segments: [
          for (final f in listOf(j['fragments'], object))
            if (str(f['url']).isNotEmpty)
              str(f['url'])
            else if (str(f['path']).isNotEmpty)
              base.isEmpty ? str(f['path']) : Uri.parse(base).resolve(str(f['path'])).toString(),
        ],
      );
    }
    return Part(
      kind: isStream ? PartKind.hls : PartKind.http,
      url: url,
      headers: headers,
      ext: isStream ? (hasVideo ? 'mp4' : 'm4a') : (ext.isEmpty ? 'mp4' : ext),
      size: wholeOr(j['filesize']),
    );
  }
}

List<Fmt> formatsOf(Object? list) => listOf(list, (x) => Fmt(object(x)));

/// How many lines a setting of `video_size` allows. Null is no limit.
int? linesOf(Object? setting) => setting == 'best' ? null : int.tryParse('$setting') ?? 1080;

/// The best MP4 up to [most] lines. When there is only larger, the smallest of those. When there is no MP4,
/// what there is. Null when these formats hold no picture at all. [joiner] says that yt-dlp has ffmpeg at hand
/// and can put a picture and a sound together that do not fit into an MP4.
Pick? bestVideo(
  List<Fmt> all, {
  int? most = 1080,
  Duration? length,
  String page = '',
  bool joiner = false,
}) {
  final ours = all.where((f) => f.ours).toList();
  final sound = _best(ours.where((f) => !f.hasVideo && f.hasSound && f.mp4), (f) => f._soundScore);
  final ready = [
    for (final f in ours)
      if (f.hasVideo && f.mp4 && (f.hasSound || sound != null)) f,
  ];
  final f = _upTo(ready, most) ?? _upTo([...ours.where((f) => f.hasVideo && f.hasSound)], most);
  if (f != null) {
    final join = !f.hasSound;
    final (a, b) = (f.size(length), join ? sound!.size(length) : 0);
    return Pick(
      key: join ? '${f.id}-${sound!.id}' : f.id,
      parts: [f.part(), if (join) sound!.part()],
      ext: f.mp4 ? 'mp4' : (f.ext.isEmpty ? 'mp4' : f.ext),
      join: join,
      size: a == null || b == null ? null : a + b,
      w: f.width,
      h: f.height,
    );
  }
  // Picture without sound, or in a way that only yt-dlp speaks.
  final films = all.where((f) => f.hasVideo).toList();
  if (films.isEmpty) return null;
  final any = _best(ours.where((f) => !f.hasVideo && f.hasSound), (f) => f._soundScore);
  final silent = _upTo([...ours.where((f) => f.hasVideo)], most);
  if (silent != null) {
    final (a, b) = (silent.size(length), any == null ? 0 : any.size(length));
    return Pick(
      key: any == null ? silent.id : '${silent.id}-${any.id}',
      parts: [silent.part(), if (any != null) any.part()],
      ext: silent.mp4 ? 'mp4' : (silent.ext.isEmpty ? 'mp4' : silent.ext),
      join: any != null,
      size: a == null || b == null ? null : a + b,
      w: silent.width,
      h: silent.height,
      format: any != null && joiner ? '${silent.id}+${any.id}' : null,
      page: page,
    );
  }
  final last = _upTo(films, most)!;
  return Pick(
    key: last.id,
    parts: const [],
    ext: last.ext.isEmpty ? 'mp4' : last.ext,
    size: last.size(length),
    w: last.width,
    h: last.height,
    format: last.hasSound ? last.id : '${last.id}+bestaudio/${last.id}',
    page: page,
  );
}

/// The best sound on its own. Null when there is none apart from the picture.
Pick? bestSound(List<Fmt> all, {Duration? length, String page = ''}) {
  final sounds = all.where((f) => !f.hasVideo && f.hasSound).toList();
  final ours = sounds.where((f) => f.ours).toList();
  // AAC and MP3 play everywhere; files come before streams of the same kind.
  final f =
      _best(
        ours.where((f) => f.mp4 || f.ext == 'mp3'),
        (f) => f._soundScore + (f.isStream ? 0 : 0.5),
      ) ??
      _best(ours, (f) => f._soundScore);
  if (f != null) {
    return Pick(key: f.id, parts: [f.part()], ext: f.part().ext, size: f.size(length));
  }
  final last = _best(sounds, (f) => f._soundScore);
  if (last == null) return null;
  return Pick(
    key: last.id,
    parts: const [],
    ext: last.ext.isEmpty ? 'm4a' : last.ext,
    size: last.size(length),
    format: last.id,
    page: page,
  );
}

Fmt? _best(Iterable<Fmt> from, double Function(Fmt) score) {
  Fmt? out;
  for (final f in from) {
    if (out == null || score(f) > score(out)) out = f;
  }
  return out;
}

Fmt? _upTo(List<Fmt> from, int? most) {
  if (from.isEmpty) return null;
  // Sites round: 1088 and 1066 lines are both called 1080.
  int step(Fmt f) {
    final n = f.lines;
    if (n == null) return 0;
    for (final s in const [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144]) {
      if (n >= s * 0.92) return s;
    }
    return n;
  }

  final small = from.where((f) => most == null || step(f) <= most).toList();
  final pool = small.isEmpty ? from : small;
  final want = pool.map(step).reduce((a, b) => (small.isEmpty ? a < b : a > b) ? a : b);
  return _best(
    pool.where((f) => step(f) == want),
    (f) => f._videoScore + (f.hasSound ? 0.5 : 0) + (f.isStream ? 0 : 0.25),
  );
}
