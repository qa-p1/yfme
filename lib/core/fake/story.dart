import '../models.dart';
import 'filler.dart';

const kb = 1024;
const mb = 1024 * kb;
const gb = 1024 * mb;
const tb = 1024 * gb;

/// The person's four devices.
const phone = 'phone';
const pc = 'pc';
const server = 'server';
const ipad = 'ipad';

/// The rest of what the core says about the copy outside of the app.
const noCopy = <String, Object?>{
  'folder': null,
  'files': false,
  'moving': false,
  'at': null,
  'bytes': 0,
  'things': 0,
  'away': 0,
  'problem': null,
  'running': false,
};

/// The story of the prototype: all that its pictures show, on one Thursday morning. `FakeCore` changes it.
///
/// Ids are words (`pasta`, `studio`), so that a test reads like the picture. `docs/progress/F3.md` lists them.
class Story {
  Story(this.state);

  /// A phone on its first day, with two devices nearby that wait to be paired.
  factory Story.empty() => Story(
    CoreState(
      me: const Device(id: phone, name: 'This phone', kind: DeviceKind.android),
      nearby: _nearby,
      settings: {...firstSettings},
      jobs: _jobs(on: false),
    ),
  );

  /// The whole story, as [on] sees it: the phone, or the computer for the pictures that begin with PC.
  factory Story.full({String on = phone}) {
    final s = Story(_state(on));
    _today(s);
    _yesterday(s);
    _march(s);
    _toRemember(s);
    _copies(s);
    _away(s);
    fill(s);
    _collections(s);
    _rules(s, on);
    s.uncounted = s.living.where((t) => !_shelves.contains(t.kind)).length;
    return s;
  }

  static final now = DateTime(2026, 4, 2, 10, 24);

  CoreState state;
  final Map<String, Thing> things = {};

  /// How much of a thing each device has. A thing that is not here is everywhere, whole.
  final Map<String, Map<String, double>> parts = {};

  /// Collections and rules by id, with their fields as the core keeps them.
  final Map<String, Map<String, Object?>> collections = {};
  final Map<String, Map<String, Object?>> rules = {};
  final Map<String, List<Map<String, Object?>>> versions = {};

  /// The files inside a folder: path to size and how much of it is here.
  final Map<String, Map<String, (int size, double here)>> folders = {};
  final Map<String, List<Map<String, Object?>>> blocks = {};
  final Map<String, List<Map<String, Object?>>> boxes = {};
  List<Map<String, Object?>> watched = [];
  List<Map<String, Object?>> plugins = [];
  Map<String, Object?> backup = {'folder': null, 'running': null};

  /// The copy outside of the app, and chats of an earlier yfme by their folder.
  Map<String, Object?> copy = {'on': false, 'off': false, ...noCopy};
  Map<String, Map<String, Object?>> before = {};

  /// Bytes on this device by kind, and what other devices are sure to have too.
  Map<String, (int n, int bytes)> space = {};
  int couldGo = 0;
  int diskFree = 61 * gb;
  String? pin;

  /// The pictures say 4,218 things, and their four shelves already add up to that. Notes, voice and the like stay out
  /// of the total.
  int uncounted = 0;

  /// What is in the chat: neither removed nor hidden, and no copies.
  Iterable<Thing> get living =>
      things.values.where((t) => !t.yes('removed') && !t.yes('hidden') && t.kind != 'clip');

  void add(
    String id,
    String kind,
    DateTime at,
    Map<String, Object?> f, {
    String by = phone,
    Map<String, double>? on,
  }) {
    things[id] = Thing(id: id, kind: kind, at: at, by: by, f: f);
    if (on != null) parts[id] = on;
  }
}

const _shelves = {'reel', 'video', 'photo', 'file', 'folder', 'link'};

/// What the settings are until the person changes them, as in `rust/core/src/settings.rs`.
const firstSettings = <String, Object?>{
  'look': 'system',
  'text_size': 1.0,
  'haptics': true,
  'save_video': true,
  'words': true,
  'speech': false,
  'ear': false,
  'meaning': false,
  'picture': false,
  'lock': false,
  'away': true,
  'relay': '',
  'clip_watch': true,
  'bring_back_old': true,
  'big_on_wifi': true,
  'pause_low_battery': true,
  'background': true,
  'blur': true,
  'tray_hint': true,
  'start_with_system': false,
  'codes_to_pc': false,
  'bubble': false,
  'set_up': false,
  'big_from': 50 * mb,
  'low_battery': 20,
  'video_size': '1080',
  'clip_days': 30,
  'clip_ignore': <String>[],
  'clip_skip_secrets': true,
  'clip_lines': true,
  'watched': <Object?>[],
  'albums': <Object?>[],
  'searches': <String>[],
  'first_done': <String>[],
  'lock_after': 60,
  'keep': <String, Object?>{},
  'shortcuts': {'picker': 'Ctrl+Shift+V', 'popup': 'Ctrl+Shift+Y', 'shot': 'Ctrl+Shift+S'},
  'codes_after': 60,
  'week_start': null,
  'places': <Object?>[],
  'old_devices': <Object?>[],
  'plugins': <String, Object?>{},
  'backup_seen': null,
  'rates': null,
};

