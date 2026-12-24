import 'dart:math';

import '../../core/core_api.dart';
import 'line.dart';

export 'line.dart';

/// Where the cursor belongs after a change.
typedef Spot = ({String line, int at});

/// One step that can be taken back: what the lines were before and after it.
class _Step {
  _Step(this.before, this.after, this.spot, {this.typed = false});
  final Map<String, Line?> before;
  final Map<String, Line?> after;
  final Spot? spot;

  /// Letters went into one line. More of them join this step.
  final bool typed;
}

/// A note as lines that are changed one by one. It knows which fields of its thing the core has, so it saves only what
/// changed, and takes in what another device changed without touching what is written here at the same time.
///
/// A text, a list and a note without formatting are one field `text`. A note becomes paragraphs, `p/<id>`, with its first
/// change; a text when it gets something that plain words cannot hold.
class NoteDoc {
  NoteDoc({this.kind = 'note'}) : _paragraphs = kind == 'note' {
    if (kind != 'list') _lines = [Line(_newId(), o: between(null, null))];
  }

  /// A new list, with a line to write the first thing on.
  factory NoteDoc.list() {
    final doc = NoteDoc(kind: 'list');
    doc._lines = [Line(doc._newId(), o: between(null, null), t: 'check')];
    return doc;
  }

  factory NoteDoc.of(Thing t) => NoteDoc(kind: t.kind)..take(t);

  /// Of the thing as it is saved: `note`, `text` or `list`.
  String kind;
  bool _paragraphs;
  List<Line> _lines = [];
  final _title = _TitleLine();

  final _known = <String, Object?>{};
  final _before = <String, Object?>{};
  final _sent = <String, List<Object?>>{};
  bool _edited = false;

  final _undo = <_Step>[];
  final _redo = <_Step>[];

  List<Line> get lines => _lines;
  String get title => _title.now.s;
  bool get isList => kind == 'list';
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Nothing to keep yet.
  bool get isEmpty => title.trim().isEmpty && _lines.every((l) => !l.block && l.s.trim().isEmpty);

  int indexOf(String id) => _lines.indexWhere((l) => l.id == id);
  Line? line(String id) =>
      id == _TitleLine.id ? _title.now : _lines.where((l) => l.id == id).firstOrNull;

  String _newId() =>
      [for (var i = 0; i < 10; i++) 'abcdefghjkmnpqrstuvwxyz23456789'[_dice.nextInt(31)]].join();
  static final _dice = Random.secure();

  /// Which number a line of a numbered list has.
  int numberOf(int i) {
    var n = 1;
    while (i - n >= 0 && _lines[i - n].t == 'num') {
      n++;
    }
    return n;
  }

  // ---- changing ----

  /// Puts lines in place of others. Null takes one away.
  void _change(Map<String, Line?> set, {Spot? spot, bool typed = false, bool fresh = false}) {
    final before = {for (final id in set.keys) id: line(id)};
    if (set.entries.every((e) => before[e.key] == e.value)) return;
    final last = _undo.lastOrNull;
    if (typed &&
        !fresh &&
        last != null &&
        last.typed &&
        last.after.keys.single == set.keys.single) {
      last.after[set.keys.single] = set.values.single;
    } else {
      _undo.add(_Step(before, {...set}, spot, typed: typed));
      if (_undo.length > 500) _undo.removeAt(0);
    }
    _redo.clear();
    _put(set);
  }

  void _put(Map<String, Line?> set) {
    _edited = true;
    for (final MapEntry(key: id, value: l) in set.entries) {
      if (id == _TitleLine.id) {
        _title.now = l ?? const Line(_TitleLine.id);
        continue;
      }
      _lines.removeWhere((x) => x.id == id);
      if (l != null) _lines.add(l);
    }
    _sort();
    if (kind == 'note' ||
        kind == 'text' &&
            (title.trim().isNotEmpty ||
                _lines.any((l) => l.t != 'p' || l.bold.isNotEmpty || l.links.isNotEmpty))) {
      kind = 'note';
      _paragraphs = true;
    }
  }

  void _sort() => _lines.sort((a, b) {
    final n = a.o.compareTo(b.o);
    return n != 0 ? n : a.id.compareTo(b.id);
  });

  Spot? undo() => _back(_undo, _redo, (s) => (s.after, s.before));
  Spot? redo() => _back(_redo, _undo, (s) => (s.before, s.after));

