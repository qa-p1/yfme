import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/core_api.dart';

/// A part of a line's text, from [a] up to [b], that is bold or, with [url], a link.
@immutable
class Span {
  const Span(this.a, this.b, [this.url]);
  final int a;
  final int b;
  final String? url;

  @override
  bool operator ==(Object other) =>
      other is Span && other.a == a && other.b == b && other.url == url;
  @override
  int get hashCode => Object.hash(a, b, url);
  @override
  String toString() => '$a-$b${url == null ? '' : ' $url'}';
}

/// One paragraph of a note: the field `p/<id>` of its thing, with its place `o`, its kind `t` and its words `s`.
@immutable
class Line {
  const Line(
    this.id, {
    this.o = '',
    this.t = 'p',
    this.s = '',
    this.done = false,
    this.bold = const [],
    this.links = const [],
    this.rows = const [],
    this.file,
    this.more = const {},
  });

  factory Line.of(String id, Map<String, Object?> j) {
    final s = str(j['s']);
    return Line(
      id,
      o: str(j['o']),
      t: str(j['t']).isEmpty ? 'p' : str(j['t']),
      s: s,
      done: yes(j['done']),
      bold: _spans(j['b'], s.length),
      links: _spans(j['l'], s.length, link: true),
      rows: listOf(j['rows'], (r) => listOf(r, str)),
      file: j['file'] is Map ? object(j['file']) : null,
      more: {
        for (final e in j.entries)
          if (!_known.contains(e.key)) e.key: e.value,
      },
    );
  }

  static const _known = {'o', 't', 's', 'done', 'b', 'l', 'rows', 'file'};

  final String id;

  /// Lines stand in the order of this, and of their ids where two are the same.
  final String o;

  /// `p h check bullet num quote code img file draw table`.
  final String t;
  final String s;
  final bool done;
  final List<Span> bold;
  final List<Span> links;
  final List<List<String>> rows;
  final Map<String, Object?>? file;

  /// What a newer yfme wrote and this one does not know.
  final Map<String, Object?> more;

  /// A picture, a file, a drawing or a table: nothing to write in.
  bool get block => const {'img', 'file', 'draw', 'table'}.contains(t);
  FileRef? get ref => file == null ? null : FileRef.fromJson(file!);

  Map<String, Object?> toJson() => {
    ...more,
    'o': o,
    't': t,
    's': s,
    if (t == 'check' || done) 'done': done,
    if (bold.isNotEmpty)
      'b': [
        for (final x in bold) [x.a, x.b],
      ],
    if (links.isNotEmpty)
      'l': [
        for (final x in links) [x.a, x.b, x.url],
      ],
    if (rows.isNotEmpty) 'rows': rows,
    'file': ?file,
  };

  Line copyWith({
    String? o,
    String? t,
    String? s,
    bool? done,
    List<Span>? bold,
    List<Span>? links,
    List<List<String>>? rows,
    Map<String, Object?>? file,
  }) => Line(
    id,
    o: o ?? this.o,
    t: t ?? this.t,
    s: s ?? this.s,
    done: done ?? this.done,
    bold: bold ?? this.bold,
    links: links ?? this.links,
    rows: rows ?? this.rows,
    file: file ?? this.file,
    more: more,
  );

  Line withMore(Map<String, Object?> add) => Line(
    id,
    o: o,
    t: t,
    s: s,
    done: done,
    bold: bold,
    links: links,
    rows: rows,
    file: file,
    more: {...more, ...add},
  );

  /// With other words. The spans move with the letters they stand on. What was typed right after a bold letter is bold
  /// too, unless [asBold] says something else.
  Line withText(String text, {bool? asBold}) {
    if (text == s) return this;
    final (at, gone, came) = change(s, text);
    var b = _moved(bold, at, gone, came, grow: true);
    if (asBold != null && came > 0) {
      b = asBold ? addSpan(b, Span(at, at + came)) : cutSpan(b, at, at + came);
    }
    return copyWith(s: text, bold: b, links: _moved(links, at, gone, came, grow: false));
  }

  /// The letters from [a] to [b], with their spans.
  Line part(String newId, int a, int b) => Line(
    newId,
    o: o,
    t: t,
    s: s.substring(a, b),
    done: done,
    bold: _within(bold, a, b),
    links: _within(links, a, b),
    more: more,
  );