const rates = {
  'date': '2026-04-01',
  'per_euro': {'USD': 1.16, 'GBP': 0.87, 'INR': 101.4, 'JPY': 178.2, 'CHF': 0.94},
};

const _nearby = [
  Nearby(id: pc, name: 'Desk PC', kind: DeviceKind.windows),
  Nearby(id: ipad, name: 'iPad', kind: DeviceKind.ipad),
];

Map<String, JobState> _jobs({required bool on}) {
  JobState job(int size) => JobState(on: on, size: size, here: on ? size : 0);
  return {
    'words': const JobState(on: true, size: 12 * mb, here: 12 * mb),
    'speech': job(57 * mb),
    'ear': job(641 * mb),
    'meaning': job(118 * mb),
    'picture': job(153 * mb),
  };
}

int ms(DateTime t) => t.millisecondsSinceEpoch;
DateTime _ago(Duration d) => Story.now.subtract(d);
DateTime _day(int month, int day, int hour, [int minute = 0]) =>
    DateTime(2026, month, day, hour, minute);

CoreState _state(String on) {
  final all = {
    phone: Device(
      id: phone,
      name: on == phone ? 'This phone' : 'My phone',
      kind: DeviceKind.android,
      way: on == phone ? LinkWay.none : LinkWay.nearby,
      seen: Story.now,
      things: 3904,
      bytes: 17.2 * gb ~/ 1,
    ),
    pc: Device(
      id: pc,
      name: 'Desk PC',
      kind: DeviceKind.windows,
      way: on == pc ? LinkWay.none : LinkWay.nearby,
      seen: Story.now,
      // The phone's picture says 500 GB, the computer's own says 1 TB.
      keep: Keep(limit: on == pc ? tb : 500 * gb),
      things: 3120,
      bytes: 640 * gb,
      wants: const {'clip': true, 'photos': true, 'files': true, 'rings': false},
    ),
    server: Device(
      id: server,
      name: 'Home server',
      way: LinkWay.nearby,
      home: true,
      seen: Story.now,
      keep: const Keep(mode: KeepMode.all),
      things: 4218,
      bytes: 2.1 * tb ~/ 1,
    ),
    ipad: Device(
      id: ipad,
      name: 'iPad',
      kind: DeviceKind.ipad,
      seen: _ago(const Duration(hours: 2)),
      things: 3480,
      bytes: 9 * gb,
      waiting: 1,
    ),
  };
  final holiday = Transfer(
    id: 'holiday',
    thing: 'holiday',
    title: 'Holiday videos',
    to: on == phone ? pc : null,
    from: on == phone ? null : phone,
    done: 48 * gb * 62 ~/ 100,
    size: 48 * gb,
    speed: 112 * mb,
    way: LinkWay.nearby,
    state: TransferState.moving,
  );
  final studio = Transfer(
    id: 'studio',
    thing: 'studio',
    title: 'Studio project',
    to: server,
    from: on == pc ? null : pc,
    done: 212 * gb * 18 ~/ 100,
    size: 212 * gb,
    speed: 96 * mb,
    way: LinkWay.nearby,
    state: TransferState.moving,
    files: 1204,
  );
  return CoreState(
    me: all[on]!,
    devices: [
      for (final id in [on == pc ? phone : pc, server, ipad]) all[id]!,
    ],
    nearby: _nearby,
    transfers: [
      holiday,
      studio,
      if (on == phone)
        const Transfer(
          id: 'photos36',
          thing: 'photos36',
          title: '36 photos',
          to: pc,
          size: 104 * mb,
          state: TransferState.waiting,
          why: 'wifi',
          files: 36,
        ),
      const Transfer(
        id: 'save/failed',
        thing: 'failed',
        title: 'Reel',
        state: TransferState.failed,
        why: 'needs_sign_in',
      ),
      Transfer(
        id: 'contract',
        thing: 'contract',
        title: 'Rent contract.pdf',
        from: on == pc ? null : pc,
        to: on == pc ? phone : null,
        done: 2.1 * mb ~/ 1,
        size: 2.1 * mb ~/ 1,
        way: LinkWay.nearby,
        state: TransferState.done,
      ),
      const Transfer(
        id: 'save/pasta',
        thing: 'pasta',
        title: 'One-pot tomato pasta',
        done: 18 * mb,
        size: 18 * mb,
        state: TransferState.done,
      ),
    ],
    jobs: _jobs(on: true),
    lock: const LockState(pin: true, open: false),
    settings: {
      ...firstSettings,
      'set_up': true,
      'speech': true,
      'ear': true,
      'meaning': true,
      'picture': true,
      'bubble': true,
      'start_with_system': true,
      // With them the copies of the last hour would stand below the Wi-Fi in the chat, which the picture does not show.
      'clip_lines': false,
      'clip_ignore': const ['KeePassXC', '1Password', 'Bitwarden'],
      'week_start': 'monday',
      'lock_after': on == pc ? 300 : 60,
      'searches': const ['that pasta video', 'pdf from last week', 'things I never opened'],
      'first_done': const ['reel', 'photos', 'note', 'bring', 'computer'],
      'places': const [
        {'name': 'home', 'lat': 54.9712, 'lon': -1.6123, 'metres': 150},
        {'name': 'the market', 'lat': 54.9698, 'lon': -1.6151, 'metres': 200},
      ],
      'rates': rates,
      'backup_seen': ms(_day(4, 1, 23, 10)),
      if (on == pc) 'files_dir': r'D:\yfme',
      // Kept by the saver, not by the core.
      'signed_in': const ['instagram.com'],
      'saver_checked': ms(_day(4, 2, 7)),
    },
  );
}