  /// A line that another device has changed since stays as it is; then the step before is tried.
  Spot? _back(
    List<_Step> from,
    List<_Step> to,
    (Map<String, Line?>, Map<String, Line?>) Function(_Step) ways,
  ) {
    while (from.isNotEmpty) {
      final step = from.removeLast();
      final (now, then) = ways(step);
      final set = {
        for (final id in now.keys)
          if (line(id) == now[id]) id: then[id],
      };
      if (set.isEmpty) continue;
      to.add(step);
      _put(set);
      final id = then.entries.where((e) => e.value != null && !e.value!.block).firstOrNull?.key;
      if (id == null) return step.spot;
      final (a, b) = (now[id]?.s ?? '', then[id]!.s);
      final (at, _, came) = change(a, b);
      return (line: id, at: at + came);
    }
    return null;
  }

  void setTitle(String text) => _type(_title.now, _title.now.copyWith(s: text));

  /// The words of a line, as they stand after a letter was typed. A line break in them makes new lines. Gives where the
  /// cursor belongs when it has to go elsewhere.
  Spot? type(String id, String text, {int? cursor, bool? asBold}) {
    final l = line(id);
    if (l == null) return null;
    if (l.t == 'code') return _typeCode(l, text);
    if (text.contains('\n')) return _typeLines(l, text);
    final next = l.withText(text, asBold: asBold);
    if (l.t == 'p' && !isList && text.length == l.s.length + 1) {
      if (_shortcut(next, cursor) case (final Line made, final Line plain)) {
        _type(l, plain);
        _change({id: made});
        return (line: id, at: 0);
      }
    }
    _type(l, next);
    return null;
  }

  void _type(Line old, Line next) {
    final (at, gone, came) = change(old.s, next.s);
    _change(
      {old.id: next},
      spot: (line: old.id, at: at + gone),
      typed: gone + came == 1,
      // Undo goes back word by word.
      fresh: came == 1 && at > 0 && old.s[at - 1] == ' ' && next.s[at] != ' ',
    );
  }

  static final _marks = <String, String>{
    '# ': 'h',
    '- ': 'bullet',
    '* ': 'bullet',
    '[] ': 'check',
    '[ ] ': 'check',
    '1. ': 'num',
    '> ': 'quote',
    '``` ': 'code',
  };

  /// "- " at the start of a line makes it one of a list.
  (Line, Line)? _shortcut(Line typed, int? cursor) {
    for (final MapEntry(key: mark, value: t) in _marks.entries) {
      if (typed.s.startsWith(mark) && (cursor ?? mark.length) == mark.length) {
        return (typed.withText(typed.s.substring(mark.length)).copyWith(t: t), typed);
      }
    }
    return null;
  }

  /// In code a line break is one more line of the same code. Two at its end leave it.
  Spot? _typeCode(Line l, String text) {
    if (text.length == l.s.length + 1 && text.endsWith('\n\n')) {
      final next = Line(_newId(), o: _after(indexOf(l.id)));
      _change({l.id: l.copyWith(s: text.substring(0, text.length - 2)), next.id: next});
      return (line: next.id, at: 0);
    }
    _change({l.id: l.copyWith(s: text)}, spot: (line: l.id, at: l.s.length));
    return null;
  }

  Spot _typeLines(Line l, String text) {
    final typed = l.withText(text);
    final parts = text.split('\n');
    final i = indexOf(l.id);
    if (l.id == _TitleLine.id) {
      // Enter in the title goes on in the text.
      _change({l.id: l.copyWith(s: parts.first)});
      final rest = parts.skip(1).join('\n');
      return insertText(0, rest);
    }
    final listed = const {'check', 'bullet', 'num'}.contains(l.t) && !isList;
    if (parts.length == 2 && listed && l.s.isEmpty) {
      // Enter on an empty line of a list ends the list.
      _change({l.id: l.copyWith(t: 'p', done: false)});
      return (line: l.id, at: 0);
    }
    if (isList && text.trim().isEmpty) return (line: l.id, at: 0);
    final set = <String, Line?>{};
    var (from, place) = (0, l.o);
    final high = i + 1 < _lines.length ? _lines[i + 1].o : null;
    late Line last;
    for (final (n, part) in parts.indexed) {
      final end = from + part.length;
      if (n == 0) {
        last = typed.part(l.id, 0, end);
      } else {
        place = _between(place, high, set, i + 1);
        var made = typed.part(_newId(), from, end).copyWith(o: place, done: false);
        if (l.t == 'h' || l.t == 'quote' && part.isEmpty) made = made.copyWith(t: 'p');
        if (made.t == 'p' && parts.length > 2) made = read(made);
        last = made;
      }
      set[last.id] = last;
      from = end + 1;
    }
    // What stood behind the cursor stays behind it.
    final (at, gone, _) = change(l.s, text);
    final rest = l.s.length - at - gone;
    _change(set, spot: (line: l.id, at: at));
    return (line: last.id, at: max(0, last.s.length - rest));
  }

