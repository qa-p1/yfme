/// Figures out what any link is and what can be saved from it. Every link
/// ends in something useful: media qualities, the file itself, what the page
/// holds, or at the very least the page.
library;

import '../src/rust/api/engine.dart' as rust;
import '../src/rust/api/types.dart' as rt;
import 'extractor.dart';
import 'models.dart';
import 'options.dart';

/// Pull the first link out of shared text ("look at this https://…").
String? extractUrl(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final m = RegExp(
    r'''https?://[^\s<>"'`]+''',
    caseSensitive: false,
  ).firstMatch(t);
  String? u = m?.group(0);
  if (u == null) {
    // Bare domains: "youtu.be/xyz", "www.example.com/file.zip"
    final bare = RegExp(
      r'^(?:www\.)?[a-z0-9-]+(?:\.[a-z0-9-]+)+(?::\d+)?(?:/\S*)?$',
      caseSensitive: false,
    );
    final first = t.split(RegExp(r'\s+')).first;
    if (bare.hasMatch(first)) u = 'https://$first';
  }
  if (u == null) return null;
  // Trailing punctuation from sentences and markdown.
  while (u!.isNotEmpty && '.,;:!?)]}\'"'.contains(u[u.length - 1])) {
    if (u.endsWith(')') && u.contains('(')) break;
    u = u.substring(0, u.length - 1);
  }
  final parsed = Uri.tryParse(u);
  if (parsed == null ||
      parsed.host.isEmpty ||
      !parsed.host.contains('.') && parsed.host != 'localhost') {
    return null;
  }
  return u;
}

String hostLabel(String url) {
  final h = Uri.tryParse(url)?.host ?? url;
  return h.startsWith('www.') ? h.substring(4) : h;
}

Issue issueFor(String code) => switch (code) {
  'login' => Issue.signIn,
  'geo' => Issue.region,
  'unavailable' => Issue.gone,
  'protected' => Issue.protected,
  'unsupported' => Issue.nothingFound,
  _ => Issue.unreachable,
};

String _extOf(String url, {String fallback = 'bin'}) {
  final path = Uri.tryParse(url)?.path ?? '';
  final i = path.lastIndexOf('.');
  if (i < 0 || i < path.lastIndexOf('/')) return fallback;
  final e = path.substring(i + 1).toLowerCase();
  return (e.isEmpty || e.length > 5) ? fallback : e;
}

String _nameOf(String url) {
  final segs =
      Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).toList() ?? [];
  return segs.isEmpty ? hostLabel(url) : Uri.decodeComponent(segs.last);
}

class Resolver {
  Resolver({this.useExtractor = true});
  final bool useExtractor;

  Future<LinkResult> resolve(String url, {int depth = 0}) async {
    final rustFuture = rust
        .linkProbe(url: url)
        .then<rt.LinkProbe?>((v) => v, onError: (_) => null);
    final pyFuture = useExtractor
        ? Extractor.instance
              .probe(url)
              .then<Object>((v) => v, onError: (Object e) => e)
        : Future<Object>.value(ExtractorError('offline', 'off'));

    final probe = await rustFuture;
    if (probe != null &&
        probe.kind == rt.LinkKind.file &&
        (probe.status < 400)) {
      return fileResult(probe);
    }
    if (probe != null && probe.kind == rt.LinkKind.stream) {
      return streamResult(probe.finalUrl, title: _nameOf(probe.finalUrl));
    }

    final py = await pyFuture;
    if (py is Map<String, Object?>) {
      switch (py['kind']) {
        case 'playlist':
          return LinkResult(
            url: url,
            kind: LinkKind.playlist,
            title: py['title'] as String?,
            site: buildMediaResult(py, hasFfmpeg: false).site,
            uploader: py['uploader'] as String?,
            thumbnail: py['thumbnail'] as String? ?? probe?.thumbnail,
            entries: (py['entries'] as List? ?? [])
                .map((e) => (e as Map).cast<String, Object?>())
                .map(
                  (e) => PlaylistEntry(
                    title: '${e['title']}',
                    url: '${e['url']}',
                    thumbnail: e['thumbnail'] as String?,
                    duration: (e['duration'] as num?)?.toDouble(),
                    uploader: e['uploader'] as String?,
                  ),
                )
                .toList(),
          );
        case 'redirect':
          if (depth < 3) return resolve('${py['target']}', depth: depth + 1);
        case 'media':
          final r = buildMediaResult(
            py,
            hasFfmpeg: Extractor.instance.hasFfmpeg,
          );
          if (r.hasMedia) {
            return probe == null ? r : _withPageExtras(r, probe);
          }
      }
    }

    final code = py is ExtractorError ? py.code : 'unsupported';
    if (probe != null && probe.status >= 400) {
      final issue = switch (probe.status) {
        401 || 403 => code == 'unsupported' ? Issue.signIn : issueFor(code),
        404 || 410 => Issue.gone,
        451 => Issue.region,
        _ => issueFor(code == 'unsupported' ? 'network' : code),
      };
      return LinkResult(url: url, kind: LinkKind.problem, issue: issue);
    }
    if (probe == null) {
      return LinkResult(
        url: url,
        kind: LinkKind.problem,
        issue: issueFor(code == 'unsupported' ? 'network' : code),
      );
    }
    return await pageResult(
      probe,
      issue: code == 'unsupported' ? null : issueFor(code),
    );
  }