/// One file of a thing. The start of [root] says which picture it is.
Map<String, Object?> fileRef(
  String root,
  String name,
  num size, {
  String role = 'main',
  int? length,
  int? count,
  int? all,
  bool tree = false,
  int w = 1200,
  int h = 1800,
}) {
  final f = FileRef(role: role, name: name, root: root, size: size.round(), mime: mimeOf(name));
  final seen = f.mime.startsWith('image/') || f.mime.startsWith('video/');
  final wide = root.startsWith('house');
  return f
      .copyWith(
        w: seen ? w : null,
        h: seen ? (wide ? w * 3 ~/ 4 : h) : null,
        ms: length,
        count: count,
        all: all,
        tree: tree,
      )
      .toJson();
}

/// The small picture of a file with [name].
Map<String, Object?> thumb(String root, String name) =>
    fileRef('$root.t', name, 60 * kb, role: 'thumb', w: 480, h: 720)..['mime'] = 'image/jpeg';

List<Object?> clipFiles(String scene, String name, num size, int seconds) => [
  fileRef('$scene.v', name, size, length: seconds * 1000, w: 1080, h: 1620),
  thumb(scene, name),
];

String mimeOf(String name) => switch (name.split('.').last.toLowerCase()) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'mp4' => 'video/mp4',
  'mov' => 'video/quicktime',
  'mp3' => 'audio/mpeg',
  'm4a' => 'audio/mp4',
  'wav' => 'audio/wav',
  'pdf' => 'application/pdf',
  'zip' => 'application/zip',
  'docx' => 'application/msword',
  'xlsx' => 'application/vnd.ms-excel',
  'txt' || 'md' => 'text/plain',
  'json' => 'application/json',
  _ => 'application/octet-stream',
};

Map<String, Object?> _fact(String f, String v, [int? ms]) => {'f': f, 'v': v, 'ms': ?ms};
Map<String, Object?> _said(int ms, String text) => {'ms': ms, 'text': text};

void _today(Story s) {
  s
    ..add('contract', 'file', _day(4, 2, 9, 12), by: pc, {
      'files': [fileRef('contract', 'Rent contract.pdf', 2.1 * mb, count: 14)],
      'read':
          'Rent contract\nBetween the owner and the tenant of 14 Mill Lane, Northbridge.\n'
          'The rent is due on the first of each month. Notice is three months.',
      'opened': ms(_day(4, 2, 9, 20)),
    })
    ..add('pasta', 'reel', _day(4, 2, 9, 40), {
      'title': 'One-pot tomato pasta, 15 minutes',
      'note': 'For Sunday. Buy basil.',
      'files': clipFiles('pasta.0', 'One-pot tomato pasta.mp4', 18 * mb, 42),
      'link': const {
        'url': 'https://www.instagram.com/reel/C5nonna15min/',
        'host': 'instagram.com',
        'creator': '@nonna.cooks',
        'caption':
            'Save this for a lazy Sunday. One pot, no draining, 15 minutes. Full recipe below.',
        'sound': 'Slow Sunday, original sound',
        'posted': '2026-03-29',
      },
      'said': [
        _said(2000, 'Everything goes in one pot, yes, raw.'),
        _said(6000, 'six hundred grams of tomato'),
        _said(11000, 'Now the basil, tear it, don’t cut it.'),
        _said(29000, 'Fifteen minutes. That’s it.'),
      ],
      'facts': [
        _fact('ingredient', '400 g pasta', 2000),
        _fact('ingredient', '600 g tomatoes', 6000),
        _fact('ingredient', 'Handful of basil', 11000),
        _fact('ingredient', '2 cloves of garlic', 15000),
      ],
      for (final (field, _) in tickLines('400 g pasta\n600 g tomatoes')) field: true,
      'tag/dinner': true,
      'tag/quick': true,
      'in/recipes': true,
      'remind': {'at': ms(_day(4, 5, 11)), 'text': 'One-pot tomato pasta'},
      'opened': ms(_day(4, 2, 9, 45)),
      // Where it was stopped: "0:18 of 0:42".
      'played': 18000,
    })
    ..add(
      'holiday',
      'file',
      _day(4, 2, 10, 5),
      {
        'title': 'Holiday videos',
        'files': [fileRef('holiday', 'Holiday videos.zip', 48 * gb, count: 212)],
      },
      on: {phone: 1, pc: .62, server: 1, ipad: 0},
    )
    ..add(
      'wifi',
      'text',
      _day(4, 2, 10, 21),
      by: pc,
      // It was copied, and then kept in the chat: `clip` stays on it and says so.
      {'text': 'Wi-Fi at the cabin: pinecone-742', 'clip': 'text'},
      on: {phone: 1, pc: 1, server: 1, ipad: 0},
    );
}

