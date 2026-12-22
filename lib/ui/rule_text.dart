import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/models.dart';
import 'amounts.dart';
import 'collection_look.dart';
import 'kind.dart';

// A rule in words. `rust/core/src/rules.rs` says what each `when` and `then` means.

/// What a rule needs names for.
@immutable
class RuleNames {
  const RuleNames({
    this.me = const Device(),
    this.devices = const [],
    this.collections = const {},
    this.steps = const {},
  });

  final Device me;

  /// The other ones.
  final List<Device> devices;

  /// By id: `name`, `icon`.
  final Map<String, Map<String, Object?>> collections;

  /// What plugins can do, by `plugin/step`.
  final Map<String, String> steps;

  Iterable<Device> get all => [me, ...devices];
  Device? device(Object? id) => all.where((d) => d.id == id).firstOrNull;

  /// `my phone` for a device called "My phone" or "This phone", inside a sentence.
  String deviceName(Object? id) {
    final n = device(id)?.name ?? '';
    return n.isEmpty ? 'a device that is gone' : n.replaceFirst(RegExp('^(My|This) '), 'my ');
  }

  String collection(Object? id) {
    final n = str(collections[id]?['name']);
    return n.isEmpty ? 'a collection that is gone' : n;
  }
}

/// The kinds a rule can wait for, in the order of the chat's own chips.
const ruleKinds = [
  'reel',
  'video',
  'photo',
  'file',
  'folder',
  'link',
  'voice',
  'sound',
  'note',
  'text',
  'list',
  'scan',
  'drawing',
  'place',
  'contact',
];

/// What can be found in a thing, and how a rule says so.
const ruleFacts = {
  'ingredient': 'with ingredients',
  'total': 'with a total',
  'shop': 'from a shop',
  'warranty': 'with a warranty',
  'date': 'with a date in it',
  'seat': 'with a seat, like a ticket',
  'code': 'with a code in it',
  'place': 'with a place in it',
  'step': 'with steps to follow',
};

String _a(String noun) => '${RegExp('^([aeiou]|MP|M4|X)').hasMatch(noun) ? 'an' : 'a'} $noun';

List<String> _kinds(Object? v) => v is List ? listOf(v, str) : [if (str(v).isNotEmpty) str(v)];

/// What arrives: `a PDF`, `a cooking reel`, `a photo or a video`, `anything`.
String whatText(Map<String, Object?> when) {
  if (when['shot'] == true) return 'a screenshot';
  final ext = str(when['ext']);
  if (ext.isNotEmpty) return ext.length <= 4 ? _a(_file(ext)) : 'a .$ext file';
  final kinds = _kinds(when['kind'])..remove('any');
  if (kinds.isEmpty) return 'anything';
  final cooking = when['fact'] == 'ingredient' && kinds.length == 1 && kinds.single == 'reel';
  if (cooking) return 'a cooking reel';
  final names = [for (final k in kinds) _a(nameOfKind(k))];
  return names.length < 2
      ? names.single
      : '${names.sublist(0, names.length - 1).join(', ')} or ${names.last}';
}

String _file(String ext) => ext == 'pdf' ? 'PDF' : '${ext.toUpperCase()} file';

/// What else has to be true, one piece each, by the name the core gives it.
Map<String, String> moreText(Map<String, Object?> when, RuleNames names) => {
  if (when['fact'] != null && whatText(when) != 'a cooking reel')
    'fact': ruleFacts[when['fact']] ?? 'with “${str(when['fact'])}”',
  if (when['name'] != null) 'name': 'named ${str(when['name']).trim()}',
  if (when['larger'] != null) 'larger': 'larger than ${sizeText(whole(when['larger']))}',
  if (when['collection'] != null) 'collection': 'in ${names.collection(when['collection'])}',
  if (when['site'] != null) 'site': 'from ${str(when['site'])}',
  if (when['device'] != null) 'device': 'from ${names.deviceName(when['device'])}',
};

String _upper(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
String _lower(String s) => s.isEmpty ? s : '${s[0].toLowerCase()}${s.substring(1)}';

/// `A PDF from my phone`
String ruleWhenText(Rule r, RuleNames names) => r.when.isEmpty
    ? 'Nothing yet'
    : _upper([whatText(r.when), ...moreText(r.when, names).values].join(' '));

/// How long something is: `a day`, `a week`, `3 weeks`, `a month`.
String spanText(int ms) {
  final hours = (ms / Duration.millisecondsPerHour).round();
  if (hours < 24) return hours <= 1 ? 'an hour' : '$hours hours';
  final days = (hours / 24).round();
  if (days >= 360) return days < 700 ? 'a year' : '${(days / 365).round()} years';
  if (days >= 28 && days % 7 != 0) return days < 45 ? 'a month' : '${(days / 30).round()} months';
  if (days % 7 == 0) return days == 7 ? 'a week' : '${days ~/ 7} weeks';
  return days == 1 ? 'a day' : '$days days';
}

/// The last part of a path, on any system.
String lastOf(String path) =>
    path.split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).lastOrNull ?? path;