  /// Where new lines go when two devices put theirs at the same place: what follows is moved out of the way.
  String _between(String low, String? high, Map<String, Line?> set, int next) {
    if (high == null || low.compareTo(high) < 0) {
      final x = between(low, high);
      if (high == null || x.compareTo(high) < 0) return x;
    }
    final place = between(low, null);
    var at = place;
    for (var i = next; i < _lines.length && _lines[i].o.compareTo(at) <= 0; i++) {
      final far = _lines.skip(i + 1).map((l) => l.o).where((o) => o.compareTo(at) > 0).firstOrNull;
      at = between(at, far);
      set[_lines[i].id] = _lines[i].copyWith(o: at);
    }
    return place;
  }

  String _after(int i) {
    final set = <String, Line?>{};
    final place = _between(
      i < 0 ? '' : _lines[i].o,
      i + 1 < _lines.length ? _lines[i + 1].o : null,
      set,
      i + 1,
    );
    if (set.isNotEmpty) _put(set);
    return place;
  }

  /// A line as others write it: `# `, `- [x] `, `- `, `1. `, `> `.
  static Line read(Line l) {
    final m = RegExp(r'^(#{1,6} |[-*] \[( |x|X)\] |\[( |x|X)?\] |[-*•] |\d{1,3}[.)] |> )')
        .firstMatch(l.s);
    if (m == null) return l;
    final mark = m[1]!;
    final t = mark.startsWith('#')
        ? 'h'
        : mark.contains('[')
        ? 'check'
        : mark.startsWith('>')
        ? 'quote'
        : mark[0].contains(RegExp(r'\d'))
        ? 'num'
        : 'bullet';
    return l
        .withText(l.s.substring(mark.length))
        .copyWith(t: t, done: mark.toLowerCase().contains('x'));
  }

  /// Text put in at the place [i], line by line.
  Spot insertText(int i, String text) {
    final set = <String, Line?>{};
    var place = i == 0 ? '' : _lines[i - 1].o;
    final high = i < _lines.length ? _lines[i].o : null;
    late Line last;
    for (final part in text.split('\n')) {
      place = _between(place, high, set, i);
      last = read(Line(_newId(), o: place, s: part));
      set[last.id] = last;
    }
    _change(set);
    return (line: last.id, at: last.s.length);
  }

  /// The delete key at the very start of a line: it is plain first, then it joins the one before.
  Spot? joinBack(String id) {
    final i = indexOf(id);
    if (i < 0) return null;
    final l = _lines[i];
    if (l.t != 'p' && !isList) {
      _change({id: l.copyWith(t: 'p', done: false)});
      return (line: id, at: 0);
    }
    if (i == 0) return null;
    final before = _lines[i - 1];
    if (before.block) {
      if (l.s.isNotEmpty) return null;
      _change({id: null});
      final up = _lines.take(i).toList().reversed.where((x) => !x.block).firstOrNull;
      return up == null ? null : (line: up.id, at: up.s.length);
    }
    final at = before.s.length;
    _change(
      {
        before.id: before.copyWith(
          s: before.s + l.s,
          bold: [...before.bold, ...shifted(l.bold, at)].fold<List<Span>>([], addSpan),
          links: [...before.links, ...shifted(l.links, at)],
        ),
        id: null,
      },
      spot: (line: id, at: 0),
    );
    return (line: before.id, at: at);
  }

  /// Makes a line one of another kind, or a plain one again when it is that already.
  void make(String id, String t) {
    final l = line(id);
    if (l == null || l.block || id == _TitleLine.id) return;
    final to = l.t == t ? 'p' : t;
    _change({
      id: l.copyWith(
        t: to,
        done: false,
        bold: to == 'code' ? const [] : null,
        links: to == 'code' ? const [] : null,
      ),
    });
  }