void _yesterday(Story s) {
  DateTime at(int hour, int minute) => _day(4, 1, hour, minute);
  const photos = ['mountains', 'house', 'room', 'pasta', 'shoe', 'receipt'];
  s
    ..add('cabin', 'photo', at(18, 2), {
      'title': 'Cabin weekend',
      'files': [
        for (var i = 0; i < 12; i++)
          fileRef('${photos[i % 6]}.c$i', 'IMG_41${10 + i}.jpg', 2.9 * mb),
        for (var i = 0; i < 12; i++) thumb('${photos[i % 6]}.c$i', 'IMG_41${10 + i}.jpg'),
      ],
      'in/cabin': true,
      'opened': ms(at(18, 5)),
    })
    ..add('tinyhouse', 'link', at(18, 30), by: ipad, {
      'title': 'How to build a tiny house for less',
      'link': const {'url': 'https://tinylife.example/build-for-less', 'host': 'tinylife.example'},
      'page': const {
        'site': 'tinylife.example',
        'by': '',
        'about': '',
        'minutes': 9,
        'dir': 'ltr',
        'host': 'tinylife.example',
      },
      'files': [
        fileRef('tinyhouse.p', 'page.json', 6 * kb, role: 'page'),
        fileRef('house.t1', 'page.jpg', 80 * kb, role: 'thumb', w: 800),
      ],
      'read':
          'Start with the trailer. Everything you build later sits on it, so measure twice and buy it new if you can.\n'
          'Windows cost more than walls. Pick them first and draw the house around them.\n'
          'Plan the kitchen before the bed. You can fold a bed away, but not a sink.',
      // By paragraph: which part is marked, and what was written next to it.
      'mark/1': [
        [0, 77],
      ],
      'say/1': 'Ask Dad about old windows from the barn.',
      'in/work': true,
      'opened': ms(at(18, 41)),
    })
    ..add('voice', 'voice', at(19, 15), {
      'title': 'Car and dentist',
      'files': [fileRef('voice', 'Voice 1 April.m4a', 480 * kb, length: 38000)],
      'said': [
        _said(0, 'Ask Sam about the car, and book the dentist before Friday.'),
        _said(9000, 'Oh, and the cabin Wi-Fi is…'),
      ],
      'facts': [_fact('date', '2026-04-03', 4000)],
      'opened': ms(at(19, 16)),
      // Stopped there, as its wave in the chat shows.
      'played': 16000,
    })
    ..add('dentist', 'event', at(19, 15).add(const Duration(seconds: 20)), {
      'title': 'Dentist',
      'remind': {'at': ms(_day(4, 3, 9, 30)), 'text': 'Dentist'},
      'of': 'voice',
    })
    ..add('shopping', 'list', at(20, 2), by: ipad, {
      'title': 'Shopping',
      'text': 'Tomatoes\nBasil\nPasta',
      tickLines('Tomatoes').first.$1: true,
    })
    ..add('headphones', 'photo', at(20, 40), {
      'title': 'Receipt, headphones',
      'files': [fileRef('receipt.h', 'IMG_4122.jpg', 3.4 * mb), thumb('receipt.h', 'IMG_4122.jpg')],
      'read': 'Sound Corner\n12 March 2026\nHeadphones 129.00\nTotal 129.00\n2 year warranty',
      'facts': [
        _fact('shop', 'Sound Corner'),
        _fact('date', '2026-03-12'),
        _fact('total', '129.00'),
        _fact('warranty', '24'),
      ],
      // It rings a month before.
      'remind': {'at': ms(DateTime(2028, 2, 12, 9)), 'text': 'Headphone warranty ends'},
      'in/work': true,
      'opened': ms(at(20, 44)),
    })
    ..add(
      'studio',
      'folder',
      at(21, 10),
      by: pc,
      {
        'title': 'Studio project',
        'files': [
          fileRef('studio', 'Studio project', 96 * kb, tree: true, count: 1204, all: 212 * gb),
        ],
      },
      on: {pc: 1, server: .18, phone: 1.2 / 212, ipad: 0},
    )
    ..add('parked', 'place', at(21, 30), {
      'title': 'Parked here',
      'text': 'Level 2, near the lift',
      'place': const {'lat': 54.9743, 'lon': -1.6087, 'metres': 100, 'name': 'Parked here'},
    })
    ..add('stash', 'code', at(22, 4), by: pc, {'text': 'git stash pop'})
    ..add('sum', 'sum', at(22, 10), {
      'text': '18% of 129',
      'answer': const {'text': '23.22', 'value': 23.22},
    });
  s.blocks['tinyhouse'] = [
    for (final line in s.things['tinyhouse']!.text('read').split('\n')) {'t': 'p', 'text': line},
  ];
  // As parts of the picture, on its two marked lines first.
  s.boxes['headphones'] = [
    _box('Sound Corner', .37, .16, .27, .05),
    _box('12 March 2026', .33, .25, .22, .02),
    _box('Headphones 129.00', .32, .29, .42, .02),
    _box('Total 129.00', .3, .52, .43, .04),
    _box('2 year warranty', .29, .6, .34, .03),
  ];
  s.folders['studio'] = _studio();
}

Map<String, Object?> _box(String text, double x, double y, double w, double h) => {
  'text': text,
  'box': [x, y, w, h],
};

