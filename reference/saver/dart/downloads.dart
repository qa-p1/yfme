/// The download list: starts, tracks, pauses, resumes and remembers jobs.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../src/rust/api/engine.dart' as rust;
import '../src/rust/api/types.dart' as rt;
import 'extractor.dart';
import 'models.dart';
import 'resolver.dart';

enum ItemState { preparing, queued, running, merging, paused, done, failed }

class DownloadItem {
  DownloadItem({
    required this.id,
    required this.title,
    required this.sourceUrl,
    required this.kind,
    required this.label,
    required this.detail,
    required this.dir,
    this.choiceKey,
    this.plan,
    this.thumbnail,
    this.site,
    this.state = ItemState.queued,
    this.done = 0,
    this.total = 0,
    this.speed = 0,
    this.path,
    this.errorKind,
    this.note,
    DateTime? created,
  }) : created = created ?? DateTime.now();

  final String id;
  String title;
  final String sourceUrl;
  final ChoiceKind kind;
  final String label;
  final String detail;
  final String dir;
  String? choiceKey;
  Plan? plan;
  String? thumbnail;
  String? site;
  ItemState state;
  int done;
  int total;
  double speed;
  String? path;
  String? errorKind;
  String? note;
  final DateTime created;

  double? get fraction => total > 0 ? (done / total).clamp(0, 1) : null;
  bool get isActive =>
      state == ItemState.running ||
      state == ItemState.queued ||
      state == ItemState.merging ||
      state == ItemState.preparing;
  bool get isMedia =>
      kind == ChoiceKind.video ||
      kind == ChoiceKind.videoOnly ||
      kind == ChoiceKind.audio;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'source': sourceUrl,
    'kind': kind.name,
    'label': label,
    'detail': detail,
    'dir': dir,
    'choice': choiceKey,
    'plan': plan?.toJson(),
    'thumb': thumbnail,
    'site': site,
    'state': state.name,
    'done': done,
    'total': total,
    'path': path,
    'error': errorKind,
    'note': note,
    'created': created.toIso8601String(),
  };

  factory DownloadItem.fromJson(Map<String, Object?> j) {
    var state = ItemState.values.byName(j['state'] as String? ?? 'paused');
    // Anything that was moving when the app closed waits for a tap.
    if (state == ItemState.running ||
        state == ItemState.queued ||
        state == ItemState.merging ||
        state == ItemState.preparing) {
      state = ItemState.paused;
    }
    return DownloadItem(
      id: j['id'] as String,
      title: j['title'] as String? ?? 'Download',
      sourceUrl: j['source'] as String? ?? '',
      kind: ChoiceKind.values.byName(j['kind'] as String? ?? 'file'),
      label: j['label'] as String? ?? '',
      detail: j['detail'] as String? ?? '',
      dir: j['dir'] as String? ?? '',
      choiceKey: j['choice'] as String?,
      plan: j['plan'] == null ? null : Plan.fromJson((j['plan'] as Map).cast()),
      thumbnail: j['thumb'] as String?,
      site: j['site'] as String?,
      state: state,
      done: (j['done'] as num?)?.toInt() ?? 0,
      total: (j['total'] as num?)?.toInt() ?? 0,
      path: j['path'] as String?,
      errorKind: j['error'] as String?,
      note: j['note'] as String?,
      created: DateTime.tryParse(j['created'] as String? ?? ''),
    );
  }
}

class Downloads extends ChangeNotifier {
  Downloads({
    required this.storeFile,
    required this.downloadDir,
    Resolver? resolver,
  }) : resolver = resolver ?? Resolver();

  final File storeFile;
  String downloadDir;
  final Resolver resolver;
  final List<DownloadItem> items = [];
  StreamSubscription<rt.JobEvent>? _sub;
  Timer? _saveTimer;
  int _seq = 0;

  Future<void> load() async {
    try {
      if (storeFile.existsSync()) {
        final list = jsonDecode(await storeFile.readAsString()) as List;
        items.addAll(list.map((e) => DownloadItem.fromJson((e as Map).cast())));
      }
    } catch (_) {}
    _sub = rust.engineEvents().listen(_onEvent);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }

  void _save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () async {
      final data = jsonEncode(items.map((i) => i.toJson()).toList());
      final tmp = File('${storeFile.path}.tmp');
      await tmp.writeAsString(data);
      await tmp.rename(storeFile.path);
    });
  }

  DownloadItem? byId(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  void _onEvent(rt.JobEvent e) {
    final item = byId(e.id);
    if (item == null) return;
    switch (e.state) {
      case rt.JobState.queued:
        item.state = ItemState.queued;
      case rt.JobState.running:
        item.state = ItemState.running;
        item.done = e.done.toInt();
        item.total = e.total.toInt();
        item.speed = e.speed.toDouble();
      case rt.JobState.merging:
        item.state = ItemState.merging;
        item.speed = 0;
      case rt.JobState.paused:
        item.state = ItemState.paused;
        item.speed = 0;
      case rt.JobState.done:
        item.state = ItemState.done;
        item.path = e.path;
        item.note = e.note;
        item.done = e.done.toInt();
        item.total = e.total.toInt();
        item.speed = 0;
      case rt.JobState.failed:
        if (e.errorKind == 'expired' && item.note != 'refreshed') {
          // Media links expire after a few hours: fetch fresh ones and carry on.
          item.note = 'refreshed';
          _refreshAndRestart(item);
          return;
        }
        item.state = ItemState.failed;
        item.errorKind = e.errorKind;
        item.speed = 0;
        debugPrint('job ${e.id} failed: ${e.error}');
      case rt.JobState.cancelled:
        return;
    }
    notifyListeners();
    _save();
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_seq++).toRadixString(36)}';

  String _stemFor(LinkResult r, Choice c) {
    if (c.kind == ChoiceKind.file ||
        c.kind == ChoiceKind.image ||
        c.kind == ChoiceKind.page) {
      return c.name ?? c.label;
    }
    final base = r.title ?? hostLabel(r.url);
    return switch (c.kind) {
      ChoiceKind.videoOnly => '$base (video only)',
      _ => base,
    };
  }

  /// Start downloading `choice` from `result`.
  DownloadItem add(LinkResult result, Choice choice) {
    final item = DownloadItem(
      id: _newId(),
      title: _stemFor(result, choice),
      sourceUrl: result.url,
      kind: choice.kind,
      label: choice.label,
      detail: choice.detail,
      dir: downloadDir,
      choiceKey: choice.key,
      plan: choice.plan,
      thumbnail: choice.kind == ChoiceKind.image
          ? choice.url
          : result.thumbnail,
      site: result.site,
      total: choice.size ?? 0,
    );
    items.insert(0, item);
    notifyListeners();
    _start(item);
    _save();
    return item;
  }

  /// Queue every entry of a playlist; each is resolved just before it starts.
  void addPlaylist(LinkResult list, {required bool audioOnly}) {
    final added = <DownloadItem>[];
    for (final e in list.entries) {
      final item = DownloadItem(
        id: _newId(),
        title: e.title,
        sourceUrl: e.url,
        kind: audioOnly ? ChoiceKind.audio : ChoiceKind.video,
        label: audioOnly ? 'Best audio' : '1080p',
        detail: '',
        dir: downloadDir,
        thumbnail: e.thumbnail,
        site: list.site,
        state: ItemState.preparing,
        choiceKey: audioOnly ? 'a:best' : 'v:1080',
      );
      added.add(item);
    }
    items.insertAll(0, added);
    notifyListeners();
    _save();
    _prepareQueue(added);
  }

  Future<void> _prepareQueue(List<DownloadItem> queue) async {
    // Two at a time keeps the extractor responsive for new links.
    var index = 0;
    Future<void> worker() async {
      while (index < queue.length) {
        final item = queue[index++];
        if (byId(item.id) == null) continue;
        await _prepare(item);
      }
    }

    await Future.wait([worker(), worker()]);
  }

  Choice? _pick(LinkResult r, String? key, ChoiceKind kind) {
    final all = r.allChoices.toList();
    final exact = all.where((c) => c.key == key).toList();
    if (exact.isNotEmpty) return exact.first;
    if (kind == ChoiceKind.audio) {
      return r.audio.isNotEmpty ? r.audio.first : null;
    }
    // Closest video quality at or below what was asked, else the best there is.
    final want = int.tryParse((key ?? '').split(':').last) ?? 1080;
    final under = r.video.where((c) => (c.height ?? 0) <= want).toList();
    if (under.isNotEmpty) return under.first;
    return r.video.isNotEmpty ? r.video.last : null;
  }

  Future<bool> _prepare(DownloadItem item) async {
    try {
      final r = await resolver.resolve(item.sourceUrl);
      final c = _pick(r, item.choiceKey, item.kind);
      if (c == null) throw StateError('nothing to download');
      item.plan = c.plan;
      item.choiceKey = c.key;
      item.thumbnail ??= r.thumbnail;
      if (item.title.isEmpty && r.title != null) item.title = r.title!;
      if (c.size != null) item.total = c.size!;
      if (byId(item.id) == null) return false;
      _start(item);
      return true;
    } catch (_) {
      item.state = ItemState.failed;
      item.errorKind = 'resolve';
      notifyListeners();
      _save();
      return false;
    }
  }

  Future<void> _refreshAndRestart(DownloadItem item) async {
    item.state = ItemState.preparing;
    notifyListeners();
    await _prepare(item);
  }

  void _start(DownloadItem item) {
    final plan = item.plan;
    if (plan == null) {
      _prepare(item);
      return;
    }
    item.state = ItemState.queued;
    item.errorKind = null;
    switch (plan) {
      case EnginePlan():
        Directory(item.dir).createSync(recursive: true);
        rust.jobStart(
          spec: rt.JobSpec(
            id: item.id,
            dir: item.dir,
            stem: item.title,
            ext: plan.ext,
            mux: plan.mux,
            parts: plan.parts
                .map(
                  (x) => rt.PartSpec(
                    kind: switch (x.kind) {
                      PartKindData.http => rt.PartKind.http,
                      PartKindData.hls => rt.PartKind.hls,
                      PartKindData.segments => rt.PartKind.segments,
                    },
                    url: x.url,
                    headers: x.headers.entries
                        .map((e) => (e.key, e.value))
                        .toList(),
                    sizeHint: x.sizeHint == null
                        ? null
                        : BigInt.from(x.sizeHint!),
                    ext: x.ext,
                    initUrl: x.initUrl,
                    segmentUrls: x.segmentUrls,
                  ),
                )
                .toList(),
          ),
        );
      case YtdlpPlan():
        _runExtractorJob(item, plan);
    }
    notifyListeners();
  }

  Future<void> _runExtractorJob(DownloadItem item, YtdlpPlan plan) async {
    item.state = ItemState.running;
    notifyListeners();
    try {
      final path = await Extractor.instance.download(
        jobId: item.id,
        url: plan.pageUrl,
        format: plan.format,
        dir: item.dir,
        stem: rust.safeFileStem(name: item.title),
        audioFormat: plan.audioFormat,
        onProgress: (done, total, speed) {
          item
            ..done = done
            ..total = total > 0 ? total : item.total
            ..speed = speed
            ..state = ItemState.running;
          notifyListeners();
        },
      );
      item
        ..state = ItemState.done
        ..path = path
        ..speed = 0;
      if (File(path).existsSync()) {
        item.done = item.total = File(path).lengthSync();
      }
    } catch (e) {
      if (item.state != ItemState.paused) {
        item
          ..state = ItemState.failed
          ..errorKind = e is ExtractorError ? e.code : 'network';
      }
    }
    notifyListeners();
    _save();
  }

  void pause(String id) {
    final item = byId(id);
    if (item == null) return;
    if (item.plan is YtdlpPlan) {
      item.state = ItemState.paused;
      Extractor.instance.cancelDownload(id);
      notifyListeners();
    } else {
      rust.jobPause(id: id);
    }
  }

  void resume(String id) {
    final item = byId(id);
    if (item == null) return;
    _start(item);
  }

  void retry(String id) {
    final item = byId(id);
    if (item == null) return;
    if (item.errorKind == 'expired' ||
        item.errorKind == 'resolve' ||
        item.plan == null) {
      item.note = null;
      _refreshAndRestart(item);
    } else {
      _start(item);
    }
  }

  /// Stop and forget; partial data is removed. Finished files stay on disk.
  void remove(String id) {
    final item = byId(id);
    if (item == null) return;
    if (item.state != ItemState.done) {
      if (item.plan is YtdlpPlan) {
        Extractor.instance.cancelDownload(id);
      } else {
        rust.jobCancel(id: id);
      }
    }
    items.remove(item);
    notifyListeners();
    _save();
  }

  void clearFinished() {
    items.removeWhere((i) => i.state == ItemState.done);
    notifyListeners();
    _save();
  }

  int get activeCount => items.where((i) => i.isActive).length;

  /// Combined speed of everything running.
  double get totalSpeed =>
      items.fold(0, (s, i) => s + (i.state == ItemState.running ? i.speed : 0));

  bool fileExists(DownloadItem i) =>
      i.path != null && File(i.path!).existsSync();

  String displayName(DownloadItem i) =>
      i.path == null ? i.title : p.basename(i.path!);
}