/// One thing a rule does: `Put it in Documents on Desk PC`.
String actText(Map<String, Object?> a, RuleNames names) {
  final to = str(a['device']);
  final here = to.isEmpty || to == names.me.id;
  return switch (a['do']) {
    'folder' =>
      'Put it in ${lastOf(str(a['path']))} ${here ? 'here' : 'on ${names.deviceName(to)}'}',
    'collection' => 'Put it in ${names.collection(a['id'])}',
    'tag' => 'Tag it “${str(a['tag'])}”',
    'pin' => 'Pin it',
    'remove' => 'Remove it after ${spanText(wholeOr(a['ms']) ?? 604800000)}, unless I pin it',
    'smaller' => 'Send a smaller copy to ${to.isEmpty ? 'every device' : names.deviceName(to)}',
    'print' => here ? 'Print it' : 'Print it on ${names.deviceName(to)}',
    'remind' =>
      'Remind me after ${spanText(wholeOr(a['ms']) ?? 86400000)}'
          '${str(a['text']).isEmpty ? '' : ', “${str(a['text'])}”'}',
    'plugin' => names.steps['${a['plugin']}/${a['step']}'] ?? 'Run a plugin that is not here',
    _ => 'Something a newer yfme does',
  };
}

/// `Tag it “tax” and print it`
String ruleThenText(Rule r, RuleNames names) {
  if (r.then.isEmpty) return 'Nothing yet';
  final all = [
    for (final (i, a) in r.then.indexed) i == 0 ? actText(a, names) : _lower(actText(a, names)),
  ];
  return listText(all);
}

/// The sign for what arrives.
IconData ruleWhenIcon(Rule r, RuleNames names) {
  final w = r.when;
  if (w['shot'] == true) return names.me.phone ? Ph.deviceMobile : Ph.monitor;
  if (w['ext'] == 'pdf') return Ph.filePdf;
  if (w['ext'] != null) return Ph.file;
  final kinds = _kinds(w['kind'])..remove('any');
  if (kinds.isNotEmpty) return iconOfKind(kinds.first);
  if (const {'total', 'shop', 'warranty'}.contains(w['fact']) ||
      RegExp('invoice|receipt|bill|rechnung').hasMatch(str(w['name']).toLowerCase())) {
    return Ph.receipt;
  }
  return switch (w.keys.firstOrNull) {
    'site' => Ph.globe,
    'collection' => Ph.stack,
    'device' => iconOfDevice(names.device(w['device'])?.kind ?? DeviceKind.linux),
    'larger' => Ph.arrowsOut,
    'name' => Ph.textAa,
    'fact' => Ph.magnifyingGlass,
    _ => Ph.tray,
  };
}

/// The sign for one thing a rule does.
IconData actIcon(Map<String, Object?> a, RuleNames names) => switch (a['do']) {
  'folder' =>
    a['device'] == names.me.id || str(a['device']).isEmpty
        ? Ph.folderOpen
        : iconOfDevice(names.device(a['device'])?.kind ?? DeviceKind.linux),
  'collection' => collectionIcon(str(names.collections[a['id']]?['icon'])),
  'tag' => Ph.tag,
  'pin' => Ph.pushPin,
  'remove' => Ph.timer,
  'smaller' => Ph.arrowsIn,
  'print' => Ph.printer,
  'remind' => Ph.bell,
  'plugin' => Ph.puzzlePiece,
  _ => Ph.question,
};

/// The sign for what happens in the end.
IconData ruleThenIcon(Rule r, RuleNames names) =>
    r.then.isEmpty ? Ph.question : actIcon(r.then.last, names);

/// Why a rule did not do all of it the last time, or null.
String? ruleProblem(Rule r, RuleNames names) {
  final p = r.problem;
  if (p == null) return null;
  final a = r.then.where((a) => a['do'] == p['do']).firstOrNull ?? const {};
  return switch ((p['do'], p['code'])) {
    ('folder', 'not_found') => 'The folder “${lastOf(str(a['path']))}” is not there any more',
    ('collection', 'not_found') => 'The collection is gone',
    ('folder', 'no_permission') => 'yfme may not write into “${lastOf(str(a['path']))}”',
    ('folder' || 'smaller', 'disk_full') => 'The disk is full',
    ('print', _) => 'It could not be printed',
    ('smaller', _) => 'It could not be made smaller',
    ('plugin', _) => 'The plugin did not work',
    _ => 'The last time it did not work',
  };
}