/// 1,204 files, 212 GB. Three of them are on the phone.
Map<String, (int, double)> _studio() {
  final out = <String, (int, double)>{
    'Final cut v7.mov': (84 * gb, 0),
    'Mix.wav': (.9 * gb ~/ 1, 1),
    'Stills/Cover.png': (.3 * gb ~/ 1, 1),
    'Stills/Notes.txt': (4 * kb, 1),
  };
  const raw = 1120;
  for (var i = 1; i <= raw; i++) {
    out['Raw/Clip ${'$i'.padLeft(4, '0')}.mov'] = (126 * gb ~/ raw, 0);
  }
  final left = 1204 - out.length;
  for (var i = 1; i <= left; i++) {
    out['Stills/Still ${'$i'.padLeft(3, '0')}.png'] = (.8 * gb ~/ left, 0);
  }
  return out;
}

void _reel(
  Story s,
  String id,
  DateTime at,
  String scene,
  String title,
  int seconds, {
  num size = 22 * mb,
  Map<String, Object?> more = const {},
}) => s.add(id, 'reel', at, {
  'title': title,
  'files': clipFiles('$scene.$id', '$title.mp4', size, seconds),
  'link': {'url': 'https://www.instagram.com/reel/$id/', 'host': 'instagram.com'},
  'opened': ms(at),
  ...more,
});

void _photo(Story s, String id, DateTime at, String scene, Map<String, Object?> more) =>
    s.add(id, 'photo', at, {
      'files': [fileRef('$scene.$id', 'IMG_$id.jpg', 3 * mb), thumb('$scene.$id', 'IMG_$id.jpg')],
      'opened': ms(at),
      ...more,
    });

void _page(Story s, String id, DateTime at, String title, String host, String read) =>
    s.add(id, 'link', at, {
      'title': title,
      'link': {'url': 'https://$host/$id', 'host': host},
      'page': {'site': host, 'by': '', 'about': '', 'minutes': 4, 'dir': 'ltr', 'host': host},
      'files': [
        fileRef('$id.p', 'page.json', 5 * kb, role: 'page'),
        fileRef('house.$id', 'page.jpg', 80 * kb, role: 'thumb', w: 800),
      ],
      'read': read,
    });

