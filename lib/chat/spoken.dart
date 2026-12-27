import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import 'at.dart';
import 'said_amounts.dart';
import 'sounds.dart';

/// What somebody meant who tapped the microphone and spoke. English, because that is what yfme itself speaks; everything that is
/// no command stays what it is: words.
sealed class Spoken {
  const Spoken();

  /// [devices] are the others, for "ring my phone". [others] is what else it may have been, the likeliest first. Where the [screen] is
  /// not recorded, "stop recording" was rather "start recording".
  static Spoken of(
    String said, {
    Iterable<String> others = const [],
    Iterable<Device> devices = const [],
    bool screen = true,
  }) {
    final all = said.trim();
    final ways = [_tidy(all), for (final o in others) _tidy(o)].where((s) => s.isNotEmpty);
    SpokenDeed? stop;
    Spoken? means(String s) {
      final got = _means(s, devices);
      if (got is! SpokenDeed || got.deed != Deed.stopScreen || screen) return got;
      stop ??= got;
      return null;
    }

    for (final s in ways) {
      if (means(s) case final got?) return got;
    }
    // Nothing yfme knows. It may only sound a little different.
    for (final s in ways) {
      for (final like in soundsLike(s, _alike)) {
        if (means(like) case final got?) return got;
      }
    }
    return stop ?? SpokenText(all);
  }

  static Spoken? _means(String s, Iterable<Device> devices) {
    for (final rule in _rules) {
      final m = rule.says.firstMatch(s);
      if (m == null) continue;
      final got = rule.means(_Said(m, devices));
      if (got != null) return got;
    }
    return null;
  }

  /// "Need to be" sounds like "need to buy", and is said as often.
  static final _alike = [
    for (final p in spokenPhrases)
      if (!p.contains('to buy')) Phrase(p),
  ];

  static final _hey = RegExp(
    r'^(?:(?:hey|hi|hello|yo|ok|okay|so|um|uh|oh|ah|well|alright|all right|right|yeah|yes|quick|quickly|now|just|and|please|yfme|y ?f ?me|why f me|'
    r"(?:can|could|would|will) you(?: please| just)*|i(?:'d| would) like (?:you )?to|i (?:want|need) (?:you )?to(?= (?!talk|go|be|get|buy))|i wanna|let's|let me|"
    r"go ahead and|help me(?: to)?(?= .)|you(?:'ll| will)|it will"
    r")\b[ ,.!]+(?=\S))*",
    caseSensitive: false,
  );

  /// `I need a timer` is `a timer`.
  static final _wish = RegExp(
    r"^(?:i(?:'m| am)? )?(?:gonna |going to )?(?:need|want|would like|'d like|get|got|have|give)(?: me)?(?: to (?:set|have|get|make|be))? "
    r'(?=(?:(?:a|an|another|new|the|quick) )*(?:reminder|alarm|timer|scan|photo|picture|selfie|note|reminded)\b)',
    caseSensitive: false,
  );
  static final _thanks = RegExp(
    r'(?:[ ,.]+(?:please|for me|thanks|thank you|thank you very much|real quick|really quick|quick|quickly|real fast|right away|asap|'
    r'ok|okay|will you|would you|can you|mate|man|bro|dude|buddy|yeah))+$',
    caseSensitive: false,
  );

  /// Without what is only polite, and without the marks at the end.
  static String _tidy(String s) {
    var x = s.replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ');
    x = x.replaceFirst(RegExp(r'[ .!?…]+$'), '');
    x = x.replaceFirst(_hey, '').replaceFirst(_thanks, '').replaceFirst(_wish, '');
    x = x.replaceFirst(RegExp(r'[ .!?…]+$'), '');
    return x.trim();
  }
}

/// Something that an @ in the chat's box does too.
final class SpokenAt extends Spoken {
  const SpokenAt(this.call);
  final AtCall call;

  /// The same as it is written, for the box, when nothing came of it. Empty when it had no words that could be lost.
  String get written => call.rest.isEmpty ? '' : '@${call.what.name} ${call.rest}';
}

/// A page to open.
final class SpokenPage extends Spoken {
  const SpokenPage(this.label, this.icon, this.path);
  final String label;
  final IconData icon;
  final String path;
}

/// Something to do that has no words of its own in the chat.
final class SpokenDeed extends Spoken {
  const SpokenDeed(this.deed, {this.rest = '', this.device});
  final Deed deed;
  final String rest;

  /// Which one is meant. Null for "ring my phone" when there is no other phone.
  final Device? device;
}

/// Only words. They go to the box, where they can be read before they are dropped.
final class SpokenText extends Spoken {
  const SpokenText(this.text);
  final String text;
}

enum Deed {
  undo('Remove the last one', Ph.trash),
  pin('Pin the last one', Ph.pushPin),
  lock('Lock', Ph.lockKey),
  paste('Paste', Ph.clipboardText),
  ring('Ring it', Ph.bellRinging),
  send('Send it', Ph.arrowUp),
  stopScreen('Stop recording', Ph.monitorPlay),
  pause('Pause everything', Ph.pause),
  resume('Go on', Ph.play),
  sum('A sum', Ph.calculator),
  help('What you can say', Ph.microphone),
  nothing('All right', Ph.x);

