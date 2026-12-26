part of '../fake_core.dart';

/// The questions, with answers shaped as `ask_now` in `engine.rs` and `ask_more` in `tools.rs` shape them.
extension _Asks on FakeCore {
  int get _ms => Clock.now().millisecondsSinceEpoch;

  Thing _need(String id) =>
      story.things[id] ?? (throw const AppFailure('not_found', why: 'no thing'));

  Map<String, Object?> _ask(String name, Map<String, Object?> a) {
    String s(String k) => str(a[k]);
    return switch (name) {
      'days' => {'days': _days(whole(a['since']), wholeOr(a['until']) ?? _ms)},
      'collections' => {'collections': _colls(), 'sorted': _sorted()},
      'tags' => {'tags': _tags()},
      'storage' => _storage(),
      'versions' => {'versions': story.versions[_need(s('thing')).id] ?? const <Object?>[]},
      'versioned' => _versioned(),
      'file' => {'path': _path('mountains', s('path').split('/').last)},
      'near' => {
        'port': 41873,
        'words': {'h': '5f2c9b0a7d3e4418'},
      },
      'hear' =>
        now.on('speech') && now.job('speech').ready
            ? {
                'said': [
                  if ((says.length > 1 ? says.removeAt(0) : says.single) case final said
                      when said.isNotEmpty)
                    {'ms': whole(a['from']), 'text': said},
                ],
                'until': whole(a['from']) + 4000,
              }
            : throw const AppFailure('no_model'),
      'compare' => {'lines': _compare(s('a').split('\n'), s('b').split('\n'))},
      'when' => {'when': readWhen(s('text'), momentOr(a['now']) ?? Clock.now())},
      'folder' => _folder(s('thing'), s('at'), wholeOr(a['limit']) ?? 500),
      'where' => _where(_need(s('thing'))),
      'days_left' => {'days': _daysLeft(whole(a['removed']))},
      'free' => {'files': story.couldGo ~/ (9 * mb), 'bytes': story.couldGo},
      'twice' => {'groups': _twice()},
      'key' => now.lock.open ? {'key': '0f' * 32} : throw const AppFailure('locked', why: 'no key'),
      'blocks' => {'blocks': story.blocks[_need(s('thing')).id] ?? const <Object?>[]},
      'sum' => {'answer': readSum(s('text'), object(now.settings['rates']))},
      'state' => now.toJson(),
      'id' => {'id': _id(s('start'))},
      'facts' => {'facts': _facts(s('text'))},
      'code' => {'code': RegExp(r'(?<!\d)\d{4,8}(?!\d)').firstMatch(s('text'))?.group(0)},
      'warranty' => {'ends': _ends(s('bought'), wholeOr(a['months']) ?? 24)},
      'plan' => _plan(),
      'reminders' => {'coming': _coming(), 'todo': _todo(), 'later': _forLater()},
      'old' => _old(),
      'rules' => {
        'rules': [
          for (final e in story.rules.entries)
            if (e.value['removed'] != true) {'id': e.key, ...e.value},
        ],
      },
      'rules_try' => _tryRule(Rule.fromJson(object(a['rule']))),
      'watched' => {'folders': story.watched},
      'may_watch' => _mayWatch(s('path')),
      'plugins' => {'plugins': story.plugins},
      'backup' => {...story.backup, 'running': now.backup?.toJson(), 'copy': story.copy},
      'copy_look' => story.before[s('folder')] ?? const <String, Object?>{},
      'restore_look' => _look(s('folder'), s('password'), s('words')),
      'check_words' => _checkWords(s('words')),
      'bring_look' => {'from': _source(s('path')), 'things': 3, 'left_out': 0},
      'copy' => _copyOf(_need(s('thing')), plain: yes(a['plain'])),
      // The pictures of the story are drawn.
      'to_read' => const {'thing': null},
      'boxes' => {'lines': story.boxes[_need(s('thing')).id] ?? const <Object?>[]},
      'wave' => _wave(_need(s('thing')), wholeOr(a['bars']) ?? 60),
      'languages' => {
        'languages': [
          for (final l in _languages)
            [
              l,
              [
                for (final to in _languages)
                  if (to != l) to,
              ],
            ],
        ],
      },
      'translate' => _translate(s('text'), s('from'), s('to')),
      'may_paste' => {'may': true},
      'fits' => {
        'things': [
          for (final t in _things(const Query(), null, 1 << 20).things)
            if (t.f['fits'] == s('collection') && t.f['in/${s('collection')}'] != true) t.toJson(),
        ],
      },
      'suits' => {'collection': _suits(_need(s('thing')))},
      'edit_picture' => _edited(a),
      'picture_size' => {'w': 800, 'h': 1200},
      'pdf' => _pdf(a),
      'paper' => {
        // The corners of the receipt on its table, from the top left on.
        'corners': [
          [.27, .09],
          [.79, .11],
          [.73, .89],
          [.21, .87],
        ],
        'w': 800,
        'h': 1200,
      },
      'scan_page' => {'path': _path('receipt', 'jpg'), 'size': 640 * kb, 'w': 800, 'h': 1200},
      'scan_pdf' => {
        'path': _path('scan', 'pdf'),
        'size': listOf(a['pages'], str).length * 420 * kb,
        'pages': listOf(a['pages'], str).length,
      },
      _ => throw const AppFailure('not_supported', why: 'question'),
    };
  }

