part of '../fake_core.dart';

const _nothing = <String, Object?>{};

/// What was read, seen and heard in a file. `OF_THE_FILE` in `versions.rs`.
const _ofTheFile = <String, Object?>{
  'job/words': null,
  'job/speech': null,
  'job/picture': null,
  'boxes': null,
  'read': null,
  'said': null,
  'vec/picture': null,
};

/// Commands, as `run` and `do_now` in `engine.rs` do them.
extension _Runs on FakeCore {
  Map<String, Object?> _run(Command c) {
    switch (c) {
      case SetField(:final thing, :final field, :final value):
        _put(thing, {field: value});
      case SetFields(:final thing, :final fields):
        _put(thing, fields);
      case Remove(:final ids):
        _mark(ids, 'removed', _ms);
      case BringBack(:final ids):
        _mark(ids, 'removed', null);
      case EmptyRemoved():
        final gone = [
          for (final t in story.things.values)
            if (t.yes('removed')) t.id,
        ];
        gone.forEach(story.things.remove);
        _tell(ids: gone);
      case Hide(:final ids):
        if (!now.lock.open) throw const AppFailure('locked');
        _mark(ids, 'hidden', _ms);
      case Show(:final ids):
        if (!now.lock.open) throw const AppFailure('locked');
        _mark(ids, 'hidden', null);
      case Get(:final thing, :final path):
        _get(_need(thing), path);
      case LetGo(:final thing):
        return _letGo(_need(thing));
      case FreeUp():
        return _freeUp();

      case PauseMove(id: null, :final paused):
        _tell(
          state: now.copyWith(
            paused: paused,
            transfers: [
              for (final t in now.transfers)
                switch (t.state) {
                  TransferState.moving when paused => t.copyWith(state: TransferState.paused),
                  TransferState.paused when !paused => t.copyWith(state: TransferState.moving),
                  _ => t,
                },
            ],
          ),
        );
      case PauseMove(:final id?, :final paused):
        _move(id, (t) => t.copyWith(state: paused ? TransferState.paused : TransferState.moving));
      case RetryMove(:final id) || SendAnyway(:final id):
        _move(
          id,
          (t) => t.copyWith(
            state: TransferState.moving,
            why: null,
            speed: t.speed == 0 ? 40 * mb : t.speed,
            way: t.way == LinkWay.none ? LinkWay.nearby : t.way,
          ),
        );

      case ShowOffer():
        _offer();
      case HideOffer():
        _tell(state: now.copyWith(offer: null));
      case Join(:final link):
        if (!link.contains('#p=')) throw const AppFailure('not_ours');
        _pair(pc);
      case JoinCode(:final device, :final code):
        return _joinCode(device, code);
      case AnswerJoin(:final together):
        if (together) _paired(pc);

      case RenameDevice(:final id, :final name):
        if (name.trim().isEmpty) throw const AppFailure('refused', why: 'empty');
        _device(id, (d) => d.copyWith(name: name.trim()));
      case SameDevice(:final id):
        _device(id, (d) => d);
        _tell(
          lists: true,
          state: now.copyWith(
            devices: [
              for (final d in now.devices)
                if (d.id != id) d,
            ],
          ),
        );
      case RemoveDevice(:final id):
        if (id == me) throw const AppFailure('refused', why: 'this device');
        _device(id, (d) => d);
        _tell(
          lists: true,
          state: now.copyWith(
            devices: [
              for (final d in now.devices)
                if (d.id != id) d,
            ],
            transfers: [
              for (final t in now.transfers)
                if (t.to != id && t.from != id) t,
            ],
          ),
        );
      case MakeHome(:final id, :final on):
        _device(
          id,
          (d) => d.copyWith(
            home: on,
            keep: d.keep.copyWith(mode: on ? KeepMode.all : KeepMode.small),
          ),
        );
      case SetKeep(:final id, :final keep):
        _device(id, (d) => d.copyWith(keep: keep));
      case Wants(:final id, :final what, :final on):
        _device(id, (d) => d.copyWith(wants: {...d.wants, what: on}));
      case DoOn(:final device, :final what):
        _doOn(device, what);

      case SaveCollection(:final id, :final fields):
        final to = id.isEmpty ? 'collection${++_new}' : id;
        story.collections[to] = {
          'order': story.collections.length,
          ...?story.collections[to],
          ...fields,
        }..removeWhere((_, v) => v == null);
        _tell(lists: true);
        return {'value': to};
      case RemoveCollection(:final id):
        story.collections[id] = {...?story.collections[id], 'removed': true};
        _tell(lists: true);
      case SaveRule(:final rule):
        final to = rule.id.isEmpty ? 'rule${++_new}' : rule.id;
        story.rules[to] = {
          'when': rule.when,
          'then': rule.then,
          'on': rule.on,
          'ran': story.rules[to]?['ran'] ?? 0,
          'since': _ms,
        };
        _tell(lists: true);
        return {'value': to};
      case RemoveRule(:final id):
        story.rules[id] = {...?story.rules[id], 'removed': true};
        _tell(lists: true);
      case Restore(:final thing, :final version):
        _restore(_need(thing), version);

      case CopyThing(:final id, :final plain):
        return _copied(id, plain: plain);
      case PasteInOrder(:final ids):
        _order = [...ids];
        if (ids.isEmpty) {
          _tell();
          return _nothing;
        }
        final out = _copied(ids.first);
        _tell();
        return out;
      case PasteThing(:final id, :final plain):
        _copied(id, plain: plain);
        return {'pasted': now.me.computer};
      case NextCopy():
        if (_order.isNotEmpty) _order = _order.sublist(1);
        _tell();
        return {'value': _order.length};
      case TakeCopy(:final copied):
        return _takeCopy(copied);
      case SetShortcuts():
        return {'works': now.me.computer, 'bad': _nothing};

      case RemindDone(:final thing):
        _put(thing, {'remind_done': _ms, 'remind_later': null});
        _tell(lists: true);
      case RemindLater(:final thing, :final at):
        _put(thing, {'remind_later': at.millisecondsSinceEpoch});
        _tell(lists: true);

      case SetPin(:final pin):
        if (pin.length < 4) throw const AppFailure('refused', why: 'too short');
        if (!now.lock.open) throw const AppFailure('locked');
        story.pin = pin;
        _tell(state: now.copyWith(lock: now.lock.copyWith(pin: true)));
      case Unlock(:final pin, :final key):
        _unlock(pin, key);
      case LockNow():
        if (now.lock.pin) {
          _tell(lists: true, state: now.copyWith(lock: now.lock.copyWith(open: false)));
        }

      case Backup(:final folder, :final password):
        return _backUp(folder, password);
      case BackupSet(:final nightly, :final written, :final folder):
        story.backup = {
          ...story.backup,
          'nightly': ?nightly,
          'written': ?written,
          'folder': ?folder,
        };
        _tell();
      case RestoreBackup(
        :final folder,
        :final password,
        :final words,
        :final here,
        :final stays,
        :final same,
      ):
        if (!story.before.containsKey(folder)) _openBackup(password ?? '', words ?? '');
        final copy = here || stays
            ? {...noCopy, 'on': true, 'off': false, 'folder': folder, 'at': _ms}
            : story.copy;
        _become(Story.full(on: me)..copy = copy);
        return {'things': 4218, 'damaged': 0, 'devices': 0, 'same': same ?? true};
      case CopyOn(:final folder, :final beside):
        final other = story.before.containsKey(folder);
        if (other && !beside) return const {'other': true};
        final at = other ? '$folder 2' : folder;
        story.copy = {
          ...noCopy,
          'on': true,
          'off': false,
          'folder': at,
          'at': _ms,
          'bytes': 1.2 * gb ~/ 1,
        };
        _tell();
        return {'folder': at, 'other': other};
      case CopyOff():
        story.copy = {'on': false, 'off': true, ...noCopy};
        _tell();
      case CopyNow(:final again):
        if (!again) break;
        story.copy = {...story.copy, 'at': _ms};
        raise(const CopiedOut());
      case Bring(:final path):
        return _bring(path);
      case UndoBring(:final batch):
        final ids = [
          for (final t in story.living)
            if (t.f['batch'] == batch) t.id,
        ];
        _mark(ids, 'removed', _ms);
        return {'value': ids.length};
      case TakeOut(:final to, :final hidden):
        if (hidden && !now.lock.open) throw const AppFailure('locked');
        final n = story.living.length;
        raise(LongStep('taking_out', n, n));
        return {'folder': '$to/yfme', 'things': n, 'away': now.counts.things - now.me.things};
      case StopLong():
        if (now.backup != null) story.backup = {...story.backup, 'problem': 'stopped'};
        _tell(state: now.copyWith(backup: null));

      case Give(:final thing, :final far):
        return _give(_need(thing), far: far);
      case StopGiving():
        _tell(state: now.copyWith(gift: null));
      case TakeGift(:final link):
        if (!link.contains('#g=')) throw const AppFailure('not_ours');
        return {
          'value': _drop(
            const Drop(
              kind: 'photo',
              files: [DropFile(path: 'From a friend.jpg')],
              more: {'friend': 'Sam'},
            ),
          ),
        };

      case JobOn(:final job, :final on):
        _job(job, on: on);
      case SavePage(:final thing):
        _put(thing, {
          'save': {'state': 'saving'},
        });
      case Saved(:final thing, :final result):
        _saved(_need(thing), result);
      case KeepEdit(:final thing, :final path, :final name, :final version):
        return {'value': _keepEdit(_need(thing), path, name, version: version)};
      case ReadLines(:final thing, :final lines):
        story.boxes[thing] = lines;
        _put(thing, {'read': lines.map((l) => str(l['text'])).join('\n')});
      case Attach(:final thing, :final files):
        final t = _need(thing);
        final added = [
          for (final f in files)
            fileRef(_scene(f.path ?? ''), f.name ?? 'thumb.jpg', 60 * kb, role: f.role ?? 'thumb'),
        ];
        _put(thing, {
          'files': [
            for (final f in listOf(t.f['files'], object))
              if (!added.any((a) => a['role'] == f['role'] && a['name'] == f['name'])) f,
            ...added,
          ],
        });
        return {'files': added};
      case PrintThing(:final thing):
        _need(thing);
        if (!now.me.computer) throw const AppFailure('not_supported', why: 'printer');

      case AddPlugin(:final path):
        final name = path.split(RegExp(r'[/\\]')).last.replaceAll('.zip', '');
        if (name.isEmpty) throw const AppFailure('not_supported', why: 'plugin');
        final id = name.toLowerCase().replaceAll(RegExp('[^a-z0-9-]'), '-');
        final info = {
          'id': id,
          'name': name,
          'version': '1.0',
          'icon': 'puzzlePiece',
          'about': '',
          'permissions': const ['files'],
          'main': 'main.lua',
        };
        story.plugins = [
          ...story.plugins.where((p) => object(p['info'])['id'] != id),
          {
            'info': info,
            'on': true,
            'asks': const ['files'],
            'buttons': const <Object?>[],
            'steps': const <Object?>[],
            'problem': null,
          },
        ];
        _tell(lists: true);
        return info;
      case AllowPlugin(:final id, :final permissions):
        _plugin(
          id,
          (p) => {
            ...p,
            'on': true,
            'asks': [
              for (final x in listOf(p['asks'], str))
                if (!permissions.contains(x)) x,
            ],
          },
        );
      case SwitchPlugin(:final id, :final on):
        _plugin(id, (p) => {...p, 'on': on});
      case RemovePlugin(:final id):
        _plugin(id, (_) => null);
      case RunPlugin(:final id, :final thing):
        _need(thing);
        _plugin(id, (p) => p);
        return const {'say': 'Done'};

      case Setting(:final name, :final value):
        _setting(name, value);
      case PluginSecret() ||
          Playing() ||
          Using() ||
          Frames() ||
          Near() ||
          Around() ||
          Resume() ||
          Pause() ||
          Quit():
        // Nothing in the story changes by these.
        break;
    }
    return _nothing;
  }