  LinkResult fileResult(rt.LinkProbe p) {
    final name = p.fileName ?? _nameOf(p.finalUrl);
    final dot = name.lastIndexOf('.');
    final ext = dot > 0
        ? name.substring(dot + 1).toLowerCase()
        : _extOf(p.finalUrl);
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final size = p.size?.toInt();
    final choice = Choice(
      key: 'file',
      kind: ChoiceKind.file,
      label: name,
      detail: ext.toUpperCase(),
      size: size,
      url: p.finalUrl,
      name: stem,
      plan: EnginePlan(
        parts: [
          PartData(
            kind: PartKindData.http,
            url: p.finalUrl,
            ext: ext,
            sizeHint: size,
          ),
        ],
        ext: ext,
      ),
    );
    return LinkResult(
      url: p.finalUrl,
      kind: LinkKind.file,
      title: name,
      site: hostLabel(p.finalUrl),
      files: [choice],
    );
  }

  Future<LinkResult> streamResult(
    String url, {
    String? title,
    String? thumbnail,
    Map<String, String> headers = const {},
  }) async {
    final choices = <Choice>[];
    try {
      final vs = await rust.streamVariants(
        url: url,
        headers: headers.entries.map((e) => (e.key, e.value)).toList(),
      );
      final seen = <int>{};
      for (final v in vs) {
        final h = v.height?.toInt();
        final rung = h == null ? null : rungFor(h);
        if (rung != null && !seen.add(rung)) continue;
        // Separate audio tracks can't be joined from transport streams: keep muxed variants.
        if (v.audioUrl != null) continue;
        choices.add(
          Choice(
            key: rung == null ? 's:${v.bandwidth}' : 'v:$rung',
            kind: ChoiceKind.video,
            label: rung == null
                ? '${(v.bandwidth.toInt() / 1000).round()} kbps'
                : qualityLabel(rung),
            detail: 'Stream',
            height: rung,
            plan: EnginePlan(
              parts: [
                PartData(
                  kind: PartKindData.hls,
                  url: v.url,
                  headers: headers,
                  ext: 'ts',
                ),
              ],
              ext: 'ts',
            ),
          ),
        );
      }
    } catch (_) {}
    if (choices.isEmpty) {
      choices.add(
        Choice(
          key: 'v:best',
          kind: ChoiceKind.video,
          label: 'Best',
          detail: 'Stream',
          plan: EnginePlan(
            parts: [
              PartData(
                kind: PartKindData.hls,
                url: url,
                headers: headers,
                ext: 'ts',
              ),
            ],
            ext: 'ts',
          ),
        ),
      );
    }
    return LinkResult(
      url: url,
      kind: LinkKind.media,
      title: title,
      thumbnail: thumbnail,
      site: hostLabel(url),
      video: choices,
    );
  }