  /// A file that a tool just made. `Pictures.at` draws what is behind it.
  String _path(String scene, String ext) => 'fake:///$scene.made/${_random.nextInt(1 << 30)}.$ext';

  Map<String, int> _days(int since, int until) {
    final out = <String, int>{};
    for (final t in story.living) {
      final at = t.at.millisecondsSinceEpoch;
      if (at < since || at >= until) continue;
      final day = '${t.at.year}-${_two(t.at.month)}-${_two(t.at.day)}';
      out.update(day, (n) => n + 1, ifAbsent: () => 1);
    }
    return out;
  }

  List<Map<String, Object?>> _colls() => [
    for (final MapEntry(key: id, value: c) in story.collections.entries)
      if (c['removed'] != true)
        () {
          final all = _things(Query(collection: id), null, 1 << 20).things;
          final shown = [
            ...all.where((t) => t.files.isNotEmpty),
            ...all.where((t) => t.files.isEmpty),
          ];
          return {
            'id': id,
            'count': all.length,
            'newest': [for (final t in shown.take(3)) t.id],
            'kinds': {
              for (final k in {for (final t in all) t.kind})
                k: all.where((t) => t.kind == k).length,
            },
            'bytes': all.fold<int>(0, (n, t) => n + t.size),
            ...c,
          };
        }(),
  ]..sort((a, b) => real(a['order']).compareTo(real(b['order'])));

  Map<String, Object?> _sorted() {
    int facts(String f) => story.living.where((t) => t.facts.any((x) => x.f == f)).length;
    return {
      'receipts': facts('total'),
      'tickets': facts('seat'),
      'codes': facts('code'),
      'places': story.living.where((t) => t.kind == 'place').length,
    };
  }

  Map<String, int> _tags() {
    final out = <String, int>{};
    for (final tag in story.living.expand((t) => t.tags)) {
      out.update(tag, (n) => n + 1, ifAbsent: () => 1);
    }
    return out;
  }

  Map<String, Object?> _storage() {
    final used = story.space.values.fold<int>(0, (n, x) => n + x.$2);
    final server = now.all.where((d) => d.home).firstOrNull;
    return {
      'used': used,
      'files': used - 48 * mb,
      'chat': 48 * mb,
      'could_go': story.couldGo,
      'twice': _twice().fold<int>(0, (n, g) => n + g.length - 1),
      'kinds': {
        for (final MapEntry(key: k, value: (n, bytes)) in story.space.entries)
          k: {'n': n, 'bytes': bytes},
      },
      'disk_free': story.diskFree,
      'keep': now.me.keep.toJson(),
      // All of the chat, wherever it is. "2.1 TB in your chat", "841 files, 1.9 TB".
      'all': server?.bytes ?? used,
      'all_kinds': {
        if (server != null) ...{'file': 1.9 * tb ~/ 1, 'reel': 120 * gb, 'photo': 52 * gb},
      },
    };
  }