  // ---- dropping ----

  String _drop(Drop d) {
    final id = 'new${++_new}';
    final text = d.text?.trim() ?? '';
    final given = str(object(d.more['link'])['url']);
    final link = given.isNotEmpty ? given : (d.files.isEmpty ? _linkIn(text) : '');
    var kind = d.kind;
    if (kind.isEmpty || kind == 'text' && link.isNotEmpty) {
      kind = d.files.isNotEmpty
          ? (d.files.length == 1 && d.files.first.folder ? 'folder' : _kindOf(d.files))
          : link.isNotEmpty
          ? (RegExp(r'/(reel|reels|p|shorts|video)/').hasMatch(link) ? 'reel' : 'link')
          : readSum(text, object(now.settings['rates'])) != null
          ? 'sum'
          : RegExp(r'^(git|npm|cargo|docker|sudo|flutter|dart|ssh|curl) \S').hasMatch(text)
          ? 'code'
          : 'text';
    }
    final newest = _things(const Query(clips: true), null, 1).things.firstOrNull?.at;
    final at = Clock.now();
    story.things[id] = Thing(
      id: id,
      kind: kind,
      // Always after everything there is, also while the clock of the story stands still.
      at: d.at ?? (newest != null && !at.isAfter(newest) ? newest.add(_tiny) : at),
      by: me,
      f: {
        ...d.more,
        if (link.isNotEmpty)
          'link': {
            ...object(d.more['link']),
            'url': link,
            'host': Uri.tryParse(link)?.host.replaceFirst('www.', '') ?? '',
          },
        if (text.isNotEmpty && text != link) 'text': text,
        if (d.title?.trim().isNotEmpty ?? false) 'title': d.title,
        if (d.note?.trim().isNotEmpty ?? false) 'note': d.note,
        'to': ?d.to,
        for (final c in d.collections) 'in/$c': true,
        'remind': ?d.remind?.toJson(),
        if (d.until != null) 'until': _ms + d.until!.inMilliseconds,
        if (kind == 'sum') 'answer': readSum(text, object(now.settings['rates'])),
        if (link.isNotEmpty && !d.more.containsKey('files')) 'save': const {'state': 'saving'},
        if (d.files.isNotEmpty) 'files': _taken(d.files),
        if (d.hidden) 'hidden': _ms,
      },
    );
    story.parts[id] = {for (final x in now.devices) x.id: x.connected ? 1 : 0};
    _tell(ids: [id]);
    return id;
  }