  LinkResult _withPageExtras(LinkResult r, rt.LinkProbe p) {
    final extras = pageChoices(p);
    return r.copyWith(
      images: extras.images,
      files: extras.files,
      page: extras.page,
      thumbnail: r.thumbnail ?? p.thumbnail,
    );
  }

  Future<LinkResult> pageResult(rt.LinkProbe p, {Issue? issue}) async {
    final extras = pageChoices(p);
    final video = <Choice>[];
    final audio = <Choice>[];
    var i = 0;
    for (final m in p.media) {
      i++;
      if (m.kind == 'stream') {
        final s = await streamResult(
          m.url,
          title: p.title,
          thumbnail: p.thumbnail,
        );
        for (final c in s.video) {
          video.add(
            Choice(
              key: '${c.key}#$i',
              kind: c.kind,
              label: c.label,
              detail: c.detail,
              height: c.height,
              plan: c.plan,
            ),
          );
        }
        continue;
      }
      final ext = _extOf(m.url, fallback: m.kind == 'audio' ? 'mp3' : 'mp4');
      final c = Choice(
        key: 'm:$i',
        kind: m.kind == 'audio' ? ChoiceKind.audio : ChoiceKind.video,
        label: p.media.length == 1
            ? (m.kind == 'audio' ? 'Audio' : 'Video')
            : _nameOf(m.url),
        detail: ext.toUpperCase(),
        url: m.url,
        plan: EnginePlan(
          parts: [
            PartData(
              kind: PartKindData.http,
              url: m.url,
              ext: ext,
              headers: {'Referer': p.finalUrl},
            ),
          ],
          ext: ext,
        ),
      );
      (m.kind == 'audio' ? audio : video).add(c);
    }
    final hasMedia = video.isNotEmpty || audio.isNotEmpty;
    return LinkResult(
      url: p.finalUrl,
      kind: hasMedia ? LinkKind.media : LinkKind.page,
      title: p.title ?? hostLabel(p.finalUrl),
      site: p.siteName ?? hostLabel(p.finalUrl),
      thumbnail: p.thumbnail,
      video: video,
      audio: audio,
      images: extras.images,
      files: extras.files,
      page: extras.page,
      issue: hasMedia ? null : issue,
    );
  }

  ({List<Choice> images, List<Choice> files, Choice page}) pageChoices(
    rt.LinkProbe p,
  ) {
    final images = <Choice>[];
    var n = 0;
    for (final u in p.images) {
      n++;
      final ext = _extOf(u, fallback: 'jpg');
      images.add(
        Choice(
          key: 'img:$n',
          kind: ChoiceKind.image,
          label: _nameOf(u),
          detail: ext.toUpperCase(),
          url: u,
          name: '${p.title ?? hostLabel(p.finalUrl)} $n',
          plan: EnginePlan(
            parts: [
              PartData(
                kind: PartKindData.http,
                url: u,
                ext: ext,
                headers: {'Referer': p.finalUrl},
              ),
            ],
            ext: ext,
          ),
        ),
      );
    }
    final files = p.files.map((f) {
      final ext = f.ext.isEmpty ? 'bin' : f.ext;
      final dot = f.name.lastIndexOf('.');
      return Choice(
        key: 'f:${f.url}',
        kind: ChoiceKind.file,
        label: f.name,
        detail: ext.toUpperCase(),
        url: f.url,
        name: dot > 0 ? f.name.substring(0, dot) : f.name,
        plan: EnginePlan(
          parts: [
            PartData(
              kind: PartKindData.http,
              url: f.url,
              ext: ext,
              headers: {'Referer': p.finalUrl},
            ),
          ],
          ext: ext,
        ),
      );
    }).toList();
    final page = Choice(
      key: 'page',
      kind: ChoiceKind.page,
      label: 'Save page',
      detail: 'HTML',
      url: p.finalUrl,
      name: p.title ?? hostLabel(p.finalUrl),
      plan: EnginePlan(
        parts: [
          PartData(kind: PartKindData.http, url: p.finalUrl, ext: 'html'),
        ],
        ext: 'html',
      ),
    );
    return (images: images, files: files, page: page);
  }
}