void _march(Story s) {
  _reel(
    s,
    'lifting',
    _day(3, 31, 19),
    'lifting',
    'Overhead press without a rack',
    31,
    size: 84 * mb,
    more: {'in/workouts': true},
  );
  _reel(
    s,
    'shoe',
    _day(3, 31, 12),
    'shoe',
    'These run like clouds',
    15,
    more: {'in/workouts': true, 'in/buy': true},
  );
  _reel(
    s,
    'trail',
    _day(3, 30, 18),
    'mountains',
    'The ridge behind the cabin',
    68,
    more: {'in/workouts': true},
  );
  _reel(
    s,
    'livingroom',
    _day(3, 27, 20),
    'room',
    'A small living room that feels large',
    55,
    more: {'in/home': true, 'in/buy': true, 'in/work': true},
  );
  _reel(
    s,
    'tour',
    _day(3, 27, 9),
    'house',
    'Tiny house tour',
    140,
    size: 61 * mb,
    more: {'in/home': true},
  );
  s
    ..add('failed', 'reel', _day(3, 26, 21), {
      'link': const {
        'url': 'https://www.instagram.com/reel/C4private/',
        'host': 'instagram.com',
        'creator': '@quiet.kitchen',
      },
      'note': 'Mum sent this',
      'save': const {'state': 'failed', 'code': 'needs_sign_in'},
    })
    ..add('photos36', 'photo', _day(3, 31, 22), {
      'files': [
        for (var i = 0; i < 36; i++) fileRef('mountains.p$i', 'IMG_40${20 + i}.jpg', 104 / 36 * mb),
        for (var i = 0; i < 36; i++) thumb('mountains.p$i', 'IMG_40${20 + i}.jpg'),
      ],
      'opened': ms(_day(3, 31, 22)),
    })
    ..add('cabinnote', 'note', _day(3, 31, 21), {
      'title': 'Cabin weekend',
      'p/a': const {
        'o': 'a',
        't': 'p',
        's': 'Bring the big pot. Sam has the keys, meet at the bakery at eight.',
      },
      'p/b': const {'o': 'b', 't': 'check', 's': 'Sleeping bags', 'done': true},
      'p/c': const {'o': 'c', 't': 'check', 's': 'Torch and batteries', 'done': true},
      'p/d': const {'o': 'd', 't': 'check', 's': 'Firewood', 'done': false},
      'p/e': const {'o': 'e', 't': 'check', 's': 'Card games', 'done': false},
      'p/f': {
        'o': 'f',
        't': 'draw',
        's': '',
        'file': fileRef('map', 'Drawing.png', 40 * kb, w: 700, h: 340),
      },
      'p/g': {'o': 'g', 't': 'file', 's': '', 'file': fileRef('booking', 'Booking.pdf', 180 * kb)},
      'in/cabin': true,
    })
    ..add('cabinmap', 'drawing', _day(3, 31, 20), by: ipad, {
      'title': 'Cabin map',
      'files': [fileRef('cabin', 'Cabin map.png', 210 * kb, w: 1400, h: 1360)],
    })
    ..add('song', 'voice', _day(3, 30, 8), {
      'title': 'Song idea',
      'files': [fileRef('song', 'Voice 30 March.m4a', 900 * kb, length: 72000)],
      'said': [_said(4000, 'Slow start, then the drums come in on the second line.')],
    })
    ..add(
      'poster',
      'file',
      _day(3, 26, 17),
      by: pc,
      {
        'files': [fileRef('poster', 'Poster.psd', 640 * mb)],
      },
      on: {pc: 1, phone: 0, server: 0, ipad: 0},
    )
    ..add('budget', 'file', _day(3, 26, 16), by: pc, {
      'files': [fileRef('budget', 'Budget.xlsx', 84 * kb)],
      'in/work': true,
    })
    ..add('demo', 'file', _day(3, 24, 20), {
      'files': [fileRef('demo', 'Demo mix.mp3', 9 * mb, length: 214000)],
    })
    ..add('dough', 'note', _day(3, 23, 18), {
      'title': 'Pizza dough',
      'text': '500 g flour, 325 g water, 10 g salt, a pinch of yeast',
      'in/recipes': true,
    })
    ..add('speech', 'file', _day(3, 20, 11), by: pc, {
      'files': [fileRef('speech.6', 'Speech.docx', 48 * kb)],
      'changed': ms(_day(4, 2, 8, 50)),
    })
    ..add('landlord', 'voice', _day(3, 2, 16), {
      'title': 'Call with the landlord',
      'files': [fileRef('landlord', 'Voice 2 March.m4a', 4.8 * mb, length: 400000)],
      'said': [_said(3000, 'So the heating gets a new pump before the winter.')],
    });
  _reel(
    s,
    'lifting2',
    _day(3, 26, 7),
    'lifting',
    'Five sets, one bar',
    64,
    more: {'in/workouts': true},
  );
  _reel(
    s,
    'lifting3',
    _day(3, 24, 7),
    'lifting',
    'Keep your back straight',
    22,
    more: {'in/workouts': true},
  );
  _reel(s, 'sunrise', _day(3, 23, 7), 'mountains', 'Up before the sun', 48);
  _page(
    s,
    'garden',
    _day(3, 26, 12),
    'Growing food on a balcony',
    'garden.example',
    'A balcony is enough.\ntomato plants need six hours of sun\nWater in the morning, and never the leaves.',
  );
  s.things['garden'] = s.things['garden']!.copyWith(
    f: {...s.things['garden']!.f, 'in/recipes': true},
  );
  _page(
    s,
    'walks',
    _day(3, 26, 11),
    'Best walks near the cabin',
    'walks.example',
    'Start at the bridge and follow the river for an hour.',
  );
  _page(
    s,
    'tap',
    _day(3, 26, 10),
    'Fix a dripping tap',
    'fixit.example',
    'Turn the water off first. Then open the tap and let the pipe run dry.',
  );
  for (final id in ['garden', 'walks', 'tap']) {
    s.blocks[id] = [
      for (final line in s.things[id]!.text('read').split('\n')) {'t': 'p', 'text': line},
    ];
  }
  _photo(s, 'market', _day(3, 24, 13), 'receipt', {
    'title': 'Receipt, market',
    'read': 'Green Market\n24 March 2026\nTomato 2.40\nBasil 1.10\nOlives 3.20\nTotal 6.70',
    'facts': [_fact('shop', 'Green Market'), _fact('date', '2026-03-24'), _fact('total', '6.70')],
    'in/recipes': true,
    'in/buy': true,
    'in/home': true,
  });
  // Saturday 14 March, nine things. The first three are on the picture; `fill` adds five.
  _photo(s, 'sunset', _day(3, 14, 19), 'mountains', const {});
  _reel(
    s,
    'sunday',
    _day(3, 14, 13),
    'pasta',
    'Sunday sauce, Mum’s way',
    42,
    size: 24 * mb,
    more: {'in/recipes': true},
  );
  _photo(s, 'cabinroom', _day(3, 14, 12), 'room', const {'in/cabin': true});
  _photo(s, 'cabinhouse', _day(3, 14, 11), 'house', const {'in/cabin': true});
  // Two years ago today.
  s.add('shoes', 'link', DateTime(2024, 4, 2, 21), {
    'title': 'The shoes you didn’t buy',
    'link': const {'url': 'https://shop.example/cloud-runner', 'host': 'shop.example'},
    'files': [fileRef('shoe.t9', 'page.jpg', 70 * kb, role: 'thumb')],
    'in/buy': true,
  });
  for (final (i, scene) in ['room', 'mountains', 'receipt'].indexed) {
    _photo(s, 'old$i', DateTime(2024, 4, 2, 18 - i), scene, const {});
  }
  _versions(s);
}

void _versions(Story s) {
  Map<String, Object?> version(DateTime at, String by, String text, [Object? files]) => {
    'id': '${ms(at)}',
    'at': ms(at),
    'by': by,
    'text': text,
    'files': files,
  };
  s.versions['speech'] = [
    for (var i = 5; i >= 0; i--)
      version(i == 5 ? _day(4, 2, 8, 50) : _day(3, 20 + 2 * i, 11), pc, '', [
        fileRef('speech.$i', 'Speech.docx', (30 + 3 * i) * kb),
      ]),
  ];
  const lines = [
    '# Cabin weekend',
    'Bring the big pot. Sam has the keys.',
    '- [ ] Sleeping bags',
    '- [ ] Torch and batteries',
    '- [ ] Firewood',
  ];
  s.versions['cabinnote'] = [
    for (var i = 10; i >= 0; i--)
      version(
        _day(3, 31, 21, 5 * i),
        i.isEven ? phone : ipad,
        lines.take(1 + i.clamp(0, 4)).join('\n'),
      ),
  ];
}