  List<Object?> _taken(List<DropFile> files) => [
    for (final f in files)
      ...() {
        final path = (f.path ?? f.uri ?? '').replaceAll(RegExp(r'[/\\]+$'), '');
        final name = f.name ?? path.split(RegExp(r'[/\\]')).last;
        final scene = _scene(path);
        if (f.folder) {
          return [fileRef('folder$_new', name, 4 * kb, tree: true, count: 12, all: 340 * mb)];
        }
        final seen = mimeOf(name).startsWith(RegExp('image/|video/'));
        return [
          fileRef(seen ? '$scene.n$_new' : 'file.n$_new', name, 3 * mb, role: f.role ?? 'main'),
          if (seen) thumb('$scene.n$_new', name),
        ];
      }(),
  ];

  /// Which picture an address stands for. The story draws the cabin for what it does not know.
  String _scene(String path) {
    final m = RegExp(r'^fake:/*([a-z]+)').firstMatch(path);
    return m?.group(1) ?? 'mountains';
  }

  String _linkIn(String text) =>
      RegExp(r'https?://[^\s<>"]+\.[^\s<>"]+').firstMatch(text)?.group(0) ??
      (RegExp(r'^www\.\S+\.\S+$').hasMatch(text) ? 'https://$text' : '');

  String _kindOf(List<DropFile> files) {
    final kinds = {
      for (final f in files)
        switch (mimeOf(f.name ?? f.path ?? '').split('/').first) {
          'image' => 'photo',
          'video' => 'video',
          'audio' => 'sound',
          _ => 'file',
        },
    };
    return kinds.length == 1
        ? kinds.first
        : kinds.every((k) => k == 'photo' || k == 'video')
        ? 'photo'
        : 'file';
  }