  void tick(String id) {
    final l = line(id);
    if (l != null) _change({id: l.copyWith(done: !l.done)});
  }

  bool isBold(String id, int a, int b) {
    final l = line(id);
    if (l == null) return false;
    return a == b
        ? l.bold.any((x) => x.a < a && a <= x.b)
        : l.bold.any((x) => x.a <= a && b <= x.b);
  }

  void setBold(String id, int a, int b, {required bool on}) {
    final l = line(id);
    if (l == null || a >= b) return;
    _change({id: l.copyWith(bold: on ? addSpan(l.bold, Span(a, b)) : cutSpan(l.bold, a, b))});
  }

  /// The words from [a] to [b] lead to [url], or nowhere any more.
  void setLink(String id, int a, int b, String? url) {
    final l = line(id);
    if (l == null || a >= b) return;
    final rest = cutSpan(l.links, a, b);
    _change({
      id: l.copyWith(
        links: url == null ? rest : ([...rest, Span(a, b, url)]..sort((x, y) => x.a - y.a)),
      ),
    });
  }

  /// A new line after [id], or at the end. An empty line there gives its place. Gives the id of the new one.
  String add(
    String? id, {
    String t = 'p',
    String s = '',
    Map<String, Object?>? file,
    List<List<String>> rows = const [],
  }) {
    var i = id == null ? _lines.length - 1 : indexOf(id);
    if (i < 0) i = _lines.length - 1;
    final here = i < 0 ? null : _lines[i];
    final made = Line(_newId(), o: _after(i), t: t, s: s, file: file, rows: rows);
    final set = <String, Line?>{made.id: made};
    if (made.block) {
      if (here != null && !here.block && here.s.isEmpty && here.t == 'p') set[here.id] = null;
      // There is always a line to go on writing after a picture.
      if (i + 1 >= _lines.length) {
        final next = Line(_newId(), o: between(made.o, null));
        set[next.id] = next;
      }
    }
    _change(set);
    return made.id;
  }

  void replace(Line l, {bool typed = false}) {
    if (line(l.id) != null) _change({l.id: l}, typed: typed);
  }

  /// One place up or down.
  void move(String id, int by) {
    final i = indexOf(id);
    final to = i + by;
    if (i < 0 || to < 0 || to >= _lines.length) return;
    // Above the one before, or below the one after.
    final (a, b) = by < 0 ? (to - 1, to) : (to, to + 1);
    final set = <String, Line?>{};
    final place = _between(
      a < 0 ? '' : _lines[a].o,
      b < _lines.length ? _lines[b].o : null,
      set,
      b,
    );
    _change({...set, id: _lines[i].copyWith(o: place)});
  }

  void removeLine(String id) {
    if (indexOf(id) >= 0) _change({id: null});
  }

  /// Takes what is ticked off out of the note, or out of the list.
  int removeDone() {
    final gone = [
      for (final l in _lines)
        if (l.done) l.id,
    ];
    _change({for (final id in gone) id: null});
    return gone.length;
  }

  // ---- the thing it is ----

  /// The fields of the thing as they should be now.
  Map<String, Object?> fields() {
    final out = <String, Object?>{if (title.trim().isNotEmpty) 'title': title.trimRight()};
    if (_paragraphs) {
      for (final l in _lines) {
        out['p/${l.id}'] = l.toJson();
      }
    } else if (isList) {
      final all = _lines.where((l) => l.s.trim().isNotEmpty).toList();
      final text = all.map((l) => l.s.trim()).join('\n');
      if (text.isNotEmpty) out['text'] = text;
      for (final (i, (field, _)) in tickLines(text).indexed) {
        if (all[i].done) out[field] = true;
      }
    } else {
      final text = _lines.map((l) => l.s).join('\n').trimRight();
      if (text.isNotEmpty) out['text'] = text;
    }
    return out;
  }

  /// What the core does not have yet. It counts as saved from here on; [failed] takes that back.
  Map<String, Object?> takeChanges() {
    if (!_edited) return const {};
    final now = fields();
    final out = {
      for (final k in {...now.keys, ..._known.keys})
        if (!sameJson(now[k], _known[k])) k: now[k],
    };
    for (final MapEntry(key: k, value: v) in out.entries) {
      _before.putIfAbsent(k, () => _known[k]);
      (_sent[k] ??= []).add(v);
      v == null ? _known.remove(k) : _known[k] = v;
    }
    if (out.isNotEmpty && kind != _savedKind) {
      out['kind'] = kind;
      _savedKind = kind;
    }
    return out;
  }