void _toRemember(Story s) {
  s
    ..add('ticket', 'file', _day(3, 26, 9), {
      'title': 'Train to the cabin',
      'files': [fileRef('ticket', 'Train ticket.pdf', 210 * kb, count: 1)],
      'read': 'Northbridge to Hollow Lake\n3 April 2026, 16:12\nCoach 4, seat 41',
      'facts': [_fact('train', 'NB 412'), _fact('seat', '41'), _fact('date', '2026-04-03 16:12')],
    })
    ..add('film', 'file', _day(3, 24, 9), {
      'title': 'Film night',
      'files': [fileRef('film', 'Film tickets.pdf', 120 * kb, count: 1)],
      'read': 'Northbridge Picture House\n11 April 2026, 20:15\nRow G, seat 7',
      'facts': [_fact('seat', '7'), _fact('date', '2026-04-11 20:15')],
      // Answered already, so it is no sixth thing coming up.
      'remind': {'at': ms(_day(4, 1, 18)), 'text': 'Film night'},
      'remind_done': ms(_day(4, 1, 18, 2)),
    })
    ..add('basil', 'event', _day(3, 24, 8), {
      'title': 'Buy basil',
      'remind': const {
        'text': 'Buy basil',
        'place': {'lat': 54.9698, 'lon': -1.6151, 'metres': 200, 'name': 'the market'},
      },
    })
    ..add('letter', 'note', _day(3, 20, 22), {
      'title': 'A note to you',
      'text': 'Did you go to the sea?',
      'opens': ms(DateTime(2027)),
    });
  const todo = [
    ('landlordcall', 'Call the landlord', true),
    ('sendcontract', 'Send the contract back', true),
    ('asksam', 'Ask Sam about the car', false),
    ('firewood', 'Firewood', false),
    ('tickets', 'Print the tickets', false),
  ];
  for (final (i, (id, text, done)) in todo.indexed) {
    s.add(id, 'event', _day(3, 19, 20 - i), {
      'title': text,
      'remind': {'text': text},
      if (done) 'remind_done': ms(_day(4, 1, 9 + i)),
    });
  }
}

void _copies(Story s) {
  void copy(
    String id,
    Duration ago,
    String clip,
    Map<String, Object?> f, {
    String by = pc,
    int days = 30,
  }) => s.add(id, 'clip', _ago(ago), by: by, {
    'clip': clip,
    ...f,
    if (f['pinned'] != true) 'until': ms(_ago(ago).add(Duration(days: days))),
  });
  copy('copy1', const Duration(seconds: 20), 'text', {
    'text': 'Meet at the bakery, 14 Mill Lane, at eight',
    'app': 'Mail',
  });
  copy('copy2', const Duration(minutes: 5), 'text', {
    'text': '14 Mill Lane, Northbridge',
  }, by: ipad);
  copy('copy3', const Duration(minutes: 9), 'picture', {
    'files': [fileRef('room.s', 'picture.png', 1.4 * mb)],
    'app': 'Browser',
  });
  copy('copy4', const Duration(minutes: 20), 'files', {
    'files': [
      fileRef('budget', 'Budget.xlsx', 84 * kb),
      fileRef('offer', 'Offer.pdf', 310 * kb),
      fileRef('plan', 'Plan.docx', 52 * kb),
    ],
    'app': 'Files',
  });
  copy('copy5', const Duration(hours: 1), 'link', {
    'text': 'https://walks.example/cabin',
    'link': const {'url': 'https://walks.example/cabin', 'host': 'walks.example'},
  }, by: phone);
  copy('copy6', const Duration(days: 9), 'text', {
    'text': 'DE12 3456 0000 1234',
    'note': 'my bank number for rent',
    'pinned': true,
  });
}

/// Removed and hidden things.
void _away(Story s) {
  void removed(String id, String kind, String title, int daysLeft, Map<String, Object?> more) =>
      s.add(id, kind, _day(2, 20, 12), {
        'title': title,
        'removed': ms(_ago(Duration(days: 30 - daysLeft))),
        ...more,
      });
  removed('oldlist', 'list', 'Old shopping list', 27, {'text': 'Flour\nMilk'});
  removed('blurry', 'photo', 'Blurry photo', 12, {
    'files': [fileRef('mountains.b', 'IMG_3990.jpg', 2 * mb), thumb('mountains.b', 'IMG_3990.jpg')],
  });
  removed('dance', 'reel', 'Dance reel', 1, {
    'files': clipFiles('room.dance', 'Dance reel.mp4', 14 * mb, 27),
  });
  void hidden(String id, String kind, DateTime at, Map<String, Object?> f) =>
      s.add(id, kind, at, {...f, 'hidden': ms(at)});
  hidden('passport', 'photo', _day(2, 11, 10), {
    'title': 'Passport',
    'files': [fileRef('receipt.x', 'Passport.jpg', 2.2 * mb), thumb('receipt.x', 'Passport.jpg')],
  });
  hidden('signature', 'drawing', _day(2, 10, 10), {
    'title': 'Signature',
    'files': [fileRef('map.x', 'Signature.png', 18 * kb, w: 700, h: 340)],
  });
  hidden('diary', 'note', _day(1, 5, 23), {'title': 'Diary', 'text': 'A quiet day. It snowed.'});
  s.pin = '2580';
}