  // ---- changing ----

  void _put(String id, Map<String, Object?> set) {
    final t = _need(id);
    if (set.keys.any((k) => k == 'hidden' || k == 'sealed' || k.startsWith(RegExp('on/|ver/')))) {
      throw const AppFailure('refused', why: 'not by hand');
    }
    _keepVersion(t, set);
    final f = {...t.f, ...set}..removeWhere((_, v) => v == null);
    story.things[id] = Thing(
      id: id,
      kind: set['kind'] is String ? str(set['kind']) : t.kind,
      at: set.containsKey('at') ? moment(set['at']) : t.at,
      by: t.by,
      f: f
        ..remove('kind')
        ..remove('at'),
    );
    _tell(ids: [id]);
  }

  /// A changed file keeps the one before, and a note what it said before this sitting.
  void _keepVersion(Thing t, Map<String, Object?> set) {
    final body = set.keys.any((k) => k == 'text' || k == 'title' || k.startsWith('p/'));
    final files = set.containsKey('files') && t.main != null;
    if (!(files || body && t.kind == 'note')) return;
    final all = story.versions[t.id] ?? const [];
    if (body && _ms - whole(all.firstOrNull?['at']) < 5 * 60000) return;
    final text = _paragraphs(t).join('\n');
    story.versions[t.id] = [
      {
        'id': '$_ms${all.length}',
        'at': _ms,
        'by': me,
        'text': files ? '' : (text.isEmpty ? t.words : text),
        'files': files ? t.f['files'] : null,
        'before': t.f,
      },
      ...all,
    ];
  }

