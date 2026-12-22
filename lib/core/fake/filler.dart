import 'story.dart';

/// Everything else in a chat of 4,218 things, so that lists scroll, days have their dots and all counts are real.
void fill(Story s) {
  int have(Set<String> kinds) => s.living.where((t) => kinds.contains(t.kind)).length;
  final reels = 312 - have({'reel', 'video'});
  final photos = 2907 - have({'photo'});
  final files = 841 - have({'file', 'folder'});
  final links = 158 - have({'link'});
  final voices = 64 - have({'voice'});
  final places = 19 - have({'place'});

  // March first: how many each day still needs for the dots of the calendar. Then the years before.
  final times = <DateTime>[
    for (final (day, n) in const [
      (19, 3),
      (17, 5),
      (16, 2),
      (14, 5),
      (13, 2),
      (12, 8),
      (10, 5),
      (9, 2),
      (6, 2),
      (5, 8),
      (3, 5),
      (2, 1),
    ])
      for (var i = 0; i < n; i++) DateTime(2026, 3, day, 10 - i, 7 * i),
  ];
  final march = times.length;
  final all = reels + photos + files + links + voices + places;
  for (var at = DateTime(2026, 2, 27, 21); times.length < all;) {
    if (at.month != 4 || at.day != 2) times.add(at);
    at = at.subtract(const Duration(hours: 4, minutes: 7));
  }

  // The kinds are spread evenly over the time before March; March itself is photos.
  final order = <(double, void Function(Story, int, DateTime))>[
    for (final (n, make) in [
      (reels, _reel),
      (photos - march, _photo),
      (files, _file),
      (links, _link),
      (voices, _voice),
      (places, _place),
    ])
      for (var i = 0; i < n; i++) ((i + .5) / n, (s, _, at) => make(s, i, at)),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  for (var i = 0; i < march; i++) {
    _photo(s, photos - march + i, times[i]);
  }
  for (final (i, (_, make)) in order.indexed) {
    make(s, i, times[march + i]);
  }
}

T _nth<T>(List<T> list, int i) => list[i % list.length];

const _scenes = ['mountains', 'room', 'house', 'shoe', 'pasta', 'lifting'];

/// What nobody has opened yet, for "things I never opened".
Map<String, Object?> _opened(int i, DateTime at) => {if (i % 9 != 4) 'opened': ms(at)};

const _dishes = [
  'Lemon rice in ten minutes',
  'Bread without kneading',
  'Lentils, three ways',
  'Crisp potatoes from the oven',
  'Pancakes for two',
  'A soup for cold days',
  'Fried rice from yesterday',
  'Chocolate cake in a cup',
  'Pickles in one hour',
];
const _clips = [
  'How to fold a map',
  'Night train through the snow',
  'A knot that never slips',
  'Paint a wall without tape',
  'Five stretches for the morning',
  'Fix a bike chain',
  'The quietest beach',
  'Drums on a kitchen table',
];

bool _recipe(int i) => i % 11 == 0 && i ~/ 11 < 27;
bool _workout(int i) => i % 11 == 5 && i ~/ 11 < 17;

/// Which of them are plain videos. The first 28 are 14 that were dropped twice, 320 MB together.
final _videos = [
  for (var i = 1; i < 290; i += 4)
    if (!_recipe(i) && !_workout(i)) i,
];

void _reel(Story s, int i, DateTime at) {
  final (recipe, workout, v) = (_recipe(i), _workout(i), _videos.indexOf(i));
  final video = v >= 0;
  final twin = video && v < 28;
  final far = video && !twin;
  final n = twin ? v ~/ 2 : i;
  final title = recipe ? _nth(_dishes, i ~/ 11) : _nth(_clips, n);
  final scene = recipe
      ? 'pasta'
      : workout
      ? 'lifting'
      : _nth(_scenes, n);
  final size = recipe
      ? 39
      : twin
      ? (n < 2 ? 22 : 23)
      : far
      ? 180
      : 21;
  s.add('reel$i', video ? 'video' : 'reel', at, {
    'title': title,
    'files': clipFiles('$scene.${twin ? 'two' : 'r'}$n', '$title.mp4', size * mb, 9 + i % 80),
    if (!video) 'link': {'url': 'https://www.instagram.com/reel/r$i/', 'host': 'instagram.com'},
    if (recipe) 'in/recipes': true,
    if (recipe)
      'facts': const [
        {'f': 'ingredient', 'v': '200 g flour'},
        {'f': 'ingredient', 'v': '2 eggs'},
      ],
    if (workout) 'in/workouts': true,
    ..._opened(i, at),
  }, on: far ? _atHome : null);
}

const _atHome = {pc: 1.0, server: 1.0, phone: 0.0, ipad: 0.0};

void _photo(Story s, int i, DateTime at) {
  // 86 receipts in all; two are in the story.
  final receipt = i % 33 == 7 && i ~/ 33 < 84;
  final scene = receipt ? 'receipt' : _nth(_scenes, i);
  final name = 'IMG_${1000 + (i * 7) % 9000}.jpg';
  final total = (4 + (i * 37) % 9000 / 100).toStringAsFixed(2);
  final shot = !receipt && i % 40 == 11;
  s.add('photo$i', 'photo', at, {
    'files': [
      fileRef('$scene.i$i', shot ? 'Screenshot_$i.png' : name, (2 + i % 4) * mb),
      thumb('$scene.i$i', shot ? 'Screenshot_$i.png' : name),
    ],
    if (receipt) 'read': 'Corner Shop\nTotal $total',
    if (receipt)
      'facts': [
        {'f': 'shop', 'v': 'Corner Shop'},
        {'f': 'total', 'v': total},
      ],
    if (i < 4 * 30 && i % 30 == 3) 'in/recipes': true,
    if (i % 60 == 21 && i ~/ 60 < 27) 'in/cabin': true,
    if (i % 40 == 13 && i ~/ 40 < 60) 'in/home': true,
    ..._opened(i, at),
  });
}

const _names = [
  ('Invoice', 'pdf', 240 * kb),
  ('Notes', 'docx', 60 * kb),
  ('Hours', 'xlsx', 44 * kb),
  ('Floor plan', 'pdf', 3 * mb),
  ('Slides', 'pdf', 9 * mb),
  ('Photos', 'zip', 38 * mb),
  ('Letter', 'docx', 32 * kb),
];

void _file(Story s, int i, DateTime at) {
  final (name, ext, size) = _nth(_names, i);
  final far = i >= 300 && i < 300 + _farFiles;
  s.add(
    'file$i',
    'file',
    at,
    {
      'files': [fileRef('file$i', '$name ${2000 + i}.$ext', far ? 2 * gb : size)],
      if (i % 5 == 2 && i ~/ 5 < 136) 'in/work': true,
      ..._opened(i, at),
    },
    by: i.isOdd ? pc : phone,
    on: far ? _atHome : null,
  );
}

/// 3,904 of the 4,218 things are on the phone. The large old ones are not.
const _farFiles = 278;

const _pages = [
  ('The art of a short walk', 'walks.example'),
  ('A desk that folds away', 'tinylife.example'),
  ('Why old bikes last', 'spokes.example'),
  ('Seeds to plant in March', 'garden.example'),
  ('Paint that needs no primer', 'fixit.example'),
];

void _link(Story s, int i, DateTime at) {
  final (title, host) = _nth(_pages, i);
  s.add('link$i', 'link', at, {
    'title': title,
    'link': {'url': 'https://$host/$i', 'host': host},
    'page': {'site': host, 'by': '', 'about': '', 'minutes': 3 + i % 9, 'dir': 'ltr', 'host': host},
    'files': [
      fileRef('page$i', 'page.json', 5 * kb, role: 'page'),
      fileRef('house.l$i', 'page.jpg', 80 * kb, role: 'thumb', w: 800),
    ],
    'read': '$title. It takes less than you think.',
    if (i % 10 == 1 && i ~/ 10 < 11) 'in/recipes': true,
    if (i % 10 == 3 && i ~/ 10 < 14) 'in/buy': true,
    ..._opened(i, at),
  });
}

void _voice(Story s, int i, DateTime at) => s.add('voice$i', 'voice', at, {
  'title': _nth(const ['For the band', 'On the way home', 'Idea for the shed', 'To Mum'], i),
  'files': [fileRef('voice$i', 'Voice $i.m4a', (300 + i * 9) * kb, length: (20 + i * 5) * 1000)],
  'said': const [
    {'ms': 0, 'text': 'Before I forget it.'},
  ],
  ..._opened(i, at),
});

void _place(Story s, int i, DateTime at) => s.add('place$i', 'place', at, {
  'title': _nth(const ['A good bench', 'The bakery', 'Parked here', 'The old mill'], i),
  'place': {
    'lat': 54.97 + (i % 5 - 2) * .008,
    'lon': -1.61 + (i % 7 - 3) * .009,
    'metres': 100,
    'name': _nth(const ['A good bench', 'The bakery', 'Parked here', 'The old mill'], i),
  },
  ..._opened(i, at),
});