void _collections(Story s) {
  void one(
    String id,
    String name,
    String color,
    String icon, {
    Map<String, Object?> more = const {},
  }) => s.collections[id] = {
    'name': name,
    'color': color,
    'icon': icon,
    'order': s.collections.length,
    ...more,
  };
  one('recipes', 'Recipes', 'brick', 'cookingPot', more: {'auto': true});
  one('cabin', 'Cabin trip', 'plum', 'mountains');
  one('workouts', 'Workouts', 'pine', 'barbell');
  one('buy', 'To buy', 'sun', 'shoppingBag');
  one('home', 'Home', 'apricot', 'house');
  one('work', 'Work', 'cobalt', 'briefcase');
  s
    ..space = s.state.me.id == pc
        ? {
            'reel': (240, 101 * gb),
            'video': (72, 194 * gb),
            'photo': (2907, 137 * gb),
            'file': (520, 180 * gb),
            'folder': (3, 24 * gb),
            'voice': (64, 4 * gb),
          }
        : {
            'reel': (238, 6.7 * gb ~/ 1),
            'video': (61, 2.4 * gb ~/ 1),
            'photo': (2907, 4.8 * gb ~/ 1),
            'file': (611, 2.9 * gb ~/ 1),
            'voice': (64, .4 * gb ~/ 1),
          }
    ..couldGo = 6.2 * gb ~/ 1
    ..backup = {
      'folder': '/media/Blue disk',
      'there': true,
      'at': ms(_day(4, 1, 23, 10)),
      'bytes': 2.1 * tb ~/ 1,
      'away': 0,
      'fresh': 4.2 * gb ~/ 1,
      'nightly': true,
      'words': recoveryWords,
      'written': false,
      'problem': null,
      'running': null,
    };
}

const recoveryWords =
    'maple river candy orbit velvet garden anchor puzzle ladder copper meadow violin';

void _rules(Story s, String on) {
  void rule(
    String id,
    Map<String, Object?> when,
    List<Map<String, Object?>> then, {
    bool on = true,
    int ran = 0,
  }) => s.rules[id] = {'when': when, 'then': then, 'on': on, 'ran': ran, 'since': 0};
  rule(
    'pdfs',
    {'ext': 'pdf', 'device': phone},
    [
      {'do': 'folder', 'device': pc, 'path': r'C:\Users\me\Documents'},
    ],
    ran: 41,
  );
  rule(
    'shots',
    {'shot': true},
    [
      {'do': 'remove', 'ms': const Duration(days: 7).inMilliseconds},
    ],
    ran: 18,
  );
  rule(
    'cooking',
    {'kind': 'reel', 'fact': 'ingredient'},
    [
      {'do': 'collection', 'id': 'recipes'},
    ],
    ran: 29,
  );
  // The fourth is another one on the phone's picture than on the computer's.
  if (on == phone) {
    rule(
      'smaller',
      {'kind': 'photo', 'larger': 10 * mb},
      [
        {'do': 'smaller', 'device': ipad, 'most': 1600},
      ],
      on: false,
    );
  } else {
    rule(
      'invoices',
      {'name': 'invoice'},
      [
        {'do': 'tag', 'tag': 'tax'},
        {'do': 'print', 'device': pc},
      ],
      on: false,
    );
  }
  Map<String, Object?> folder(
    String path,
    int sent, {
    String device = pc,
    String? to,
    bool versions = false,
  }) => {
    'path': path,
    'on': true,
    'to': to,
    'versions': versions,
    'there': true,
    'sent': sent,
    'device': device,
  };
  s
    ..watched = on == phone
        ? [folder(r'C:\Users\me\Downloads', 96), folder('Camera', 4102, device: phone)]
        : [
            folder(r'C:\Users\me\Downloads', 96),
            folder(r'C:\Users\me\Pictures\Screenshots', 212),
            folder(r'D:\Studio project', 1204, to: server, versions: true),
          ]
    ..plugins = [
      _plugin(
        'notion',
        'Notion export',
        'export',
        'Puts a note or a link on a page in your Notion.',
        ['net:api.notion.com', 'secret:key', 'secret:page'],
        'Send to Notion',
      ),
      _plugin('print', 'Print', 'printer', 'Prints a thing on this computer’s own printer.', [
        'print',
      ], 'Print it'),
      _plugin('shout', 'Shout', 'megaphone', 'Makes a text loud.', [], 'Shout it'),
      _plugin('words', 'Count words', 'textAa', 'Says how long a text is.', [], 'Count the words'),
    ];
}

Map<String, Object?> _plugin(
  String id,
  String name,
  String icon,
  String about,
  List<String> permissions,
  String button,
) => {
  'info': {
    'id': id,
    'name': name,
    'version': '1.0',
    'icon': icon,
    'about': about,
    'permissions': permissions,
    'main': 'main.lua',
  },
  'on': true,
  'asks': <String>[],
  'buttons': [
    {'id': 'go', 'label': button, 'kinds': <String>[]},
  ],
  'steps': [
    {'id': 'go', 'label': button, 'kinds': <String>[]},
  ],
  'problem': null,
};