  void _restore(Thing t, String version) {
    final v = story.versions[t.id]?.where((v) => v['id'] == version).firstOrNull;
    if (v == null) throw const AppFailure('not_found');
    final before = object(v['before']);
    if (before.isNotEmpty) {
      _put(t.id, {
        for (final k in {...t.f.keys, ...before.keys})
          if (k == 'text' || k == 'title' || k == 'files' || k.startsWith('p/')) k: before[k],
      });
    } else if (v['files'] != null) {
      _put(t.id, {'files': v['files'], ..._ofTheFile});
    } else {
      _put(t.id, {
        for (final k in t.f.keys)
          if (k.startsWith('p/')) k: null,
        for (final (i, line) in str(v['text']).split('\n').indexed)
          if (!line.startsWith('# ')) 'p/v$i': _paragraph(line, '$i'.padLeft(3, '0')),
      });
    }
  }

  Map<String, Object?> _paragraph(String line, String order) {
    final check = RegExp(r'^- \[( |x)\] (.*)$').firstMatch(line);
    return check == null
        ? {'o': order, 't': 'p', 's': line}
        : {'o': order, 't': 'check', 's': check.group(2), 'done': check.group(1) == 'x'};
  }

  void _mark(List<String> ids, String field, Object? value) {
    for (final id in ids) {
      final t = story.things[id];
      if (t == null) continue;
      story.things[id] = t.copyWith(f: {...t.f, field: value}..removeWhere((_, v) => v == null));
    }
    _tell(ids: ids);
  }

  // ---- files ----

  void _get(Thing t, String? path) {
    final size = path == null ? t.size : story.folders[t.id]?[path]?.$1;
    if (size == null) throw const AppFailure('not_found');
    final from = now.devices.where((d) => d.connected && _part(t.id, d.id) >= 1).firstOrNull;
    if (from == null) throw const AppFailure('no_copy');
    final id = path == null ? t.id : '${t.id}/$path';
    _tell(
      state: now.copyWith(
        transfers: [
          Transfer(
            id: id,
            thing: t.id,
            title: path?.split('/').last ?? t.name,
            from: from.id,
            size: size,
            speed: 112 * mb,
            way: from.way,
            state: now.paused ? TransferState.paused : TransferState.moving,
          ),
          for (final x in now.transfers)
            if (x.id != id) x,
        ],
      ),
    );
  }