  const Deed(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// What is shown to somebody who asks what to say, each with its icon.
const spokenExamples = [
  (Ph.mapPin, 'Save my current location as home'),
  (Ph.navigationArrow, 'Take me home'),
  (Ph.car, 'Remember where I parked'),
  (Ph.bell, 'Remind me to call Mum tomorrow at 5'),
  (Ph.timer, 'Set a timer for 10 minutes'),
  (Ph.shoppingCart, 'Add milk and eggs to my shopping list'),
  (Ph.listChecks, 'Make a packing list with tent, torch and rope'),
  (Ph.notePencil, 'Take a note, the spare key is at Ana’s'),
  (Ph.coins, 'I spent 12.50 on lunch'),
  (Ph.scan, 'Start a scan'),
  (Ph.camera, 'Take a photo'),
  (Ph.monitorPlay, 'Record my screen'),
  (Ph.magnifyingGlass, 'Find the train ticket'),
  (Ph.clipboardText, 'Open my clipboard'),
  (Ph.calculator, 'What is 18 percent of 129'),
  (Ph.trash, 'Undo that'),
];

/// Tells the ear what is likely to be said, so that a few words are heard right.
final spokenHint = [
  for (final (_, say) in spokenExamples) '$say.',
  'Scan a QR code. Open settings. Set a reminder. Add it to my to-do list. Ring my phone.',
].join(' ');

/// How a command may begin (`…` behind it), end (`…` in front) or be as a whole. The ear leans towards these while it listens, and what
/// only sounds like one of them is taken for it.
const spokenPhrases = [
  'save my location',
  'save my current location',
  'save my current location as home',
  'save this place as home', //
  'save my location as home',
  'save my location as work',
  'set my location as work',
  'save this as home',
  'save this place',
  'save this spot',
  'mark this spot as home',
  'save where I am right now',
  'remember this place',
  'save my location as …',
  'save this place as …',
  'save this spot as …',
  'save this as …',
  'mark this spot as …',
  'drop a pin here',
  'drop a pin',
  'I parked here',
  'I parked my car here',
  'parked my car here',
  'remember where I parked',
  'remember where I parked the car',
  'save where my car is',
  "where's my car",
  'where is my car',
  'where did I park',
  'take me home',
  'take me to work',
  'take me to the car',
  'take me to …',
  'navigate home',
  'navigate to …',
  'directions home',
  'directions to work',
  'directions to …',
  'how do I get home',
  'how do I get to …',
  'remind me to …',
  'remind me to call …',
  'remind me in …',
  'remind me at …',
  'remind me about …',
  'remind me tomorrow …',
  'remind me when …',
  'set a reminder',
  'set a reminder for …',
  'set a reminder to …',
  'a reminder to …',
  'a reminder for …',
  "don't let me forget to …",
  'wake me up at …',
  'wake me up in …',
  'set an alarm for …',
  'an alarm for …',
  'set an alarm at …',
  'set a timer', 'set a timer for …', 'start a timer for …', 'timer for …',
  'schedule a meeting …',
  'add an event …',
  '… to my calendar',
  'open my shopping list',
  "what's on my shopping list",
  '… to my shopping list',
  '… to the shopping list',
  '… on my shopping list',
  '… on the shopping list',
  '… to my to-do list', '… to my list', 'we need to buy …', 'I need to buy …', 'need to buy …',
  'make a list …',
  'make a packing list …',
  'create a list …',
  'take a note',
  'take a note …',
  'make a note …',
  'make a note that …',
  'note to self …',
  'write this down …',
  'write down …',
  'start a scan',
  'scan this',
  'scan this document',
  'scan a document',
  'scan a QR code',
  'scan the QR code',
  'take a photo',
  'take a picture',
  'take a selfie',
  'open the camera',
  'record a video',
  'record a voice note',
  'record my voice',
  'start recording',
  'record my screen',
  'start a drawing',
  'I spent …',
  'I just spent …',
  'I paid …',
  'just paid …',
  'find my …',
  'find the …',
  'search for …',
  'look for …',
  'where is my …',
  'show me my reminders',
  'show me my photos',
  'show my receipts',
  'show my places',
  'show my files',
  'open my reminders',
  'open my clipboard',
  'open the clipboard',
  'open settings',
  'open the settings',
  'open backup',
  'open my library',
  'open the calendar',
  'open transfers',
  'open the recycle bin',
  'open my collections',
  'open the menu',
  'undo that',
  'undo',
  'delete that',
  'delete the last one',
  'pin that',
  'lock everything',
  'lock yfme',
  'paste',
  'save what I copied',
  'add a photo',
  'add a photo from my gallery',
  'add photos',
  'add a file',
  'add a contact',
  'ring my phone',
  'find my phone',
  'add a device',
  'never mind',
  'what can I say',
];

class _Said {
  const _Said(this._m, this.devices);
  final RegExpMatch _m;
  final Iterable<Device> devices;

  String operator [](int i) => (_m[i] ?? '').trim();

  /// Without `my`, `the` and the like at its start.
  String bare(int i) => this[i].replaceFirst(_articles, '').trim();
  static final _articles = RegExp('^(?:(?:my|the|our|a|an) )+', caseSensitive: false);

  /// The device that is called so, or the first of its kind.
  Device? device(int i) {
    String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^\p{L}\d]", unicode: true), '');
    final want = plain(bare(i));
    if (want.isEmpty) return null;
    for (final d in devices) {
      if (plain(d.name) == want) return d;
    }
    final kinds = _kinds[want];
    if (kinds == null) return null;
    // The one that hears it now comes first.
    final all = [
      for (final d in devices)
        if (kinds.contains(d.kind)) d,
    ]..sort((a, b) => (a.way == LinkWay.none ? 1 : 0) - (b.way == LinkWay.none ? 1 : 0));
    return all.firstOrNull;
  }
}

const _phones = {DeviceKind.android, DeviceKind.iphone};
const _computers = {DeviceKind.windows, DeviceKind.macos, DeviceKind.linux};
const _kinds = {
  'phone': _phones,
  'mobile': _phones,
  'cellphone': _phones,
  'android': {DeviceKind.android},
  'iphone': {DeviceKind.iphone},
  'ipad': {DeviceKind.ipad},
  'tablet': {DeviceKind.ipad},
  'computer': _computers,
  'laptop': _computers,
  'desktop': _computers,
  'pc': _computers,
  'mac': {DeviceKind.macos},
  'macbook': {DeviceKind.macos},
};

class _Rule {
  _Rule(String says, this.means) : says = RegExp(says, caseSensitive: false);
  final RegExp says;

