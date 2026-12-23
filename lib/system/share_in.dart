import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';

/// One piece of what another app shares: words, or a file by its path, or by Android's `content://` address.
@immutable
class SharedItem {
  const SharedItem({
    this.text,
    this.path,
    this.uri,
    this.name,
    this.mime = '',
    this.size,
    this.folder = false,
    this.take = false,
  });

  factory SharedItem.of(Map<String, Object?> j) => SharedItem(
    text: j['text'] as String?,
    path: j['path'] as String?,
    uri: j['uri'] as String?,
    name: j['name'] as String?,
    mime: str(j['mime']),
    size: wholeOr(j['size']),
    folder: yes(j['folder']),
    take: yes(j['take']),
  );

  final String? text;
  final String? path;
  final String? uri;
  final String? name;
  final String mime;
  final int? size;
  final bool folder;

  /// It was made for yfme alone, so it is moved and not copied.
  final bool take;

  bool get isFile => path != null || uri != null;
  String get fileName => name ?? (path ?? uri ?? '').split(RegExp(r'[/\\]')).last;

  /// `image`, `video`, `audio` or empty, from the type or from the name.
  String get sort {
    final m = mime.split('/').first;
    if (const {'image', 'video', 'audio'}.contains(m)) return m;
    return switch (fileName.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'heic' || 'heif' || 'avif' || 'bmp' => 'image',
      'mp4' || 'mov' || 'mkv' || 'webm' || 'avi' || 'm4v' || '3gp' => 'video',
      'mp3' || 'm4a' || 'wav' || 'flac' || 'ogg' || 'opus' || 'aac' => 'audio',
      _ => '',
    };
  }
}

/// What came in one go.
@immutable
class Shared {
  const Shared(this.items, {this.subject = '', this.problem, this.drop, this.box});
  final List<SharedItem> items;

  /// The title that some apps give along.
  final String subject;

  /// It was to be kept, and that did not work.
  final AppFailure? problem;

  /// What the person had chosen then.
  final Drop? drop;

  /// The folder in the Inbox that it lies in. It stays there until it is kept or forgotten.
  final String? box;

  Iterable<SharedItem> get files => items.where((i) => i.isFile);

  /// The link in it, if that is what it is about.
  String? get link => files.isEmpty ? linkIn(words) : null;
  String get words =>
      items.map((i) => i.text?.trim() ?? '').where((t) => t.isNotEmpty).toSet().join('\n');
}

final _address = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// The first web address in a text, without the full stop or bracket behind it.
String? linkIn(String text) {
  final m = _address.firstMatch(text)?.group(0);
  if (m == null) return null;
  var out = m.replaceFirst(RegExp(r'[.,;:!?…"“”’]+$'), '');
  // A bracket belongs to the address only when it was opened in it.
  while (out.endsWith(')') && ')'.allMatches(out).length > '('.allMatches(out).length) {
    out = out.substring(0, out.length - 1);
  }
  return Uri.tryParse(out)?.host.isNotEmpty ?? false ? out : null;
}

/// What other apps share with yfme. Android and iPhone hand it over on the channel below; computers with "Send to yfme",
/// which starts yfme with the paths.
///
/// **The channel `io.github.qap1.yfme/share`.**
///
/// From the system to Dart:
/// - `came {items: [{text?, uri?, path?, name?, mime?, size?, folder?, take?}], subject?}`: something was shared while yfme
///   runs. Android: `ShareActivity` for `SEND`, `SEND_MULTIPLE` and `PROCESS_TEXT`. `subject` is `EXTRA_SUBJECT` or
///   `EXTRA_TITLE`. Also what is dropped into yfme's window from an app beside it.
/// - `look`: something came into the Inbox while yfme is open, as an iPad does with what is dropped into it.
///
/// From Dart to the system:
/// - `first` → the same map, or null: what yfme was started with. It is given once.
/// - `open {uri}` → `{path, take, name, size, mime, folder?}`: makes a stream, or a folder that was picked, readable by path. Android
///   lets nobody open another app's file by a path, so it is copied in blocks of 1 MB into `Inbox` in yfme's own folder, with
///   `take: true`: the core then moves it and copies nothing. Error `disk_full` or `not_found`.
/// - `shown`: the page Share is there, so Android takes away what covered yfme until then.
/// - `close {path}`: the core is done with a path that `open` gave.
/// - `done {kept}` → true when the window that was opened over the other app closes itself. False: yfme is open itself,
///   and the page goes.
/// - `inbox` → the path of the folder `Inbox` in iOS's app group, or null.
///
/// **The Inbox.** The iPhone's share sheet writes a folder for each share: the files first, `share.json` last, by renaming
/// it. In it are the same `items` with `path` relative to the folder, and `keep: {note?, collections?, to?, remind?: {at, text}}` when
/// the person pressed "Keep it" there. Then it is dropped without asking again. With `clip: true` it is what the person copied, handed
/// over by the keyboard. The folder goes once the core has it. Without `keep`, as what is dropped into an iPad's window, the page Share asks,
/// about one after the other.
///
/// Without an app group the share sheet opens `yfme://share?text=…`, which `links.dart` gives to [hand].
class ShareIn {
  ShareIn(this.core, {this.channel = const MethodChannel('io.github.qap1.yfme/share')}) {
    _handed.addListener(_take);
    _take();
    _ready = _start();
  }