  Map<String, Object?> _letGo(Thing t) {
    if (_part(t.id, me) == 0) throw const AppFailure('not_found');
    final sure = now.devices.any((d) => d.connected && _part(t.id, d.id) >= 1);
    if (!sure || t.size == 0) throw const AppFailure('no_copy');
    story.parts[t.id] = {...?story.parts[t.id], me: 0};
    story.diskFree += t.size;
    _tell(ids: [t.id]);
    return {'files': t.mains.length, 'bytes': t.size, 'kept': 0};
  }

  Map<String, Object?> _freeUp() {
    if (!now.devices.any((d) => d.connected && d.home)) throw const AppFailure('no_copy');
    final bytes = story.couldGo;
    final files = bytes ~/ (9 * mb);
    var left = bytes;
    story
      ..couldGo = 0
      ..diskFree += bytes
      ..space = {
        for (final MapEntry(key: k, value: (n, b)) in story.space.entries)
          k: () {
            final gone = min(left, b * 3 ~/ 4);
            left -= gone;
            return (n, b - gone);
          }(),
      };
    _tell(
      state: now.copyWith(me: now.me.copyWith(bytes: now.me.bytes - bytes + left)),
    );
    return {'files': files, 'bytes': bytes - left, 'kept': 0};
  }

  void _move(String id, Transfer Function(Transfer) change) {
    if (!now.transfers.any((t) => t.id == id)) throw const AppFailure('not_found');
    _tell(
      state: now.copyWith(transfers: [for (final t in now.transfers) t.id == id ? change(t) : t]),
    );
  }

  // ---- devices ----

  void _device(String id, Device Function(Device) change) {
    if (now.device(id) == null) throw const AppFailure('not_found');
    _tell(
      lists: true,
      state: now.copyWith(
        me: id == me ? change(now.me) : now.me,
        devices: [for (final d in now.devices) d.id == id ? change(d) : d],
      ),
    );
  }

  void _offer([String code = '730462']) {
    _tell(
      state: now.copyWith(
        offer: PairOffer(
          code: code,
          link: 'https://qa-p1.github.io/yfme/#p=eyJ2IjoxLCJpZCI6InBob25lIiwiayI6Ii4uLiJ9',
          until: Clock.now().add(const Duration(minutes: 5)),
        ),
      ),
    );
    raise(const OfferChanged());
  }

  /// The other device shows 730 462. After three wrong ones it makes a new code.
  Map<String, Object?> _joinCode(String device, String code) {
    if (!now.nearby.any((n) => n.id == device)) throw const AppFailure('not_found');
    if (code.replaceAll(RegExp(r'\D'), '') != '730462') {
      throw AppFailure(++_wrongCodes >= 3 ? 'old_code' : 'wrong_code');
    }
    _pair(device);
    return _nothing;
  }

  /// With a chat of its own, this device asks its person first.
  void _pair(String device) {
    _wrongCodes = 0;
    final ours = now.counts.things;
    if (now.devices.isEmpty && ours > 0) {
      raise(PairAsk(story.state.nearby.firstOrNull?.name ?? 'Desk PC', theirs: 4218, ours: ours));
    } else {
      _paired(device);
    }
  }

  void _paired(String device) {
    if (now.devices.isEmpty) _become(Story.full(on: me), keep: true);
    raise(Paired(device));
  }

  /// The chat of the other devices arrives here.
  void _become(Story next, {bool keep = false}) {
    if (keep) {
      next.things.addAll(story.things);
      next.uncounted += story.uncounted;
    }
    story = next;
    _tell(lists: true, ids: ['all']);
  }