  @override
  bool operator ==(Object other) =>
      other is Line && other.id == id && sameJson(other.toJson(), toJson());
  @override
  int get hashCode => Object.hash(id, jsonHash(toJson()));
}

List<Span> _spans(Object? v, int length, {bool link = false}) => [
  for (final x in listOf(v, (x) => x is List ? x : const <Object?>[]))
    if (x.length >= (link ? 3 : 2))
      if (Span(whole(x[0]).clamp(0, length), whole(x[1]).clamp(0, length), link ? str(x[2]) : null)
          case final Span s when s.a < s.b)
        s,
];

/// Where two texts differ: from which letter on, how many are gone and how many came.
(int at, int gone, int came) change(String a, String b) {
  var at = 0;
  final most = min(a.length, b.length);
  while (at < most && a.codeUnitAt(at) == b.codeUnitAt(at)) {
    at++;
  }
  var end = 0;
  while (end < most - at && a.codeUnitAt(a.length - 1 - end) == b.codeUnitAt(b.length - 1 - end)) {
    end++;
  }
  return (at, a.length - at - end, b.length - at - end);
}

/// Where a cursor at [i] in [a] belongs in [b].
int moved(String a, String b, int i) {
  final (at, gone, came) = change(a, b);
  if (i <= at) return i;
  return i >= at + gone ? i - gone + came : at + min(i - at, came);
}

List<Span> _moved(List<Span> all, int at, int gone, int came, {required bool grow}) {
  int go(int x, {required bool end}) {
    if (x < at || x == at && (!end || !grow || gone > 0 && came == 0)) return x;
    if (x >= at + gone) return x - gone + came;
    return end ? at + (grow ? came : 0) : at + came;
  }

  return [
    for (final x in all)
      if (Span(
            // Letters put before the first bold one are not bold.
            x.a == at && gone == 0 ? x.a + came : go(x.a, end: false),
            go(x.b, end: true),
            x.url,
          )
          case final Span s when s.a < s.b)
        s,
  ];
}

List<Span> _within(List<Span> all, int a, int b) => [
  for (final x in all)
    if (x.b > a && x.a < b) Span(max(x.a, a) - a, min(x.b, b) - a, x.url),
];

/// Spans further to the right by [by], as when a line is put behind another one.
List<Span> shifted(List<Span> all, int by) => [
  for (final x in all) Span(x.a + by, x.b + by, x.url),
];

/// [all] and [x], with what touches made one.
List<Span> addSpan(List<Span> all, Span x) {
  final out = <Span>[];
  for (final s in [...all, x]..sort((p, q) => p.a - q.a)) {
    final last = out.lastOrNull;
    if (last != null && s.a <= last.b && s.url == last.url) {
      out.last = Span(last.a, max(last.b, s.b), s.url);
    } else {
      out.add(s);
    }
  }
  return out;
}

/// [all] without what lies from [a] to [b].
List<Span> cutSpan(List<Span> all, int a, int b) => [
  for (final x in all) ...[
    if (x.a < min(x.b, a)) Span(x.a, min(x.b, a), x.url),
    if (max(x.a, b) < x.b) Span(max(x.a, b), x.b, x.url),
  ],
];

const _digits = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

/// A place between two others. Null is before all, or after all. [b] has to be after [a].
String between(String? a, String? b) {
  final out = StringBuffer();
  var (low, high) = (a ?? '', b);
  for (var i = 0; ; i++) {
    final x = i < low.length ? max(0, _digits.indexOf(low[i])) : 0;
    final y = high == null || i >= high.length ? _digits.length : _digits.indexOf(high[i]);
    if (y < 0 || y - x > 1) {
      out.write(_digits[(x + (y < 0 ? _digits.length : y)) ~/ 2]);
      return '$out';
    }
    out.write(_digits[x]);
    // Below the other one from here on, so nothing above limits it any more.
    if (x < y) high = null;
  }
}

/// The place of the line [i] of a plain text. Two devices that turn the same text into lines get the same ones.
String placeOf(int i) => '${i + 1}'.padLeft(5, '0');