  static final _handed = ValueNotifier<Shared?>(null);

  /// Words that came with a link, which opens the page Share itself.
  static void hand(String text) => _handed.value = Shared([SharedItem(text: text)]);

  void _take() {
    final s = _handed.value;
    if (s == null) return;
    now.value = s;
    // Only once. Setting it calls this again, which then does nothing.
    _handed.value = null;
  }

  AppLifecycleListener? _life;

  final CoreApi core;
  final MethodChannel channel;

  /// What waits for the person to keep it. The page Share shows it.
  final now = ValueNotifier<Shared?>(null);
  final _came = StreamController<Shared>.broadcast();

  /// Something came. The app opens `/share`.
  Stream<Shared> get came => _came.stream;
  late final Future<void> _ready;
  String? _inbox;
  bool _phone = Platform.isAndroid || Platform.isIOS;

  /// Turns what was shared into what is put in the chat. Used by every way in.
  static Drop take(List<SharedItem> items, {String subject = ''}) {
    final all = Shared(items, subject: subject);
    final files = [
      for (final i in all.files)
        DropFile(
          path: i.path,
          uri: i.path == null ? i.uri : null,
          name: i.name,
          folder: i.folder,
          take: i.take,
          // Each of several is one of them, not a part of the first.
          role: i.folder ? null : 'main',
        ),
    ];
    final words = all.words;
    if (files.isNotEmpty) return Drop(files: files, note: words.isEmpty ? null : words);
    final link = all.link;
    if (link == null) {
      final title = subject.trim();
      return Drop(
        text: words,
        // A subject that only repeats the text says nothing.
        title: title.isEmpty || words.startsWith(title) ? null : title,
        kind: title.isEmpty || words.startsWith(title) ? '' : 'note',
      );
    }
    // The words around a link are often its title, or why it was sent.
    final rest = words
        .replaceFirst(link, ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\s*\n\s*'), '\n')
        .trim();
    return Drop(
      text: rest.length < 2 ? null : rest,
      title: subject.trim().isEmpty || subject.trim() == rest ? null : subject.trim(),
      more: {
        'link': {'url': link},
      },
    );
  }

  Future<void> _start() async {
    if (!_phone) return;
    channel.setMethodCallHandler((c) async {
      if (c.method == 'came') offer(_read(object(c.arguments)));
      if (c.method == 'look') await look();
    });
    try {
      final first = await channel.invokeMethod<Object?>('first');
      if (first is Map) offer(_read(object(first)));
      _inbox = await channel.invokeMethod<String>('inbox');
    } on MissingPluginException {
      _phone = false;
    } on PlatformException catch (e) {
      Log.error('what was shared could not be read', e);
    }
    await look();
    // The share sheet leaves things there while yfme is asleep.
    if (_inbox != null) _life = AppLifecycleListener(onResume: () => look().ignore());
  }

  static Shared _read(Map<String, Object?> j) => Shared([
    for (final i in listOf(j['items'], object)) SharedItem.of(i),
  ], subject: str(j['subject']));

  /// Shows something to be kept. Files handed over when yfme starts come this way too.
  void offer(Shared s) {
    if (s.items.isEmpty) return;
    now.value = s;
    _came.add(s);
  }

  /// Keeps what was shared as [d] says. It returns at once when [d] needs nothing opened, and else goes on by itself. What does
  /// not work comes back to the page, so that nothing is lost.
  Future<String?> keep(Shared s, Drop d) async {
    if (now.value == s) now.value = null;
    final box = s.box;
    if (box != null) _keeping.add(box);
    final opened = <String>[];
    try {
      final files = <DropFile>[];
      for (final f in d.files) {
        if (f.uri == null) {
          files.add(f);
          continue;
        }
        final got = object(await channel.invokeMethod<Object?>('open', {'uri': f.uri}));
        final at = str(got['path']);
        if (at.isEmpty) throw const AppFailure('not_found');
        opened.add(at);
        files.add(
          DropFile(
            path: at,
            name: f.name ?? got['name'] as String?,
            folder: f.folder,
            take: yes(got['take']),
            role: f.role,
          ),
        );
      }
      final id = await core.drop(d.copyWith(files: files));
      if (opened.isNotEmpty) unawaited(_close(id, opened));
      if (box != null) unawaited(_taken(id, Directory(box)));
      return id;
    } on Object catch (e) {
      Log.error('what was shared could not be kept', e);
      final why = e is PlatformException
          ? AppFailure(e.code == 'disk_full' ? 'disk_full' : 'not_found')
          : failureOf(e);
      _keeping.remove(box);
      offer(Shared(s.items, subject: s.subject, problem: why, drop: d, box: box));
      return null;
    }
  }

  /// The page is to be seen now.
  Future<void> shown() async {
    if (!_phone) return;
    try {
      await channel.invokeMethod<void>('shown');
    } on Object {
      // Android takes the cover away by itself after a moment.
    }
  }

  /// Lets go of opened files once the core has read them to their end.
  Future<void> _close(String id, List<String> paths) async {
    bool done() => !core.now.taking.containsKey(id);
    // It is listed there a moment after the drop.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!done()) await core.states.firstWhere((_) => done()).then((_) {}, onError: (Object _) {});
    for (final p in paths) {
      await channel.invokeMethod<void>('close', {'path': p}).catchError((Object _) {});
    }
  }

  /// Closing without keeping leaves nothing behind.
  Future<void> forget(Shared s) async {
    if (now.value == s) now.value = null;
    for (final i in s.files.where((i) => i.take && i.path != null)) {
      try {
        await File(i.path!).delete();
      } on FileSystemException {
        // It is only a copy in the cache, which the system clears too.
      }
    }
    if (s.box case final box?) {
      try {
        await Directory(box).delete(recursive: true);
      } on FileSystemException catch (e) {
        Log.warn('the Inbox: ${e.runtimeType}');
      }
      unawaited(_next());
    }
  }

  /// Closes the window over the other app. False when it is yfme itself.
  Future<bool> done({required bool kept}) async {
    if (!_phone) return false;
    try {
      return await channel.invokeMethod<bool>('done', {'kept': kept}) ?? false;
    } on Object {
      return false;
    }
  }

  /// Takes what the iPhone's share sheet left in the Inbox. Call it when yfme comes to the front.
  Future<void> look() => _looking ??= _look().whenComplete(() => _looking = null);

  /// Folders of the Inbox that the core takes in right now.
  final _keeping = <String>{};
  bool _closed = false;

  /// The one that waited behind this one, after the page has had the time to close.
  Future<void> _next() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!_closed) await look();
  }

  // Two that look at the same time would take the same thing twice.
  Future<void>? _looking;

  Future<void> _look() async {
    final at = _inbox;
    if (at == null || !Directory(at).existsSync()) return;
    final all = Directory(at).listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in all) {
      final list = File(path.join(d.path, 'share.json'));
      if (!list.existsSync()) continue; // still being written
      try {
        await _box(d, object(jsonDecode(await list.readAsString())));
      } on Object catch (e) {
        // It stays, and is tried again the next time.
        Log.error('something in the Inbox could not be kept', e);
      }
    }
  }

  /// Waits for the start, for tests and for whoever sends the first page.
  Future<void> get ready => _ready;
  set inbox(String? at) => _inbox = at;

  Future<void> _box(Directory d, Map<String, Object?> j) async {
    if (_keeping.contains(d.path)) return;
    final items = [
      for (final i in listOf(j['items'], object))
        SharedItem.of({
          ...i,
          // Only files in this very folder, whatever the list says.
          if (i['path'] is String) 'path': path.join(d.path, path.basename(str(i['path']))),
          'take': true,
          'uri': null,
        }),
    ];
    if (items.isEmpty) return;
    if (yes(j['clip'])) {
      final words = items.map((i) => i.text ?? '').where((t) => t.isNotEmpty).join('\n');
      if (words.isNotEmpty) await core.run(TakeCopy({'text': words}));
      await d.delete(recursive: true);
      return;
    }
    final keep = j['keep'];
    if (keep is! Map) {
      // This is called each time yfme comes to the front, and the page may show this one, or another, already.
      if (now.value != null) return;
      offer(Shared(items, subject: str(j['subject']), box: d.path));
      return;
    }
    final k = object(keep);
    final plain = take(items, subject: str(j['subject']));
    final note = [str(k['note']).trim(), plain.note ?? ''].where((x) => x.isNotEmpty).join('\n');
    final id = await core.drop(
      plain.copyWith(
        note: note.isEmpty ? null : note,
        collections: listOf(k['collections'], str),
        to: k['to'] as String?,
        remind: k['remind'] is Map ? Remind.fromJson(object(k['remind'])) : null,
      ),
    );
    _keeping.add(d.path);
    unawaited(_taken(id, d));
  }

  /// It is in the chat, so it is not taken again. The core still reads the files, and the folder goes when it has them.
  Future<void> _taken(String id, Directory d) async {
    try {
      await File(path.join(d.path, 'share.json')).delete();
      _keeping.remove(d.path);
      _next().ignore();
      await Future<void>.delayed(const Duration(seconds: 1));
      bool done() => !core.now.taking.containsKey(id);
      if (!done()) await core.states.firstWhere((_) => done()).then((_) {}, onError: (_) {});
      if (d.existsSync() && (await core.thing(id))?.saveState != 'failed') {
        await d.delete(recursive: true);
      }
    } on Object catch (e) {
      Log.warn('the Inbox: ${e.runtimeType}');
    }
  }

  void close() {
    _closed = true;
    _handed.removeListener(_take);
    _life?.dispose();
    _came.close().ignore();
    now.dispose();
  }
}

final shareInProvider = Provider<ShareIn>((ref) {
  final s = ShareIn(ref.watch(coreProvider));
  ref.onDispose(s.close);
  return s;
});