  void _doOn(String device, Map<String, Object?> what) {
    final d = now.device(device);
    if (d == null) throw const AppFailure('not_found');
    if (device == me) {
      raise(CoreEvent.fromJson({...what, 't': 'do_${what['t']}', 'from': d.name}));
    } else if (!d.connected) {
      throw const AppFailure('no_link', why: 'asleep');
    }
  }

  // ---- the clipboard and the lock ----

  Map<String, Object?> _copied(String id, {bool plain = false}) => {
    'put': now.me.computer,
    'copy': _copyOf(_need(id), plain: plain),
  };

  Map<String, Object?> _takeCopy(Map<String, Object?> c) {
    final app = str(c['app']).toLowerCase();
    final ignored = listOf(
      now.settings['clip_ignore'],
      str,
    ).any((x) => app.isNotEmpty && app.contains(x.toLowerCase()));
    final text = str(c['text']);
    if (!now.on('clip_watch') ||
        c['secret'] == true && now.on('clip_skip_secrets') ||
        ignored ||
        text.trim().isEmpty && c['picture'] == null && c['files'] == null) {
      return _nothing;
    }
    final same = story.things.values
        .where((t) => t.kind == 'clip' && t.words == text && text.isNotEmpty)
        .firstOrNull;
    if (same != null) {
      story.things[same.id] = same.copyWith(at: Clock.now());
      _tell(ids: [same.id]);
      return {'value': same.id};
    }
    final link = _linkIn(text);
    final colour = RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(text.trim());
    final id = _drop(
      Drop(
        kind: 'clip',
        text: text,
        files: [
          if (c['picture'] is String) DropFile(path: str(c['picture']), name: 'picture.png'),
          for (final p in listOf(c['files'], str)) DropFile(path: p),
        ],
        more: {
          'clip': c['picture'] != null
              ? 'picture'
              : c['files'] != null
              ? 'files'
              : colour
              ? 'colour'
              : link == text.trim() && link.isNotEmpty
              ? 'link'
              : 'text',
          if (colour) 'colour': text.trim().toUpperCase(),
        },
      ),
    );
    return {'value': id};
  }

  void _unlock(String? pin, String? key) {
    if (_pinNext != null && Clock.now().isBefore(_pinNext!)) {
      throw const AppFailure('refused', why: 'wait');
    }
    if (pin == null && key == null) throw const AppFailure('wrong_password');
    if (pin != null && pin != story.pin) {
      final wait = ++_wrongPins >= 5 ? 30000 << (_wrongPins - 5) : 0;
      _pinNext = Clock.now().add(Duration(milliseconds: wait));
      _tell(
        state: now.copyWith(lock: now.lock.copyWith(wait: wait)),
      );
      throw const AppFailure('wrong_password');
    }
    _wrongPins = 0;
    _tell(lists: true, state: now.copyWith(lock: now.lock.copyWith(open: true, wait: 0)));
  }

  // ---- everything else ----

  Map<String, Object?> _backUp(String folder, String? password) {
    if (now.backup != null) return const {'running': true};
    final at = folder.isEmpty ? str(story.backup['folder']) : folder;
    if (at.isEmpty) throw const AppFailure('not_found');
    final first = story.backup['folder'] != at;
    if (first && (password ?? '').isEmpty) throw const AppFailure('wrong_password');
    story.backup = {
      'bytes': 2.1 * tb ~/ 1,
      'away': 0,
      'nightly': true,
      'written': false,
      if (!first) ...story.backup,
      'folder': at,
      'there': true,
      'words': recoveryWords,
      'problem': null,
    };
    _tell(state: now.copyWith(backup: const Steps(of: 10)));
    return {'running': true, 'words': first ? recoveryWords : null};
  }

