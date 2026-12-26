import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import 'drop_ways.dart';

/// What an @ in the chat's box does. The first name is the one that is shown, the others work too.
enum At {
  remind(['reminder', 'remind', 'remindme'], 'Reminder', Ph.bell, 'call Mum tomorrow at 5'),
  place(['location', 'place', 'here', 'loc'], 'Where I am', Ph.mapPin, 'home'),
  todo(['todo', 'task'], 'To-do', Ph.checkCircle, 'book the train'),
  list(['list', 'checklist'], 'Checklist', Ph.listChecks, 'tent, torch, rope'),
  shopping(['shopping', 'buy'], 'Shopping list', Ph.shoppingCart, 'milk, eggs'),
  way(
    ['directions', 'way', 'go', 'maps', 'map'],
    'Way there',
    Ph.navigationArrow,
    'home, or any address',
  ),
  find(['find', 'search'], 'Search', Ph.magnifyingGlass, 'train ticket'),
  note(['note'], 'Note', Ph.notePencil, 'an idea'),
  later(['later'], 'For later', Ph.hourglass, 'a word to yourself'),
  wifi(['wifi', 'wi-fi'], 'Wi-Fi', Ph.wifiHigh, 'name password'),
  timer(['timer'], 'Timer', Ph.timer, '10 minutes pasta', DropWay.timer),
  diary(['diary', 'journal'], 'Diary', Ph.book, 'swam in the lake', DropWay.diary),
  spent(['spent', 'expense'], 'Spending', Ph.coins, '12.50 lunch', DropWay.spent),
  birthday(['birthday'], 'Birthday', Ph.cake, 'Ana 3 May', DropWay.birthday),
  car(['parked', 'car'], 'Parked car', Ph.car, 'level 3, by the lift', DropWay.car),
  card(['card'], 'Shop card', Ph.barcode, 'the shop and its number', DropWay.card),
  secret(['secret'], 'Secret', Ph.lockKey, 'what to hide', DropWay.secret),
  photos(['photos', 'photo'], 'Photos', Ph.image, '', DropWay.photos),
  camera(['camera'], 'Camera', Ph.camera, '', DropWay.camera),
  files(['files', 'file'], 'Files', Ph.file, '', DropWay.files),
  videos(['videos', 'video'], 'Videos', Ph.filmStrip, '', DropWay.videos),
  folder(['folder'], 'Folder', Ph.folder, '', DropWay.folder),
  music(['music', 'song'], 'Music', Ph.musicNotes, '', DropWay.music),
  contact(['contact'], 'Contact', Ph.user, '', DropWay.contact),
  scan(['scan'], 'Scan paper', Ph.scan, '', DropWay.scan),
  code(['code', 'qr'], 'Scan a code', Ph.qrCode, '', DropWay.code),
  voice(['voice'], 'Voice', Ph.microphone, '', DropWay.voice),
  drawing(['drawing', 'draw'], 'Drawing', Ph.scribbleLoop, '', DropWay.drawing),
  screen(['screen'], 'Record screen', Ph.monitorPlay, '', DropWay.screen);

  const At(this.names, this.label, this.icon, this.example, [this.opens]);

  final List<String> names;
  final String label;
  final IconData icon;

  /// What may stand behind it. Empty when it opens at once.
  final String example;

  /// The way in on Drop that it opens.
  final DropWay? opens;

  String get name => names.first;

  /// Whether words belong behind it. The others open at once.
  bool get takesWords => opens == null || example.isNotEmpty;

  static At? named(String name) {
    final n = name.toLowerCase();
    return values.where((a) => a.names.contains(n)).firstOrNull;
  }

  /// Those whose names begin with what is written, in their order.
  static List<At> like(String begin) {
    final b = begin.toLowerCase();
    return [
      for (final a in values)
        if (a.names.any((n) => n.startsWith(b))) a,
    ];
  }
}

/// A command in a text, and the words around it.
@immutable
class AtCall {
  const AtCall(this.what, this.rest);
  final At what;
  final String rest;

  /// The first one in a text. An @ inside of a word, as in an address, is none, and neither is a name that yfme does not
  /// know.
  static AtCall? of(String text) {
    for (final m in _word.allMatches(text)) {
      final what = At.named(m[2]!);
      if (what == null) continue;
      final before = text.substring(0, m.start).trimRight();
      final after = text.substring(m.end).trimLeft();
      return AtCall(what, [before, after].where((x) => x.isNotEmpty).join(' ').trim());
    }
    return null;
  }

  static final _word = RegExp(r'(^|\s)@([\p{L}-]+)(?=\s|$)', unicode: true);
}

/// The word with an @ that the cursor stands in, without its @. Null when there is none.
({int start, int end, String begin})? atBeingWritten(TextEditingValue v) {
  final at = v.selection.isValid ? v.selection.extentOffset : v.text.length;
  if (v.selection.isValid && !v.selection.isCollapsed) return null;
  final m = RegExp(r'(?:^|\s)@([\p{L}\d-]*)$', unicode: true).firstMatch(v.text.substring(0, at));
  if (m == null) return null;
  final begin = m[1]!;
  return (start: at - begin.length - 1, end: at, begin: begin);
}

/// Several things in one line: `milk, eggs and bread`, or one in each line. A name before a colon is the title.
({String title, List<String> items}) itemsIn(String text) {
  var rest = text.trim();
  var title = '';
  final cut = rest.indexOf(':');
  if (cut > 0 && cut < 40 && !rest.substring(0, cut).contains(RegExp(r'[,\n]'))) {
    // `at 10:30` and `https://` are no titles.
    final after = rest.substring(cut + 1);
    if (after.isEmpty || after.startsWith(RegExp(r'\s'))) {
      title = rest.substring(0, cut).trim();
      rest = after.trim();
    }
  }
  final lines = rest.contains('\n')
      ? rest.split('\n')
      : rest.contains(',')
      ? rest.split(',')
      : [rest];
  return (
    title: title,
    items: [
      for (final (i, l) in lines.indexed)
        if (l.trim().isNotEmpty)
          i == lines.length - 1 && i > 0
              ? l.trim().replaceFirst(RegExp('^and ', caseSensitive: false), '')
              : l.trim(),
    ],
  );
}
