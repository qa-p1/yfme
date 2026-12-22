import 'dart:async';

import '../../core/core_api.dart';
import '../../system/next_drop.dart';
import '../../system/passing.dart';
import 'doc.dart';

/// Saves a note while it is written: soon after the last letter, one change after the other, and at once when the page goes.
/// A new note is dropped with its first words, so an empty one leaves nothing.
class NoteKeeper {
  NoteKeeper(
    this.core,
    this.doc, {
    this.id,
    this.next = const NextDrop(),
    this.onDropped,
    this.onFailed,
  });

  final CoreApi core;
  final NoteDoc doc;

  /// Null until a new note was dropped.
  String? id;

  /// How a new one is dropped: where to, hidden, for how long.
  final NextDrop next;
  final void Function(String id)? onDropped;
  final void Function(Object error)? onFailed;

  static const wait = Duration(milliseconds: 400);
  static const _again = Duration(seconds: 5);
  Timer? _timer;
  Future<void> _last = Future.value();

  void soon() {
    _timer?.cancel();
    _timer = Timer(wait, () => now().ignore());
  }

  /// Saves what there is. Done when the core has it.
  Future<void> now() {
    _timer?.cancel();
    return _last = _last.then((_) => _save());
  }

  Future<void> _save() async {
    if (id == null && doc.isEmpty) return;
    final out = doc.takeChanges();
    if (out.isEmpty) return;
    try {
      if (id case final id?) {
        await core.run(SetFields(id, out));
        return;
      }
      final made = await core.drop(
        next.on(
          Drop(
            kind: doc.kind,
            title: out['title'] as String?,
            more: {
              for (final e in out.entries)
                if (e.key.startsWith('p/')) e.key: e.value,
            },
          ),
        ),
      );
      id = made;
      onDropped?.call(made);
    } on Object catch (e) {
      doc.failed(out);
      if (_closed) return;
      onFailed?.call(e);
      _timer?.cancel();
      _timer = Timer(_again, () => now().ignore());
    }
  }

  bool _closed = false;

  /// The page goes. What is written is still saved.
  void close() {
    _closed = true;
    now().ignore();
  }

  /// Takes files into the note and gives what a line needs to know of each. The note is saved first, because files belong to
  /// a thing that is there.
  Future<List<Map<String, Object?>>> attach(Passing passing, List<DropFile> files) async {
    await now();
    final to = id ?? await _empty();
    final out = <Map<String, Object?>>[];
    for (final f in files) {
      final mine = await passing.own(f);
      final name = f.name ?? (f.path ?? '').split(RegExp(r'[/\\]')).last;
      // Two pictures with one name are two pictures: the core keeps one file for each name.
      final own = '${DateTime.now().microsecondsSinceEpoch}-$name';
      await core.run(Attach(to, [mine.copyWith(name: own, role: 'part')]));
      final got = (await core.thing(to))?.files.where((x) => x.name == own).firstOrNull;
      if (got == null) throw const AppFailure('unknown', why: 'attach');
      out.add(got.copyWith(name: name, mime: mimeOfName(name)).toJson());
    }
    return out;
  }

  /// A new note that begins with a picture.
  Future<String> _empty() async {
    final l = doc.lines.first;
    final made = await core.drop(next.on(Drop(kind: 'note', more: {'p/${l.id}': l.toJson()})));
    id = made;
    onDropped?.call(made);
    return made;
  }
}

/// What kind of file a name says it is, as far as a page has to know.
String mimeOfName(String name) => switch (name.split('.').last.toLowerCase()) {
  'jpg' || 'jpeg' => 'image/jpeg',
  final e when const {'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'avif', 'tiff'}.contains(e) =>
    'image/$e',
  'pdf' => 'application/pdf',
  _ => 'application/octet-stream',
};