  Map<String, Object?> _bring(String path) {
    if (path.isEmpty) throw const AppFailure('not_found');
    final batch = 'batch${++_new}';
    final from = _source(path);
    if (story.things.values.any((t) => t.f['brought'] == path && !t.yes('removed'))) {
      return {'from': from, 'batch': batch, 'came': 0, 'there': 3, 'left_out': 0};
    }
    const lines = ['The blue door, second floor', 'Mum likes the green one', 'Bring cash'];
    for (final (i, line) in lines.indexed) {
      raise(LongStep('bringing', i + 1, lines.length));
      _drop(
        Drop(text: line, at: DateTime(2025, 6, 3 + i, 12), more: {'batch': batch, 'brought': path}),
      );
    }
    _tell(lists: true);
    return {'from': from, 'batch': batch, 'came': lines.length, 'there': 0, 'left_out': 0};
  }

  Map<String, Object?> _give(Thing t, {required bool far}) {
    if (far && !now.on('away')) throw const AppFailure('not_supported', why: 'away');
    if (_part(t.id, me) < 1) throw const AppFailure('not_found');
    final gift = GiftNow(
      thing: t.id,
      far: far,
      url: far
          ? 'https://qa-p1.github.io/yfme/#g=eyJ2IjoxLCJrIjoiNWYyYyJ9'
          : 'http://192.168.1.20:41873/5f2c9b0a7d3e4418/',
      size: far ? 0 : t.size,
      until: far ? Clock.now().add(const Duration(days: 1)) : null,
    );
    _tell(state: now.copyWith(gift: gift));
    return gift.toJson();
  }

  void _job(String job, {required bool on}) {
    const plain = ['words', 'speech', 'ear', 'meaning', 'picture'];
    if (job == 'speech' && !on && now.on('ear')) _job('ear', on: false);
    if (!plain.contains(job) && !job.startsWith('translate:')) {
      throw const AppFailure('not_supported', why: 'job');
    }
    final old = now.jobs[job] ?? const JobState(size: 104 * mb);
    _tell(
      state: now.copyWith(
        settings: {...now.settings, if (plain.contains(job)) job: on},
        jobs: {
          ...now.jobs,
          job: old.copyWith(
            on: on,
            here: on || job == 'words' ? old.here : 0,
            getting: on && old.here < old.size,
          ),
        },
      ),
    );
  }

  void _saved(Thing t, Map<String, Object?> r) {
    final state = str(r['state']);
    _put(t.id, {
      'save': state == 'done' || state.isEmpty ? null : {'state': state, 'code': ?r['code']},
      'title': t.title.isEmpty && str(r['title']).isNotEmpty ? r['title'] : t.f['title'],
      'link': {
        ...object(t.f['link']),
        for (final k in ['creator', 'caption', 'sound', 'posted', 'canonical']) k: ?r[k],
      },
      if (r['files'] is List)
        'files': [
          for (final f in listOf(r['files'], object))
            fileRef(
              _scene(str(f['path'])),
              str(f['name']),
              3 * mb,
              role: str(f['role']).isEmpty ? 'main' : str(f['role']),
              length: wholeOr(f['ms']),
            ),
        ],
    });
  }

  /// The original stays; the edited one is a new thing, or a new version of the old.
  String _keepEdit(Thing t, String path, String name, {required bool version}) {
    if (!version) {
      return _drop(
        Drop(
          files: [DropFile(path: path, name: name)],
          hidden: t.yes('hidden'),
          more: {'of': t.id},
        ),
      );
    }
    _put(t.id, {
      'files': _taken([DropFile(path: path, name: name)]),
      ..._ofTheFile,
    });
    return t.id;
  }

  void _plugin(String id, Map<String, Object?>? Function(Map<String, Object?>) change) {
    if (!story.plugins.any((p) => object(p['info'])['id'] == id)) {
      throw const AppFailure('not_found');
    }
    story.plugins = [for (final p in story.plugins) ?object(p['info'])['id'] == id ? change(p) : p];
    _tell(lists: true);
  }

  void _setting(String name, Object? value) {
    if (name == 'locale' || name == 'zone') return;
    if (name == 'watched') story.watched = listOf(value, object);
    _tell(lists: true, state: now.copyWith(settings: {...now.settings, name: value}));
  }
}

const _tiny = Duration(milliseconds: 1);