  /// Which things have older versions, how many, and when the last one was made.
  Map<String, Object?> _versioned() => {
    'things': [
      for (final MapEntry(key: id, value: v) in story.versions.entries)
        {'thing': id, 'count': v.length, 'last': v.firstOrNull?['at']},
    ],
  };

  /// `=` in both, `-` only in the first, `+` only in the second.
  List<List<String>> _compare(List<String> a, List<String> b) {
    final same = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        same[i][j] = a[i] == b[j] ? same[i + 1][j + 1] + 1 : max(same[i + 1][j], same[i][j + 1]);
      }
    }
    final out = <List<String>>[];
    var (i, j) = (0, 0);
    while (i < a.length || j < b.length) {
      if (i < a.length && j < b.length && a[i] == b[j]) {
        out.add(['=', a[i++]]);
        j++;
      } else if (j == b.length || (i < a.length && same[i + 1][j] >= same[i][j + 1])) {
        out.add(['-', a[i++]]);
      } else {
        out.add(['+', b[j++]]);
      }
    }
    return out;
  }

  Map<String, Object?> _folder(String id, String at, int limit) {
    final files = story.folders[id];
    if (_need(id).main?.tree != true || files == null) throw const AppFailure('not_found');
    final start = at.isEmpty ? '' : '$at/';
    final (folders, own) = (<String, Map<String, Object?>>{}, <Map<String, Object?>>[]);
    for (final MapEntry(key: path, value: (size, here)) in files.entries) {
      if (!path.startsWith(start)) continue;
      final rest = path.substring(start.length);
      final cut = rest.indexOf('/');
      if (cut < 0) {
        own.add({
          'name': rest,
          'size': size,
          'root': rest.startsWith('Still') || rest.endsWith('png') ? 'mountains.f' : 'studio.f',
          'path': path,
          'here': here,
        });
      } else {
        final f = folders.putIfAbsent(
          rest.substring(0, cut),
          () => {'name': rest.substring(0, cut), 'size': 0, 'files': 0},
        );
        f['size'] = whole(f['size']) + size;
        f['files'] = whole(f['files']) + 1;
      }
    }
    // Folders first, as the core gives them. The picture has them last.
    final list = [...folders.values, ...own];
    return {
      'here': true,
      'list': list.take(limit).toList(),
      'count': list.length,
      'files': files.length,
      'size': files.values.fold<int>(0, (n, x) => n + x.$1),
      'skipped': 0,
    };
  }

  Map<String, Object?> _where(Thing t) {
    final size = t.size;
    return {
      'devices': [
        for (final d in now.all)
          {
            'device': d.id,
            'part': _part(t.id, d.id),
            'on': t.files.isEmpty
                ? null
                : {
                    'files': t.id == 'studio' && _part(t.id, d.id) < .01 && _part(t.id, d.id) > 0
                        ? 3
                        : (_part(t.id, d.id) * max(1, t.main?.count ?? t.mains.length)).floor(),
                    'bytes': (_part(t.id, d.id) * size).round(),
                    'all': _part(t.id, d.id) >= 1,
                  },
            'original': t.by == d.id,
          },
      ],
      'stays': t.id == 'studio',
      'problem': null,
      'size': size,
    };
  }

  int _daysLeft(int removed) {
    const day = 86400000;
    return max(0, ((removed + 30 * day - _ms) / day).ceil());
  }

  List<List<String>> _twice() {
    final roots = <String, List<String>>{};
    for (final t in story.living.toList()..sort((a, b) => a.at.compareTo(b.at))) {
      for (final f in t.mains) {
        roots.putIfAbsent(f.root, () => []).add(t.id);
      }
    }
    return [
      for (final ids in roots.values)
        if (ids.length > 1) ids,
    ];
  }

  String? _id(String start) {
    final all = story.things.keys.where((id) => id.startsWith(start)).take(2).toList();
    return all.contains(start) ? start : (all.length == 1 ? all.first : null);
  }

  List<Map<String, Object?>> _facts(String text) {
    Map<String, Object?>? one(String f, String pattern, [String Function(RegExpMatch)? say]) {
      final m = RegExp(pattern, caseSensitive: false).firstMatch(text);
      return m == null ? null : {'f': f, 'v': say == null ? m.group(1) : say(m)};
    }

    return [
      ?one(
        'date',
        '(\\d{1,2}) (${months.join('|')}) (\\d{4})',
        (m) =>
            '${m.group(3)}-${_two(months.indexOf(m.group(2)!.toLowerCase()) + 1)}-'
            '${_two(int.parse(m.group(1)!))}',
      ),
      ?one('total', r'total\s+(\d+[.,]\d\d)', (m) => m.group(1)!.replaceAll(',', '.')),
      ?one('warranty', r'(\d+) years? warranty', (m) => '${int.parse(m.group(1)!) * 12}'),
      ?one('seat', r'seat (\w+)'),
    ];
  }

  String _two(int n) => '$n'.padLeft(2, '0');

  String? _ends(String bought, int months) {
    final d = DateTime.tryParse(bought);
    if (d == null) return null;
    final last = DateTime(d.year, d.month + months + 1, 0);
    return '${last.year}-${_two(last.month)}-${_two(min(d.day, last.day))}';
  }

  // ---- remember ----

  /// When a reminder is due next; null when it has no time or is over.
  int? _due(Thing t) {
    final r = t.remind;
    if (r == null) return null;
    final later = wholeOr(t.f['remind_later']);
    if (later != null) return later;
    final at = r.at;
    if (at == null) return null;
    if (r.every == null) return t.yes('remind_done') ? null : at.millisecondsSinceEpoch;
    final after = max(_ms, whole(t.f['remind_done']));
    var next = at;
    for (var n = 1; next.millisecondsSinceEpoch <= after; n++) {
      next = switch (r.every) {
        'week' => DateTime(at.year, at.month, at.day + 7 * n, at.hour, at.minute),
        // The 31st is the last day of a shorter month, as in the core.
        'month' || 'year' => () {
          final last = DateTime(at.year, at.month + (r.every == 'year' ? 12 * n : n) + 1, 0);
          return DateTime(last.year, last.month, min(at.day, last.day), at.hour, at.minute);
        }(),
        _ => DateTime(at.year, at.month, at.day + n, at.hour, at.minute),
      };
      if (r.every == 'weekdays' && next.weekday > 5) continue;
    }
    return next.millisecondsSinceEpoch;
  }

  String _called(Thing t) => t.remind?.text.trim().isNotEmpty == true ? t.remind!.text : t.name;

  List<Map<String, Object?>> _coming() {
    final out = <Map<String, Object?>>[];
    final day = DateTime(Clock.now().year, Clock.now().month, Clock.now().day);
    for (final t in story.living) {
      final r = t.remind;
      if (r != null) {
        if (r.at == null && r.place == null && r.on == null) continue;
        if (t.yes('remind_done') && r.every == null) continue;
        out.add({
          'thing': _dress(t).toJson(),
          'title': _called(t),
          'at': _due(t),
          'place': r.place?.toJson(),
          'on': r.on,
          'every': r.every,
          'why': 'remind',
        });
      } else if (t.fact('seat') != null || t.fact('train') != null) {
        final at = DateTime.tryParse(t.fact('date') ?? '');
        if (at == null || at.isBefore(day)) continue;
        out.add({
          'thing': _dress(t).toJson(),
          'title': t.name,
          'at': at.millisecondsSinceEpoch,
          'place': null,
          'on': null,
          'every': null,
          'why': 'found',
          'seat': t.fact('seat'),
        });
      }
    }
    // What has no time stands before the far future, as on the picture.
    final soon = Clock.now().add(const Duration(days: 60)).millisecondsSinceEpoch;
    int at(Map<String, Object?> x) => wholeOr(x['at']) ?? soon;
    return out..sort((a, b) => at(a).compareTo(at(b)));
  }

  /// Reminders without a time, and the lines of lists that are marked `todo`.
  List<Map<String, Object?>> _todo() {
    final out = [
      for (final t in story.living) ...[
        if (t.remind case final r? when r.at == null && r.place == null && r.on == null)
          {
            'thing': t.id,
            'line': null,
            'text': _called(t),
            'done': t.yes('remind_done'),
            'at': t.at.millisecondsSinceEpoch,
          },
        if (t.kind == 'list' && t.yes('todo'))
          for (final (field, line) in tickLines(t.words))
            {
              'thing': t.id,
              'line': field,
              'text': line,
              'done': t.yes(field),
              'at': t.at.millisecondsSinceEpoch,
              'list': t.name,
            },
      ],
    ];
    int rank(Map<String, Object?> x) => (x['line'] == null ? 0 : 2) + (x['done'] == true ? 0 : 1);
    return out..sort((a, b) {
      final n = rank(a) - rank(b);
      return n != 0 ? n : whole(b['at']).compareTo(whole(a['at']));
    });
  }

  List<Map<String, Object?>> _forLater() => [
    for (final t in story.living)
      if (_later(t)) {'thing': t.id, 'opens': whole(t.f['opens'])},
  ];

  Map<String, Object?> _plan() {
    final coming = _coming();
    return {
      'rings': [
        for (final c in coming)
          if (c['at'] != null && c['why'] == 'remind')
            {
              'thing': object(c['thing'])['id'],
              'at': c['at'],
              'ring': c['at'],
              'title': c['title'],
              'every': c['every'],
              'kind': object(c['thing'])['kind'],
              'text': '',
            },
      ],
      'places': [
        for (final c in coming)
          if (c['place'] != null)
            {'thing': object(c['thing'])['id'], 'place': c['place'], 'title': c['title']},
      ],
      'on': [
        for (final c in coming)
          if (c['on'] == me) {'thing': object(c['thing'])['id'], 'title': c['title']},
      ],
    };
  }

  /// One old thing for today: from this day in another year, or one that nobody ever opened.
  Map<String, Object?> _old() {
    final today = Clock.now();
    final all = [
      for (final t in story.living)
        if (!t.yes('quiet') && !_later(t)) t,
    ]..sort((a, b) => b.at.compareTo(a.at));
    final same = all
        .where((t) => t.at.year < today.year && t.at.month == today.month && t.at.day == today.day)
        .firstOrNull;
    final month = today.subtract(const Duration(days: 30));
    final pick =
        same ??
        all
            .where(
              (t) =>
                  t.at.isBefore(month) &&
                  !t.yes('opened') &&
                  const {'reel', 'link', 'video', 'note'}.contains(t.kind),
            )
            .firstOrNull;
    if (pick == null) return {'thing': null};
    return {
      'thing': _dress(pick).toJson(),
      'why': same != null ? 'day' : 'never',
      'years': today.year - pick.at.year,
    };
  }

  // ---- rules, folders, backup ----

  Map<String, Object?> _tryRule(Rule r) {
    final all = _things(const Query(), null, 50).things;
    return {
      'things': [
        for (final t in all)
          if (_waitsFor(r, story.things[t.id]!))
            {'thing': t.id, 'name': t.name, 'kind': t.kind, 'at': t.at.millisecondsSinceEpoch},
      ],
      'of': all.length,
    };
  }

  bool _waitsFor(Rule r, Thing t) =>
      r.when.isNotEmpty &&
      r.when.entries.every(
        (e) => switch (e.key) {
          'kind' => e.value is List ? (e.value! as List).contains(t.kind) : e.value == t.kind,
          'ext' => t.main?.ext == e.value,
          'device' => t.by == e.value,
          'name' =>
            str(e.value).trim().isNotEmpty &&
                t.name.toLowerCase().contains(str(e.value).trim().toLowerCase()),
          'larger' => t.size > whole(e.value),
          'collection' => t.collections.contains(e.value),
          'site' => t.link?.host == e.value,
          'fact' => t.facts.any((x) => x.f == e.value),
          'shot' => t.kind == 'photo' && (t.main?.name ?? '').toLowerCase().contains('screenshot'),
          _ => false,
        },
      );

  Map<String, Object?> _mayWatch(String path) => path.contains('yfme')
      ? throw const AppFailure('refused', why: 'inside yfme')
      : const {'ok': true};

  Map<String, Object?> _look(String folder, String password, String words) {
    if (story.before[folder] case final a?) {
      return {'bytes': 0, 'files': 0, 'away': 0, 'free': 3 * tb, ...a};
    }
    _openBackup(password, words);
    return {
      'at': DateTime(2026, 4, 1, 23, 10).millisecondsSinceEpoch,
      'things': 4218,
      'bytes': 2.1 * tb ~/ 1,
      'files': 9310,
      'device': 'Desk PC',
      'away': 0,
      'free': 3 * tb,
    };
  }

  void _openBackup(String password, String words) {
    final good = words.trim().isEmpty
        ? password == backupPassword
        : _checkWords(words)['ok'] == true;
    if (!good) throw const AppFailure('wrong_password');
  }

  Map<String, Object?> _checkWords(String words) {
    final right = recoveryWords.split(' ');
    final all = words.toLowerCase().split(RegExp(r'\s+'))..removeWhere((w) => w.isEmpty);
    return {
      'bad': [
        for (final (i, w) in all.indexed)
          if (!right.contains(w)) i,
      ],
      'ok': all.join(' ') == recoveryWords,
    };
  }

  String _source(String path) {
    final p = path.toLowerCase();
    return p.contains('whatsapp')
        ? 'whatsapp'
        : p.contains('telegram') || p.endsWith('result.json')
        ? 'telegram'
        : p.endsWith('.html')
        ? 'bookmarks'
        : 'folder';
  }

  // ---- one thing ----

  Map<String, Object?> _copyOf(Thing t, {required bool plain}) {
    if (_part(t.id, me) < 1) throw const AppFailure('not_found');
    if (_says(t) case final said?) return {'text': said};
    final text = [
      t.words,
      _paragraphs(t).join('\n'),
      t.link?.url ?? '',
      if (t.files.isEmpty) t.title,
    ].firstWhere((x) => x.isNotEmpty, orElse: () => '');
    final main = t.main;
    if (t.kind == 'clip' ? main == null : main == null || t.kind == 'link') {
      return {if (text.isNotEmpty) 'text': text};
    }
    String path(FileRef f) => '${file(f.root, f.name)}';
    return main.mime.startsWith('image/') && t.mains.length == 1
        ? {'picture': path(main)}
        : {
            'files': [for (final f in t.mains) path(f)],
          };
  }

  /// What a place and a Wi-Fi say to somebody who has no yfme. The same as `clip/say.rs`.
  String? _says(Thing t) {
    if (t.kind == 'place') {
      final at = t.place;
      return [
        if (t.title.trim().isNotEmpty)
          t.title.trim()
        else if (at?.name.isNotEmpty ?? false)
          at!.name,
        if (t.words.trim().isNotEmpty) t.words.trim(),
        if (at != null && (at.lat != 0 || at.lon != 0))
          'https://www.google.com/maps/search/?api=1&query=${at.lat},${at.lon}',
      ].join('\n');
    }
    final wifi = t.kind == 'code'
        ? RegExp(r'^WIFI:.*?S:((?:\\.|[^;])*);(?:.*?P:((?:\\.|[^;])*);)?').firstMatch(t.words)
        : null;
    if (wifi == null) return null;
    String plain(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
    return [
      'Wi-Fi: ${plain(wifi[1]!)}',
      if (wifi[2] != null) 'Password: ${plain(wifi[2]!)}',
    ].join('\n');
  }

  /// Bars that look like a voice, the same each time for the same thing.
  Map<String, Object?> _wave(Thing t, int bars) {
    final r = Random(t.id.length * 31 + t.id.codeUnitAt(0));
    return {
      'bars': [for (var i = 0; i < bars; i++) .18 + .82 * r.nextDouble() * r.nextDouble()],
      'ms': t.main?.ms ?? 0,
    };
  }

  Map<String, Object?> _translate(String text, String from, String to) {
    final source = from.isEmpty ? 'en' : from;
    if (source == to || !_languages.contains(source) || !_languages.contains(to)) {
      throw const AppFailure('not_supported', why: 'language');
    }
    final model = 'translate:$source-$to';
    if (!now.job(model).ready || !now.jobs.containsKey(model)) {
      return {
        'from': source,
        'needs': [model],
        'size': 104 * mb,
      };
    }
    // The story knows one sentence in German; anything else stays as it is.
    return {'from': source, 'text': to == 'de' ? _german[text] ?? text : text};
  }

  String? _suits(Thing t) {
    if (!now.on('meaning')) return null;
    final cooks = t.facts.any((f) => f.f == 'ingredient');
    return cooks && story.collections['recipes']?['auto'] == true ? 'recipes' : null;
  }

  Map<String, Object?> _edited(Map<String, Object?> a) {
    final given = str(a['path']);
    final (String root, int size) = given.startsWith('fake:')
        ? (Uri.parse(given).pathSegments.first, 3 * mb)
        : () {
            final t = _need(str(a['thing']));
            final f = t.mains.elementAtOrNull(whole(a['file']));
            if (f == null || _part(t.id, me) < 1) throw const AppFailure('not_found');
            return (f.root, f.size);
          }();
    var (w, h) = (1200, 1800);
    for (final s in listOf(a['steps'], object)) {
      switch (s['do']) {
        case 'turn' when whole(s['quarters']).isOdd:
          (w, h) = (h, w);
        case 'crop':
          w = (w * (realOr(s['w']) ?? 1)).round();
          h = (h * (realOr(s['h']) ?? 1)).round();
        case 'size' when whole(s['most']) > 0 && whole(s['most']) < max(w, h):
          final most = whole(s['most']);
          (w, h) = (w * most ~/ max(w, h), h * most ~/ max(w, h));
      }
    }
    final type = str(a['type']);
    final part = w * h / (1200 * 1800) * (wholeOr(a['quality']) ?? 88) / 88;
    return {
      'path': _path(root.split('.').first, type.isEmpty || type == 'jpeg' ? 'jpg' : type),
      'size': (size * part).round(),
      'w': w,
      'h': h,
    };
  }

  Map<String, Object?> _pdf(Map<String, Object?> a) {
    final from = [
      for (final id in listOf(a['things'], str)) ..._need(id).mains.map((f) => f.count ?? 1),
      for (final _ in listOf(a['paths'], str)) 1,
    ];
    if (from.isEmpty) throw const AppFailure('not_found');
    final pages = switch (a['do']) {
      'count' => null,
      'order' => listOf(a['pages'], whole).length,
      'join' || 'from_pictures' => from.fold(0, (n, x) => n + x),
      'stamp' => from.first,
      _ => throw const AppFailure('not_supported', why: 'question'),
    };
    return pages == null
        ? {'pages': from.first}
        : {'path': _path('pdf', 'pdf'), 'size': pages * 150 * kb, 'pages': pages};
  }
}

/// The password of the backup in the story.
const backupPassword = 'blue disk';

const _languages = ['ar', 'de', 'en', 'es', 'fr', 'it', 'ja', 'pt', 'ru', 'zh'];

const _german = {
  'Save this for a lazy Sunday. One pot, no draining, 15 minutes. Full recipe below.':
      'Heb dir das für einen faulen Sonntag auf. Ein Topf, kein Abgießen, 15 Minuten. '
      'Das ganze Rezept steht unten.',
};