  /// Null when it was not meant after all, and the next rule may try.
  final Spoken? Function(_Said) means;
}

/// What stands on shopping lists. `We need milk` is one, `we need time` is none.
final _food = RegExp(
  r'\b(?:milk|bread|eggs?|butter|cheese|water|coffee|tea|sugar|salt|pepper|rice|pasta|flour|oil|meat|chicken|beef|fish|ham|bacon|'
  r'apples?|bananas?|oranges?|lemons?|berries|strawberries|grapes|fruits?|veg(?:etable|gie)?s?|tomato(?:es)?|potato(?:es)?|onions?|garlic|'
  r'carrots?|salad|lettuce|cucumbers?|peppers|beans|cereal|oats|yogh?urt|cream|juice|beer|wine|soda|cola|snacks|chips|crisps|'
  r'chocolate|cookies|biscuits|cake|ice ?cream|honey|jam|sauce|ketchup|soup|nuts|groceries|food|dog food|cat food|toilet (?:paper|roll)|'
  r'paper towels|kitchen roll|tissues|napkins|soap|shampoo|conditioner|toothpaste|toothbrush(?:es)?|deodorant|detergent|washing powder|'
  r'washing up liquid|dish soap|bin bags|trash bags|nappies|diapers|wipes|batteries|light ?bulbs?|foil|candles)$',
  caseSensitive: false,
);

/// All of it can be bought.
bool _buys(String s) => _items(s).split(', ').every(_food.hasMatch);

/// Something with a time in it, as in `buy flowers tonight`.
final _hasTime = RegExp(
  r'\b(?:today|tonight|tomorrow|(?:mon|tues|wednes|thurs|fri|satur|sun)day|next (?:week|month|year)|in (?:the (?:morning|afternoon|evening)|'
  r'(?:\d+|an?|half an?|[a-z]+(?:[ -][a-z]+)?) (?:seconds?|minutes?|mins?|hours?|days?|weeks?|months?))|from now|noon|midnight|every (?:day|week|month|year|morning|evening|night)|'
  r'(?:at|by) (?:\d|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|half|quarter)|\d+ ?[ap]\.?m)\b',
  caseSensitive: false,
);

/// A time alone, as behind `alarm`.
final _isTime = RegExp(
  r'^(?:for |at )?(?:\d|(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|half|quarter|noon|midnight|tomorrow|tonight|every)\b)',
  caseSensitive: false,
);

/// What is done with a hand, for `to do fix the bike`.
const _tasks =
    'fix|call|buy|clean|email|text|pay|send|book|finish|check|wash|water|feed|walk|return|renew|cancel|order|print|sign|write|read|'
    'pack|pick|get|bring|make|take|find|ask|tell|visit|move|paint|repair|replace|charge|update|cook|study|practice|do|clear|sort|sell';

/// Something about a list, and nothing for it.
final _asked = RegExp(
  r"^(?:add|put|write|open|show|go|look|what|are|is|how|do|does|did|has|have|which|where|when|list|check|delete|remove|clear|tick|read|items?)\b",
  caseSensitive: false,
);

SpokenAt _at(At what, [String rest = '']) =>
    SpokenAt(AtCall(what, what == At.remind || what == At.timer ? clockIn(rest) : rest));

const _own = 'home|work|office|school|college|gym|hotel';

/// What stands in front of the camera.
const _seen = '(?:this|that|it|me|us|(?:(?:the|my|this) )[^ ]+)';
const _keep = 'save|keep|store|remember|mark|set|pin|add|drop|note|log';
const _make = 'make|create|start|begin|write|new|add|set|open|do|take';

/// `milk, eggs and bread` with commas only.
String _items(String s) => s
    .replaceAll(RegExp(r',? and (?:also )?', caseSensitive: false), ', ')
    .split(',')
    .map(
      (x) => x.trim().replaceFirst(
        RegExp('^(?:me |us )?(?:some |a |an |more )*', caseSensitive: false),
        '',
      ),
    )
    .where((x) => x.isNotEmpty)
    .join(', ');

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// `tomorrow at 5 to call Mum` as somebody writes it: `call Mum tomorrow at 5`.
String _reminder(String said) {
  var s = said;
  // "A reminder for 20 minutes to check the oven", and "in five", which are minutes.
  if (_far.firstMatch(s) case final m? when m[1] == null && m[2] == null) s = 'in $s';
  if (_few.hasMatch(s)) s = '$s minutes';
  final m = _timeFirst.firstMatch(s);
  return m == null ? s : '${m[2]} ${m[1]}'.trim();
}

/// `2 hours` is how far away the alarm is, and `2` is when it rings.
String _alarm(String when) {
  if (when.isEmpty) return 'Alarm';
  if (_far.firstMatch(when) case final m?) {
    return 'Alarm ${m[1] == null && m[2] == null ? 'in ' : ''}$when';
  }
  final named = RegExp(
    '^(?:at|in|on|tomorrow|tonight|today|this|next|every|(?:mon|tues|wednes|thurs|fri|satur|sun)day)\\b',
    caseSensitive: false,
  ).hasMatch(when);
  final timed = _isTime.hasMatch(when);
  return 'Alarm ${named || !timed ? '' : 'at '}$when';
}

/// A stretch of time at the beginning: `2 hours`, `in half an hour`, `an hour and a half from now`.
final _far = RegExp(
  r'^(in |after )?(?:(?:about|around) )?(?:\d[\d.,]*|an?|half|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|thirty|'
  r'forty|fifty|sixty|ninety)(?:[ -](?:an?|and|half|quarter|couple|few|of|one|two|three|four|five|six|seven|eight|nine))* ?'
  r'(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?|weeks?)\b(.*from now|.* later)?',
  caseSensitive: false,
);
final _few = RegExp(
  r'^in (?:\d+|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty|forty[ -]five|fifty|sixty)$',
  caseSensitive: false,
);

final _timeFirst = RegExp(
  r'^((?:(?:at|on|in|by|after|every|tomorrow|today|tonight|next|this|monday|tuesday|wednesday|thursday|friday|'
  r'saturday|sunday)\b).*?\d?.*?|(?:\S+ ){2,6}(?:from now|later)) (?:to|that says|saying|about) (?!\d)(.+)$',
  caseSensitive: false,
);

/// `2 hours cleaning` was spent, but it is no money.
final _spell = RegExp(
  r'^(?:\S+ )?\S+ (?:seconds?|minutes?|hours?|days?|weeks?|months?|years?|times|nights?)\b',
  caseSensitive: false,
);

/// From the most certain to the vaguest. The first one that fits is meant.
final _rules = [
  // ---- small talk with the microphone ----
  _Rule(
    r"^(?:help(?: me)?|commands|what (?:can|should|do) (?:i|you) (?:say|do|ask)|what are (?:the|my) (?:commands|options))$",
    (_) => const SpokenDeed(Deed.help),
  ),
  _Rule(
    r"^(?:never ?mind|cancel|cancel that|forget it|nothing|stop|stop listening)$",
    (_) => const SpokenDeed(Deed.nothing),
  ),

  // ---- the last thing ----
  _Rule(
    r'^(?:undo|scratch that|take (?:that|it) back|(?:delete|remove|undo|throw away|scrap) '
    r'(?:that|this|it|(?:the |my )?last (?:one|thing|note|drop)|what i just (?:said|saved|did))(?: one)?)$',
    (_) => const SpokenDeed(Deed.undo),
  ),
  _Rule(
    r'^pin (?:that|this|it|(?:the |my )?last (?:one|thing|note))(?: one)?$',
    (_) => const SpokenDeed(Deed.pin),
  ),
  _Rule(
    r'^lock(?: (?:yfme|y ?f ?me|everything|it|up|the app|now|(?:the |my )?hidden(?: things)?))*$',
    (_) => const SpokenDeed(Deed.lock),
  ),
  _Rule(
    r"^(?:paste(?: (?:it|that|this|here))*|(?:paste|save|drop|keep|add) (?:what i(?:'ve| have)?(?: just)? copied|"
    r'(?:my |the )?(?:last copy|clipboard)))$',
    (_) => const SpokenDeed(Deed.paste),
  ),

  // ---- the screen ----
  _Rule(
    r'^(?:stop|end|finish)(?: the| my)?(?: screen)? ?(?:recording|recorder|filming)?(?: (?:my |the )?screen)?$',
    (_) => const SpokenDeed(Deed.stopScreen),
  ),
  _Rule(
    r'^(?:start |begin )?(?:to )?(?:record|recording|film|filming|capture)(?: of)? (?:my |the |this )?screen$'
    r'|^(?:(?:start|begin|make) )?(?:a |the )?screen recording$',
    (_) => _at(At.screen),
  ),

  // ---- places ----
  _Rule(
    r"^(?:(?:save|remember|keep|note|mark|store) )?(?:that )?(?:where )?(?:i|we)(?:'ve| have)?(?: just)? parked"
    r'(?: (?:my|the|our) car)?(?: here)?(?: (.+))?$',
    (s) => _at(At.car, s[1]),
  ),
  _Rule(
    r'^(?:save|remember|keep|note|mark|store|pin) (?:where )?(?:my |the |our )?(?:car|parking)'
    r'(?: (?:spot|place|space|location))?(?: is| here| parked)*$',
    (_) => _at(At.car),
  ),
  _Rule(
    r"^(?:(?:i|we)(?:'ve| have)? )?(?:just )?parked (?:(?:my|the|our) )?(?:car )?(?:here|there)(?: (.+?))??[,.]?"
    r'(?: (?:so |and )?(?:save|remember|mark|keep|note) (?:it|this|that|where))?$',
    (s) => _at(At.car, s[1]),
  ),
  _Rule(
    r"^where(?: did (?:i|we) (?:park|leave)(?: (?:my|the|our) car)?|(?:'s| is)(?: my| the| our)? car(?: parked)?)$"
    r'|^find (?:my|the|our) car$',
    (_) => _at(At.way, 'car'),
  ),
  _Rule(
    '^(?:$_keep) (?:down )?(?:(?:my|the|this|our) )?(?:(?:current|exact) )?'
    r'(?:location|place|position|spot|address|where i am|where we are|here)(?: (?:here|now|right now))?'
    r'(?: (?:as|under|called|named|for|and call it) (.+))?$',
    (s) => _at(At.place, s.bare(1)),
  ),
  // "As" is easily missed, or heard as "is".
  _Rule(
    '^(?:$_keep) (?:(?:my|the|this) )?(?:current )?(?:location|place|position)(?: is| to| s)? (?:my |the )?($_own)\$',
    (s) => _at(At.place, s[1]),
  ),
  _Rule(
    '^(?:$_keep) (?:my |the )?($_own) (?:as|at|to) (?:(?:my|the|this) )?(?:current )?(?:location|place|position)\$',
    (s) => _at(At.place, s[1]),
  ),
  _Rule(
    '^(?:save|keep|remember|mark|set|take|call) (?:this|it|here|that) (?:as|at|is) (?:my |the )?($_own)\$',
    (s) => _at(At.place, s[1]),
  ),
  _Rule('^(?:this|here) is (?:my |the )?($_own)\$', (s) => _at(At.place, s[1])),
  _Rule(
    r"^(?:(?:i|we)(?:'m|'re| am| are)? )?(?:at|in) (.+?)[,.]? (?:so |and )?(?:save|remember|mark|keep|pin) (?:it|this|that|here)(?: place| spot| location)?$"
    r"|^(?:this|here|that)(?:'s| is) (.+?)[,.]? (?:so |and )?(?:save|remember|mark|keep|pin) (?:it|this|that|here)(?: place| spot| location)?$",
    (s) => _at(At.place, '${s.bare(1)}${s.bare(2)}'),
  ),
  _Rule(
    '^(?:$_own)[,:]? (?:is )?(?:here|this (?:place|spot))\$',
    (s) => _at(At.place, s._m[0]!.split(RegExp('[ ,:]')).first),
  ),
  _Rule(
    r'^(?:drop|set|put|save|add) (?:a |the )?pin(?: here)?(?: (?:called|named|as|for) (.+))?$',
    (s) => _at(At.place, s.bare(1)),
  ),

  // ---- timers before reminders, alarms are reminders ----
  _Rule(
    '^(?:$_make|put|run) (?:me )?(?:on )?(?:(?:a|an|the) )?(?:new )?(.*?) ?timer(?: (?:for |of |to |with )?(.*))?\$',
    (s) => _at(
      At.timer,
      [
        s[1],
        if (s[1].isNotEmpty && s[2].isNotEmpty) 'for',
        s[2],
      ].where((x) => x.isNotEmpty).join(' '),
    ),
  ),
  // The word before it is often lost: "the timer for ten minutes".
  _Rule(
    r'^(?:\S+ ){0,3}time[rs]? (?:for|of|to) (.+)$',
    (s) => _isTime.hasMatch(s[1]) && timerIn(s[1]) != null ? _at(At.timer, s[1]) : null,
  ),
  _Rule(r'^(?:a )?(.*?) ?timer(?: (?:for |of )?(.+))?$', (s) {
    final rest = '${s[1]} ${s[2]}'.trim();
    return rest.isEmpty || timerIn(rest) != null ? _at(At.timer, rest) : null;
  }),
  _Rule(
    r'^(?:(?:set|create|make|add|new|schedule|start|put|turn)(?: up| on)? (?:me )?)?(?:(?:a|an|another|new|my|the|up|on) )*alarm(?: clock)?'
    r'(?: (?:(?:for|at|to|on) (.*)))?$',
    (s) => _at(At.remind, _alarm(s[1])),
  ),
  _Rule(
    r'^(?:(?:set|create|make|add|put|turn)(?: up| on)? )?(?:(?:a|an|my|the) )*(?:wake up )?(?:alarm|wake up call)(?: clock)?(?: set)?(?: for| at)? (.+)$',
    (s) => _isTime.hasMatch(s[1]) || _far.hasMatch(s[1]) ? _at(At.remind, _alarm(s[1])) : null,
  ),
  _Rule(r'^wake me(?: up)?(?: (.+))?$', (s) => _at(At.remind, 'Wake up ${s[1]}'.trim())),
  _Rule(
    r'^(?:(?:i )?(?:want to|need to|have to|must|gotta|wanna) )?(?:wake|get) up ((?:at|by|in|after|tomorrow) .+)$',
    (s) => _hasTime.hasMatch(s[1]) ? _at(At.remind, 'Wake up ${s[1]}') : null,
  ),
  _Rule(
    r'^(?:set|create|make|add|new|schedule|start|put|give|write|get|send|leave)(?: up| in)? (?:me )?(?:(?:a|an|another|new|repeating|daily|weekly|the) )*'
    r'(?:reminder|notification|remainder)(?:[:,]? (?:(?:to|for|about|that|called|saying|of) )?(.*))?$'
    r'|^(?:(?:a|an|another|new|the) )*reminder(?:(?:[:,]| to| for| about| that) (.+))?$',
    (s) => _at(At.remind, _reminder('${s[1]}${s[2]}')),
  ),
  _Rule(
    r'^(?:reminder|(?:remember|remind)(?: me)? to|reminded (?:to|about|of|that)) (.+)$',
    (s) => _hasTime.hasMatch(s[1]) || !s._m[0]!.toLowerCase().startsWith('reminder')
        ? _at(At.remind, _reminder(s[1]))
        : null,
  ),
  _Rule(
    r"^(?:notify|alert|ping|nudge|warn) me(?:[:,]? (?:(?:to|that|about|of) )?(.+))?$",
    (s) => _at(At.remind, _reminder(s[1])),
  ),
  _Rule(
    r"^(?:remind me|(?:don't|do not) let me forget)(?:[:,]? (?:(?:to|that|about|of) )?(.+))?$",
    (s) => _at(At.remind, _reminder(s[1])),
  ),

  _Rule(
    r'^(.+?)[,.]* (?:(?:and|so) )?(?:please )?remind me(?: (?:about|of) (?:it|that|this))?$',
    (s) => s[1].contains(' ') ? _at(At.remind, s[1]) : null,
  ),

  // ---- the calendar, which is what stands under Remember ----
  _Rule(
    r'^(?:add|put|write|enter|save|note|mark|schedule)(?: down)? (.+) (?:to|on|in|into|onto) (?:my |the |our )?(?:calendar|agenda|schedule)$'
    r'|^(?:add|put)(?: this| it)? (?:to|on|in|into) (?:my |the |our )?calendar[:,]? (.+)$',
    (s) => _at(At.remind, _reminder('${s.bare(1)}${s.bare(2)}')),
  ),
  _Rule(
    r'^(?:schedule|book|arrange|plan|set|set up|create|add|make|put)(?: me)? (?:(?:a|an|the|my|our|new|another|weekly|daily) )*'
    r'((?:doctor.?s? |dentist |work |team |business |lunch |dinner |birthday )?(?:meetings?|appointments?|events?|interviews?|calendar (?:entry|event)))\b[:,]? ?(.*)$',
    (s) => _at(At.remind, '${_capital(s[1])} ${s[2]}'.trim()),
  ),
  _Rule(
    r'^(?:(?:schedule|arrange|plan)(?: me)? (?:(?:a|an|the|my|our) )*(.+)|(book .+))$',
    (s) => _hasTime.hasMatch('${s[1]}${s[2]}') ? _at(At.remind, '${s[1]}${s[2]}') : null,
  ),

  // ---- the shopping list, to-dos and lists ----
  // "The list" is the one for shopping, when what goes on it can be bought.
  _Rule(
    r'^(?:add|put|write|include) (.+?) (?:to|on|onto|in|into) (?:my |the |our )?list$',
    (s) => _at(_buys(s[1]) ? At.shopping : At.todo, _buys(s[1]) ? _items(s[1]) : s[1]),
  ),
  _Rule(
    r"^(?:(?:i|we) (?:still )?)?(?:need|need more|gotta get|have to get|need to get|need to pick up|pick up|get|get me|get some) (?!to )(.+)$",
    (s) => _buys(s[1]) ? _at(At.shopping, _items(s[1])) : null,
  ),
  // The word before what is added is often lost.
  _Rule(r'^(?:(?:i|and|at|had) )?(.+?) (?:to|on) (?:my|the) (shopping|grocery|to-? ?do) list$', (
    s,
  ) {
    if (_asked.hasMatch(s[1])) return null;
    return s[1].split(' ').length > 6
        ? null
        : s[2].toLowerCase().startsWith('to')
        ? _at(At.todo, s[1])
        : _at(At.shopping, _items(s[1]));
  }),
  _Rule(
    r'^(?:add|put|write) (.+?) (?:to|on|onto|in|into) (?:(?:my|the|our) )?(?:shopping|groceries|grocery|buying)(?: list)?$',
    (s) => _at(At.shopping, _items(s[1])),
  ),
  _Rule(
    r"^(?:(?:open|show me|show|go to|see|read|what(?:'s| is) on) )(?:(?:my|the|our) )?(?:shopping|grocery) list$"
    r'|^(?:my |the )?(?:shopping|grocery) list$',
    (_) => _at(At.shopping),
  ),
  _Rule(
    r"^(?:buy|(?:we(?:'re| are)|i(?:'m| am)) (?:out of|running (?:out of|low on))|(?:(?:we|i) )?(?:need|have|gotta|got) (?:to )?buy) (.+)$",
    (s) => _at(At.shopping, _items(s[1])),
  ),
  _Rule(
    r'^(?:add|put|write) (.+?) (?:to|on|onto|in|into) (?:(?:my|the|our|a) )?(?:to-? ?dos?|tasks?)(?: list)?$',
    (s) => _at(At.todo, s[1]),
  ),
  _Rule(
    r"^(?:(?:add|create|make|new|write) (?:(?:a|an|new) )*(?:to-? ?do|task)(?:[:,]| to| called)? |(?:to-? ?do|task)[:,] )"
    r'(?!lists?$)(.+)$',
    (s) => _at(At.todo, s[1]),
  ),
  _Rule(
    '^to-? ?do ((?:$_tasks) .+)\$',
    (s) => s[1].split(' ').length <= 7 ? _at(At.todo, s[1]) : null,
  ),
  _Rule('^(?:$_make)(?: me)? (?:(?:a|an|the|new) )*(.*?) ?(?:check ?)?list'
      r'(?: (?:called|named|for) (.+?))?(?:[:,]? (?:with|of|containing|saying) (.+))?$', (s) {
    final title = _capital(s[2].isEmpty ? s[1] : s.bare(2));
    final items = _items(s[3]);
    if (RegExp(r'^(?:shopping|grocery)$', caseSensitive: false).hasMatch(s[1])) {
      return _at(At.shopping, items);
    }
    // A list without anything on it opens, to be written.
    return _at(At.list, items.isEmpty ? '' : '${title.isEmpty ? '' : '$title: '}$items');
  }),

  // ---- small things that are kept ----
  _Rule(
    r"^(save |add |remember |keep |note |set |put )?(.+?)('s|s')? birthday(?: (?:is|on|as|for|in) (?:on )?(.+))?$",
    (s) =>
        s[1].isEmpty && s[3].isEmpty ||
            RegExp(
              r"^(?:a|an|new|the|it is|it's|happy|my|today)\b",
              caseSensitive: false,
            ).hasMatch(s[2])
        ? null
        : _at(At.birthday, '${s[2]} ${s[4]}'.trim()),
  ),
  _Rule(r'^(?:save|add|new|remember)(?: (?:a|new))* birthday$', (_) => _at(At.birthday)),
  _Rule(
    r"^(?:(?:i|we)(?:'ve| have)? )?(?:just )?(?:spent|paid) (.+)$",
    (s) => moneyIn(s[1]) == null || _spell.hasMatch(s[1]) ? null : _at(At.spent, s[1]),
  ),
  // "Twelve fifty on lunch": money without its name, and always for something.
  _Rule(r"^(?:(?:i|we)(?:'ve| have)? )?(?:just )?(?:spent|paid) (.+?) ((?:on|for) .+)$", (s) {
    final price = priceIn(s[1]);
    return price == null ? null : _at(At.spent, '$price ${s[2]}');
  }),
  _Rule(
    r'^(?:add|log|track|new|save|note)(?: (?:an?|my|new))* (?:expense|spending)(?:s)?(?:[:,]? (?:of |for )?(.+))?$',
    (s) => _at(At.spent, s[1]),
  ),
  _Rule(
    r'^(?:add|write|put) (.+) (?:to|in|into) (?:my |the )?(?:diary|journal)$'
    r'|^(?:dear diary[:, ]|(?:diary|journal)[:,]) *(.+)$'
    r'|^(?:write|add)(?: this| something)? (?:to|in|into) (?:my |the )?(?:diary|journal)(?:[:, ]+(.+))?$',
    (s) => _at(At.diary, '${s[1]}${s[2]}${s[3]}'),
  ),
  _Rule(
    r'^(?:save|keep|hide|add|write|new)(?: down)?(?: (?:a|new))* secret(?: note)?(?:(?:[:,]| that) (.+))?$',
    (s) => _at(At.secret, s[1]),
  ),
  _Rule(
    r'^(?:add|save|scan|new|keep)(?: (?:a|an|my|the|new))*(?: (.+?))? (?:loyalty|shop|store|membership|club|customer) card$',
    (s) => _at(At.card, s[1]),
  ),
  _Rule(
    r'^(?:save|add|keep|remember|share|note)(?: (?:a|the|my|our|this|new))* wi-? ?fi(?: network| password| code)?$',
    (_) => _at(At.wifi),
  ),
  _Rule(
    r'^(?:write|leave|send|make) (?:a |an )?(?:note|message|letter|word) (?:to|for) '
    r'(?:my future self|future me|me in the future|later|myself later)(?:[:, ]+(.+))?$',
    (s) => _at(At.later, s[1]),
  ),
  _Rule(
    '^(?:$_make|jot)(?: down)?(?: me)?(?: (?:a|an|new|quick|another))* note(?: down)?'
    r'(?:[:, ]+(?:(?:to self|that|saying|about|of|which says)\b[:, ]*)?(.+))?$',
    (s) => _at(At.note, s[1]),
  ),
  _Rule(
    r'^(?:note(?: to self| that| down)?[:,]? |(?:write|jot|put|take)(?: this| that| it)? down[:,]? |remember(?: that|[:,]) )(.+)$',
    (s) => _at(At.note, s[1]),
  ),

  // ---- the camera and the microphone ----
  _Rule(
    r'^(?:(?:start|open|do|make|read) )?(?:(?:a|to) )?(?:scan(?:ning)? )?(?:(?:a|an|the|this|that|my) )*(?:qr|q r|bar) ?-?code'
    r'(?: scanner| reader| scan)?$|^(?:scan|read) (?:(?:a|an|the|this|that|my) )*code$',
    (_) => _at(At.code),
  ),
  // Nothing else is called so, whatever was heard before it.
  _Rule(r'^(?:\S+ ){1,3}qr ?-?code$', (_) => _at(At.code)),
  _Rule(
    r'^(?:start|open|do|make|begin|new|take) (?:(?:a|the|an|new|to) )*scan(?:ner|ning)?(?: .+)?$|^(?:a )?scan(?: (?:a|an|the|this|that|these|it|my|some|in)(?: .+)?)?$',
    (_) => _at(At.scan),
  ),
  _Rule(
    '^(?:take|snap|shoot|make|capture)(?: me)?(?: (?:a|an|another|new|quick|some))* (?:photos?|pictures?|pics?|selfie|snapshot)(?: of $_seen)?\$'
    r'|^(?:open |start |use )?(?:(?:the|my) )?camera$'
    '|^(?:record|film|shoot|take|make|start)(?: (?:a|an|another|new|quick))* (?:video|film|clip)(?: of $_seen)?\$',
    (_) => _at(At.camera),
  ),
  _Rule(
    r'^(?:start |make |take |record |leave |begin |new )(?:(?:a|an|me|new|another) )*(?:voice|audio|sound)(?: ?(?:note|memo|message|recording))?$'
    r'|^(?:start |begin )?(?:record|recording)(?: (?:me|my voice|something|this|sound|audio))?$|^voice (?:note|memo)$',
    (_) => _at(At.voice),
  ),
  _Rule(
    r'^(?:(?:start|make|open|new|begin) )?(?:(?:a|an|new) )*(?:drawing|sketch|doodle|draw)(?: something| a picture)?$',
    (_) => _at(At.drawing),
  ),
  _Rule(
    r'^(?:add|pick|choose|attach|upload|import|drop|save|select|bring in|send)(?: me)?(?: (?:a|an|some|the|my|more|new))* '
    r'(photo|picture|image|video|film|file|document|pdf|folder|music|song|contact)s?(?: from (?:my |the |this )?(?:gallery|phone|computer|device|library|photos|files|downloads|contacts|camera roll))?$',
    (s) => _at(switch (s[1].toLowerCase()) {
      'photo' || 'picture' || 'image' => At.photos,
      'video' || 'film' => At.videos,
      'folder' => At.folder,
      'music' || 'song' => At.music,
      'contact' => At.contact,
      _ => At.files,
    }),
  ),

  // ---- other devices ----
  _Rule(
    r'^(?:ring|call|find|locate) ((?:(?:my|the) )?.+?)(?: ring)?$|^where(?:\x27s| is) ((?:(?:my|the) )?.+)$|^make ((?:(?:my|the) )?.+?) ring$',
    (s) {
      final n = [1, 2, 3].firstWhere((i) => s[i].isNotEmpty, orElse: () => 1);
      final d = s.device(n);
      if (d != null) return SpokenDeed(Deed.ring, device: d);
      final sort = _kinds.containsKey(s.bare(n).toLowerCase());
      return sort && s._m[0]!.toLowerCase().startsWith(RegExp('ring|make'))
          ? SpokenDeed(Deed.ring, rest: s.bare(n))
          : null;
    },
  ),
  _Rule(r'^(?:send|share|put|drop) (.+) (?:to|on) ((?:my |the )?[^,]+)$', (s) {
    final d = s.device(2);
    return d == null ? null : SpokenDeed(Deed.send, rest: s[1], device: d);
  }),
  _Rule(
    r'^(?:add|pair|connect|link|set up)(?: (?:a|an|my|the|another|new))* (?:device|phone|computer|tablet|laptop|pc|mac|macbook|ipad|iphone)$',
    (_) => const SpokenPage('Add a device', Ph.devices, '/pair'),
  ),
  _Rule(
    r'^(?:pause|stop|hold)(?: (?:all|everything|the|my))* ?(?:transfers?|downloads?|uploads?|syncing|sending|moving)$',
    (_) => const SpokenDeed(Deed.pause),
  ),
  _Rule(
    r'^(?:resume|continue|restart|go on with|start)(?: (?:all|everything|the|my))* ?(?:transfers?|downloads?|uploads?|syncing|sending|moving)$',
    (_) => const SpokenDeed(Deed.resume),
  ),

  // ---- pages ----
  _Rule(
    r"^(?:what do i have(?: to do)?|what(?:'s| is) (?:coming up|next|on)|what(?:'s| is) due)(?: (?:today|tomorrow|this week|next))?$",
    (_) => const SpokenPage('Remember', Ph.bell, '/remember'),
  ),
  _Rule(
    r"^(?:(?:open|show me|show|go to|take me to|see|view|bring up|check|what(?:'s| is) (?:on|in)) )?"
    r'(?:(?:my|the|all|all my|all the) )?([a-z -]+?)(?: page| screen| tab)?$',
    (s) => _page(s[1]),
  ),

  // ---- the way there ----
  _Rule(
    '^(?:go|head|drive|walk|get me|take me|bring me|navigate(?: me)?|guide me|directions?|route|way|how (?:do|can) (?:i|we) get)(?: back)?(?: to)?(?: (?:my|the))? ($_own|car|airport|station)\$',
    (s) => _at(At.way, s[1]),
  ),
  _Rule(
    r'^(?:take me|bring me|navigate(?: me)?|guide me|walk me|drive me|get me) (?:back )?to (.+)$'
    r'|^(?:(?:give|show|get)(?: me)? )?(?:the )?(?:directions?|way|route) (?:to )?(.+)$'
    r'|^how (?:do|can) (?:i|we) get to (.+)$',
    (s) => _at(At.way, '${s.bare(1)}${s.bare(2)}${s.bare(3)}'),
  ),

  // ---- sums ----
  _Rule(
    r"^(?:what(?:'s| is| are)|how much (?:is|are)|calculate|work out|convert|compute) (.*\d.*)$",
    (s) => SpokenDeed(Deed.sum, rest: _sum(s[1])),
  ),
  _Rule(r"^(?:what(?:'s| is| are)|how much (?:is|are)|calculate|work out|convert|compute) (.+)$", (
    s,
  ) {
    final x = _sum(figures(s[1]));
    return RegExp(r'^\d.*(?:[%*/+-]| (?:in|to) )').hasMatch(x)
        ? SpokenDeed(Deed.sum, rest: x)
        : null;
  }),

  // ---- everything that is there ----
  _Rule(
    r"^(?:find|search|search for|look for|look up|show|show me|where(?:'s| is| are)(?! (?:you|we|they|he|she|it)\b)|where did i (?:put|save|leave|keep))"
    r'(?: me)?(?: for)?(?: (?:my|the|all|a|an|all my|that))* (.+)$',
    (s) => _at(At.find, s.bare(1)),
  ),
];

String _sum(String s) {
  var x = s;
  for (final (say, sign) in const [
    (r' ?per ?cent\b', '%'),
    (r' (?:times|multiplied by|x) ', ' * '),
    (r' (?:plus) ', ' + '),
    (r' (?:minus|less) ', ' - '),
    (r' (?:divided by|over) ', ' / '),
  ]) {
    x = x.replaceAll(RegExp(say, caseSensitive: false), sign);
  }
  return x;
}

SpokenPage? _page(String said) {
  final s = said.toLowerCase().trim().replaceAll('-', ' ');
  for (final (names, label, icon, path) in _pages) {
    if (names.contains(s)) return SpokenPage(label, icon, path);
  }
  return null;
}

const _pages = [
  ({'settings', 'options', 'preferences'}, 'Settings', Ph.gearSix, '/settings'),
  ({'devices', 'other devices', 'phones', 'computers'}, 'Devices', Ph.devices, '/devices'),
  (
    {
      'clipboard',
      'copies',
      'copied things',
      'things i copied',
      'what i copied',
      'clipboard history',
    },
    'Clipboard',
    Ph.clipboardText,
    '/clipboard',
  ),
  (
    {
      'reminders',
      'reminder',
      'to dos',
      'todos',
      'to do list',
      'todo list',
      'tasks',
      'agenda',
      'alarms',
      'timers',
      'birthdays',
    }, //
    'Remember',
    Ph.bell,
    '/remember',
  ),
  ({'library'}, 'Library', Ph.squaresFour, '/library'),
  (
    {'photos', 'pictures', 'images', 'photo library', 'gallery'},
    'Photos',
    Ph.image,
    '/library?tab=photos',
  ),
  ({'reels', 'videos', 'films'}, 'Reels and videos', Ph.filmStrip, '/library?tab=reels'),
  ({'files', 'documents', 'folders'}, 'Files', Ph.file, '/library?tab=files'),
  ({'links', 'saved links', 'articles'}, 'Links', Ph.link, '/library?tab=links'),
  (
    {'voice notes', 'recordings', 'voice memos', 'memos'},
    'Voice',
    Ph.microphone,
    '/library?tab=voice',
  ),
  ({'collections'}, 'Collections', Ph.folder, '/collections'),
  (
    {'receipts', 'expenses', 'spending', 'what i spent'},
    'Receipts',
    Ph.receipt,
    '/collections/receipts',
  ),
  ({'tickets', 'bookings'}, 'Tickets and bookings', Ph.ticket, '/collections/tickets'),
  ({'codes'}, 'Codes', Ph.password, '/collections/codes'),
  ({'places', 'saved places', 'locations', 'map'}, 'Places', Ph.mapPin, '/collections/places'),
  ({'calendar', 'days', 'on this day'}, 'Days', Ph.calendarDots, '/days'),
  ({'transfers', 'downloads', 'uploads'}, 'Transfers', Ph.arrowsDownUp, '/transfers'),
  ({'storage', 'storage space', 'space'}, 'Storage', Ph.hardDrives, '/storage'),
  ({'rules', 'automations'}, 'Rules', Ph.lightning, '/rules'),
  ({'hidden', 'hidden things', 'secrets', 'hidden stuff'}, 'Hidden', Ph.eyeSlash, '/hidden'),
  (
    {
      'removed',
      'removed things',
      'trash',
      'bin',
      'deleted things',
      'history',
      'recycle bin',
      'past edits',
    },
    'Recycle bin',
    Ph.trash,
    '/history',
  ),
  ({'backup', 'backups'}, 'Backup', Ph.shieldCheck, '/backup'),
  ({'sites', 'websites', 'sign ins'}, 'Sites', Ph.globe, '/sites'),
  ({'extras'}, 'Extras', Ph.sparkle, '/extras'),
  ({'menu', 'main menu'}, 'Menu', Ph.squaresFour, '/menu'),
];
