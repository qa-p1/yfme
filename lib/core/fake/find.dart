part of '../fake_core.dart';

/// Where a word counts most, and how the hits stand below each other: said, read in a picture, written, on a page.
int _weight(Thing t, String field) => switch (field) {
  'said' => 5,
  'read' when t.kind != 'link' => 4,
  'text' || 'note' || 'title' => 3,
  _ => 2,
};

/// What means the same without saying it, for the words of the story's searches.
const _alike = {
  'meaning': [
    ({'tomato', 'pasta', 'sauce', 'cook'}, ['sunday', 'pasta']),
  ],
  'picture': [
    ({'lifting', 'weights', 'gym', 'workout', 'barbell'}, ['lifting', 'lifting2', 'lifting3']),
  ],
  'maybe': [
    ({'lifting', 'weights', 'gym', 'workout', 'barbell'}, ['shoe', 'sunrise']),
  ],
};

extension _Find on FakeCore {
  Found _find(String text, Query q, int limit) {
    final (understood, rest) = understand(
      text,
      q,
      Clock.now(),
      devices: {for (final d in now.all) d.id: d.name},
      collections: {
        for (final c in story.collections.entries)
          if (c.value['removed'] != true) c.key: str(c.value['name']),
      },
    );
    final words = [for (final (_, w) in wordsIn(rest)) w];
    if (words.isEmpty) {
      final all = text.trim().isEmpty ? const <Thing>[] : _things(understood, null, limit).things;
      return Found(
        words: [for (final t in all) Hit(thing: t)],
        understood: understood,
        text: rest,
        ms: 12,
      );
    }
    final hits = <(int, Hit)>[
      for (final t in story.things.values)
        if (_fits(t, understood) && !_later(t)) ?_hit(t, words),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : b.$2.thing.at.compareTo(a.$2.thing.at));
    final seen = {for (final h in hits) h.$2.thing.id};
    return Found(
      words: [for (final (_, h) in hits.take(limit)) h],
      meaning: [
        for (final MapEntry(key: field, value: sets) in _alike.entries)
          if (now.on(field == 'maybe' ? 'picture' : field))
            for (final (about, ids) in sets)
              if (words.any(about.contains))
                for (final id in ids)
                  if (story.things[id] case final t? when _fits(t, understood) && seen.add(id))
                    Hit(thing: _dress(t, short: true), field: field),
      ],
      understood: understood,
      text: rest,
      ms: 40,
    );
  }

  /// The best place where every word of the search begins a word of the thing.
  (int, Hit)? _hit(Thing t, List<String> words) {
    final places = <(String, String, int?)>[
      for (final s in t.said) ('said', s.text, s.ms),
      for (final line in t.text('read').split('\n')) ('read', line, null),
      ('text', t.kind == 'list' ? _oneLine(t.words) : t.words, null),
      for (final p in _paragraphs(t)) ('text', p, null),
      ('note', t.note, null),
      ('title', t.title.isEmpty ? t.name : t.title, null),
      ('caption', t.link?.caption ?? '', null),
    ];
    final left = {...words};
    (int, Hit)? best;
    for (final (field, text, at) in places) {
      final here = <(int, int)>[
        for (final (start, w) in wordsIn(text))
          for (final x in words)
            if (w.startsWith(x)) (start, x.length),
      ];
      if (here.isEmpty) continue;
      for (final (_, w) in wordsIn(text)) {
        left.removeWhere(w.startsWith);
      }
      final weight = _weight(t, field);
      if (best != null && best.$1 >= weight) continue;
      final (start, length) = here.first;
      final from = text.lastIndexOf(' ', max(0, start - 40));
      final (a, b) = (start > 40 ? from + 1 : 0, start + length);
      best = (
        weight,
        Hit(
          thing: _dress(t, short: true),
          field: field,
          before: '${a > 0 ? '…' : ''}${text.substring(a, start)}',
          match: text.substring(start, b),
          after: text.length > b + 80 ? '${text.substring(b, b + 80)}…' : text.substring(b),
          ms: at,
        ),
      );
    }
    return left.isEmpty ? best : null;
  }

  String _oneLine(String list) {
    final lines = [for (final (_, l) in tickLines(list)) l];
    return [for (final (i, l) in lines.indexed) i == 0 ? l : l[0].toLowerCase() + l.substring(1)]
        .join(', ');
  }

  /// A note for later says nothing before its day.
  bool _later(Thing t) => whole(t.f['opens']) > Clock.now().millisecondsSinceEpoch;
}

/// The paragraphs of a note in their order, as text.
Iterable<String> _paragraphs(Thing t) =>
    ([
      for (final e in t.f.entries)
        if (e.key.startsWith('p/') && e.value is Map) object(e.value),
    ]..sort((a, b) => str(a['o']).compareTo(str(b['o'])))).map(
      (p) => switch (p['t']) {
        'check' => '- [${p['done'] == true ? 'x' : ' '}] ${p['s']}',
        'h' => '# ${p['s']}',
        'img' || 'file' || 'draw' => '[${object(p['file'])['name']}]',
        _ => str(p['s']),
      },
    );