  String _savedKind = 'note';

  /// The changes were not kept, so they are still to be saved.
  void failed(Map<String, Object?> changes) {
    if (changes.containsKey('kind')) _savedKind = '';
    for (final MapEntry(key: k, value: v) in changes.entries) {
      if (k == 'kind' || !sameJson(_known[k], v)) continue;
      final was = _before.remove(k);
      _sent.remove(k);
      was == null ? _known.remove(k) : _known[k] = was;
    }
  }

  static bool _mine(String k) =>
      k == 'title' || k == 'text' || k.startsWith('p/') || k.startsWith('tick/');

  /// Takes in the thing as the core has it now. A line that is being written here stays, and is the later one; all others
  /// become what another device made of them. True when something changed on the page.
  bool take(Thing t) {
    final first = _known.isEmpty && !_edited;
    final theirs = {
      for (final e in t.f.entries)
        if (_mine(e.key) && truthy(e.value)) e.key: e.value,
    };
    if (first || !_edited) {
      if (!first && t.kind == kind && sameJson(theirs, _known)) return false;
      kind = _savedKind = t.kind;
      _known
        ..clear()
        ..addAll(theirs);
      _load(theirs);
      return true;
    }
    final mine = fields();
    final next = {...mine};
    var came = false;
    for (final k in {...theirs.keys, ..._known.keys}) {
      final (r, was) = (theirs[k], _known[k]);
      if (_sent[k] case final sent?) {
        if (sameJson(r, sent.last)) {
          _sent.remove(k);
          _before.remove(k);
        } else if (sameJson(r, _before[k]) || sent.any((x) => sameJson(x, r))) {
          continue; // read before this device's last change was in
        } else {
          _sent.remove(k);
          _before.remove(k);
        }
      }
      if (sameJson(r, was)) continue;
      r == null ? _known.remove(k) : _known[k] = r;
      if (!sameJson(mine[k], was)) continue;
      r == null ? next.remove(k) : next[k] = r;
      came = true;
    }
    if (t.kind == 'note' && kind != 'note') kind = _savedKind = 'note';
    if (came) _load(next);
    return came;
  }

  void _load(Map<String, Object?> f) {
    _title.now = Line(_TitleLine.id, s: str(f['title']));
    final parts = [
      for (final e in f.entries)
        if (e.key.startsWith('p/') && e.value is Map) Line.of(e.key.substring(2), object(e.value)),
    ];
    _paragraphs = parts.isNotEmpty || _paragraphs && _edited;
    if (parts.isNotEmpty) {
      _lines = parts;
      _sort();
      return;
    }
    if (_paragraphs) {
      _lines = [Line(_newId(), o: between(null, null))];
      return;
    }
    final text = str(f['text']);
    final list = isList
        ? tickLines(text)
        : [for (final s in text.isEmpty ? const <String>[] : text.split('\n')) ('', s)];
    final old = _lines;
    // Lines that stay the same at the start and at the end keep their ids, and with them the cursor.
    var (head, tail) = (0, 0);
    while (head < min(old.length, list.length) && old[head].s == list[head].$2) {
      head++;
    }
    while (tail < min(old.length, list.length) - head &&
        old[old.length - 1 - tail].s == list[list.length - 1 - tail].$2) {
      tail++;
    }
    String idOf(int i) {
      if (!_edited) return 't$i';
      if (i < head) return old[i].id;
      if (i >= list.length - tail) return old[old.length - list.length + i].id;
      // One line became another: it is the same one.
      return old.length == list.length ? old[i].id : _newId();
    }

    _lines = [
      for (final (i, (field, s)) in list.indexed)
        Line(
          idOf(i),
          o: placeOf(i),
          t: isList ? 'check' : 'p',
          s: s,
          done: field.isNotEmpty && truthy(f[field]),
        ),
      if (list.isEmpty && !isList) Line(_newId(), o: placeOf(0)),
    ];
  }
}

class _TitleLine {
  static const id = 'title';
  Line now = const Line(id);
}

/// The id of the title among the lines, for [NoteDoc.line] and [NoteDoc.type].
const titleLine = _TitleLine.id;
