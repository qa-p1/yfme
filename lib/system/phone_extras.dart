import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'keyboard.dart';
import 'widgets.dart';

// Everything a phone adds that no package does: the bubble, the tile, codes from text messages, the keyboard, pictures on the
// clipboard. All of it goes over ONE method channel, `yfme/phone`, written in Kotlin (`MainActivity` and the classes beside
// it) and in Swift (`Runner`). Computers have no such channel.
//
// ## What Dart asks
//
// `state` → `{bubble: S, tile: S, codes: S, background: S, keyboard: S}`; what a phone has not is left out.
//     `S` is `{on: bool, missing: String?}`. `missing` is one of the words of [Missing] below, or null. It asks nobody anything.
//
// `turn {what: 'bubble'|'tile'|'codes'|'background', on: bool}` → `S`
//     Turning on asks the system's own question first and waits for the answer, then starts the thing:
//     - `bubble`: `SYSTEM_ALERT_WINDOW` (its settings page), then the overlay service. Without it: `overlay`.
//     - `tile`: `StatusBarManager.requestAddTileService` from Android 13 on; before that `tile_by_hand`. Off: disables the
//       `PasteTile` component, which also takes it out of the panel.
//     - `codes`: `RECEIVE_SMS`, then the `CodesReceiver` component. Refused: `sms`. No SIM and no telephony: `no_sim`.
//     - `background`: `POST_NOTIFICATIONS`, then the foreground service, then "ignore battery optimisations". Refused:
//       `notifications` (it stays off) or `battery` (it is on, but Android may stop it).
//     It must go on by itself after a restart of the phone: Kotlin keeps in its own preferences what is on.
//
// `settings {what: 'keyboard'|'overlay'|'sms'|'notifications'|'battery'|'app'}` → null
//     Opens that page of the system's settings. iPhones know only the app's own page, which has Keyboards in it.
//
// `put {text?: String, html?: String, picture?: String, files?: [String], say?: String, follow?: bool}` → bool
//     Puts it on the phone's clipboard. `say` is one sentence that the bubble shows. `follow` is a copy that came by itself: an
//     iPhone then leaves alone what the person copied since yfme was last open, and answers false. `picture` and `files` are paths. Android hands them out through its `FileProvider`;
//     iPhones put the file's data on `UIPasteboard`. The app marks what it put there, so that `copied` below never tells it back.
//
// `read {}` → `{text?, html?, picture?, files?}` or null
//     What is on the clipboard now, also what yfme put there, for "Paste". Only while yfme is in front.
//
// `watch {on: bool}` → null
//     Whether copies made on this phone go into the chat at all: Clipboard, "Watch what I copy", and only once there is a chat.
//
// `group {}` → String?
//     The name of the iPhone's app group, or null when the tool that installed yfme made none.
//
// `places {places: [{thing, id, tag, lat, lon, metres, leaving, title, name}]}` → bool
//     The reminders at places that the phone watches by itself, all of them each time. False when it does not: then Dart looks where
//     the phone is. An iPhone rings by itself, because Dart does not run then, with the same `id` and `tag` as Dart would.
//
// `lists {}` → null
//     iPhones: the files of the keyboard changed, bring them into the app group.
//
// `view {path: String}` → 'done' | 'gone' | 'no_app'
//     Android: opens a file in the app the person has for it.
//
// `outside {what: 'at'|'pick'|'forget'}` → map or null
//     Android: `{folder, sees, writes}`: the phone's Documents, whether yfme may read what others wrote there, and whether it may
//     write its own files there without being asked. iPhones: `{folder}` of the folder the person picked, `{gone: true}` when it
//     cannot be reached any more, null when none was picked. `pick` lets the person pick it. `forget` lets go of it.
//
// `recorded {}` → null
//     iPhones: gives the sound back after the microphone was used.
//
// `secure {on: bool}` → null
//     `FLAG_SECURE` on Android; on iPhones a blurred view over the app while it is not in front.
//
// The keyboard reads the last 50 copies from `keyboard/copies.json` in the data folder, which the core writes after every copy
// (`keyboard_file` in `rust/core/src/clip/mod.rs`), and `keyboard/reels.json` from `keyboard.dart`: never a hidden thing, never a
// secret. On iPhones the app copies both into the app group's container. The widgets get theirs from `widgets.dart`.
//
// ## What the phone tells
//
// `copied {text?, picture?, files?, app?, secret?}`: read by the tile, the bubble, the keyboard or the paste button. The same map
//     as `TakeCopy`; `secret` is Android's `EXTRA_IS_SENSITIVE`. `picture` is a PNG at a path that may be taken away.
// `code {code: String}`: a one-time code came in a text message. Only the code, never the message.
// `pasted {}`: the keyboard pasted the first of several in order; the next one is due.
// `place {thing: String, inside: bool, rang?: bool}`: the phone came to a place of `places`, or left it. With `rang` it said so itself.
// `stay {on: bool}`: "Stop" on the quiet notification was pressed.
// `whole {id: String}` → String?: the keyboard has only the beginning of a long copy and wants all of it.
// `open {route: String}`: a widget, the tile or the bubble was tapped: `/drop`, `/search`, `/voice` and so on.
//
// Before Dart listens, the phone keeps what it has to tell, at most 50, and sends it after the first `state`.

/// What can be switched on.
enum Extra { bubble, tile, codes, background, keyboard }

/// Why something is not on, and what helps.
enum Missing {
  overlay('Android asks first: allow “Display over other apps” for yfme.', 'Allow it'),
  tileByHand('Pull down the top panel, tap the pencil and drag “yfme” into it.', null),
  sms(
    'yfme may not see text messages. It reads only the code, and only on this phone. If Android refuses, open '
        'yfme’s page in its settings, tap the three dots and allow restricted settings first.',
    'Allow it',
  ),
  noSim('This phone gets no text messages.', null),
  notifications('Android wants a quiet notification for this. Allow yfme to show it.', 'Allow it'),
  battery('It works, but Android may stop it to save power.', 'Let it run'),
  fullAccess(
    'It is on, but shows no copies before “Allow Full Access” is on.',
    'Open the settings',
  ),
  unknown('This phone did not allow it.', 'Open the settings');

  const Missing(this.text, this.fix);

  /// One sentence for the row.
  final String text;

  /// What the button says, when there is one.
  final String? fix;

  String get code => switch (this) {
    tileByHand => 'tile_by_hand',
    noSim => 'no_sim',
    fullAccess => 'full_access',
    _ => name,
  };

  /// The page of the settings that helps.
  String get page => switch (this) {
    overlay || sms || notifications || battery => name,
    fullAccess => 'keyboard',
    _ => 'app',
  };

  static Missing? of(Object? code) =>
      code is! String ? null : values.where((m) => m.code == code).firstOrNull ?? unknown;
}

class ExtraState {
  const ExtraState({this.on = false, this.missing});
  factory ExtraState.of(Object? j) =>
      ExtraState(on: yes(object(j)['on']), missing: Missing.of(object(j)['missing']));
  final bool on;
  final Missing? missing;
}

/// Something the phone tells by itself.
sealed class PhoneSays {
  const PhoneSays();
}

final class PhoneCopied extends PhoneSays {
  const PhoneCopied(this.copied);
  final Map<String, Object?> copied;
}

final class PhoneCode extends PhoneSays {
  const PhoneCode(this.code);
  final String code;
}

final class PhonePasted extends PhoneSays {
  const PhonePasted();
}

/// The phone came to a place it watches, or left it.
final class PhonePlace extends PhoneSays {
  const PhonePlace(this.thing, {required this.inside, this.rang = false});
  final String thing;
  final bool inside;

  /// The phone has shown the reminder already.
  final bool rang;
}

/// "Stop" on the quiet notification.
final class PhoneStay extends PhoneSays {
  const PhoneStay({required this.on});
  final bool on;
}

final class PhoneOpens extends PhoneSays {
  const PhoneOpens(this.route);
  final String route;
}

/// What a phone adds to yfme.
abstract interface class PhoneExtras {
  /// Android and iPhone. A computer has none of it.
  bool get can;

  /// What is on. A thing this phone does not have is not in it.
  Future<Map<Extra, ExtraState>> state();
  Future<ExtraState> turn(Extra what, {required bool on});
  Future<void> settings(String page);

  /// What `CopyThing` gave, on the clipboard: text, a picture or files. False when it did not work.
  Future<bool> put(Map<String, Object?> copy);

  /// Shows nothing in the app switcher, and allows no screenshots on Android.
  Future<void> secure({required bool on});
  Stream<PhoneSays> get says;
}

final phoneExtrasProvider = Provider<PhoneExtras>((ref) => PhoneChannel());

class PhoneChannel implements PhoneExtras {
  PhoneChannel({bool? can}) : can = can ?? (Platform.isAndroid || Platform.isIOS);

  static const channel = MethodChannel('yfme/phone');

  @override
  final bool can;

  Future<T?> _ask<T>(String what, [Map<String, Object?> args = const {}]) async {
    if (!can) return null;
    try {
      return await channel.invokeMethod<T>(what, args);
    } on MissingPluginException {
      Log.warn('phone: $what is not there');
    } on PlatformException catch (e) {
      Log.error('phone: $what', e);
    }
    return null;
  }

  @override
  Future<Map<Extra, ExtraState>> state() async {
    final all = await _ask<Map<Object?, Object?>>('state') ?? const {};
    return {
      for (final e in Extra.values)
        if (all[e.name] is Map) e: ExtraState.of(all[e.name]),
    };
  }

  @override
  Future<ExtraState> turn(Extra what, {required bool on}) async {
    final s = await _ask<Map<Object?, Object?>>('turn', {'what': what.name, 'on': on});
    return s == null ? const ExtraState(missing: Missing.unknown) : ExtraState.of(s);
  }

  @override
  Future<void> settings(String page) => _ask<void>('settings', {'what': page});

  @override
  Future<bool> put(Map<String, Object?> copy) async => await _ask<bool>('put', copy) ?? false;

  @override
  Future<void> secure({required bool on}) => _ask<void>('secure', {'on': on});

  /// What is on the clipboard now, for "Paste". Null when nothing is, or when nobody can tell.
  Future<Map<String, Object?>?> read() async {
    final got = await _ask<Map<Object?, Object?>>('read');
    return got == null ? null : object(got);
  }

  /// False when the phone does not watch places by itself.
  Future<bool> places(List<Map<String, Object?>> all) async =>
      await _ask<bool>('places', {'places': all}) ?? false;

  /// Opens a file in the app that this Android phone has for it: `done`, `gone` or `no_app`.
  Future<String?> view(String path) => _ask<String>('view', {'path': path});

  /// The folder outside of the app: `at`, or on an iPhone `pick`, `folder`, `enter` and `forget`.
  Future<Map<String, Object?>?> outside(String what) async {
    final got = await _ask<Map<Object?, Object?>>('outside', {'what': what});
    return got == null ? null : object(got);
  }

  /// Lets an iPhone's person pick a folder: for the copy of the chat, or for everything else. Null when they picked none. Throws
  /// `folder_held` when nothing was picked where "Open" may do nothing, and `folder_failed` when the iPhone does not let yfme in.
  Future<String?> pickFolder({bool copy = false}) async {
    final got = await outside(copy ? 'pick' : 'folder');
    if (yes(got?['held'])) throw const AppFailure('folder_held');
    if (yes(got?['failed'])) throw const AppFailure('folder_failed');
    final folder = str(got?['folder']);
    return folder.isEmpty ? null : folder;
  }

  /// The folder that was picked for something else is the one for the copy from now on.
  Future<bool> adopt(String folder) async =>
      await _ask<bool>('outside', {'what': 'adopt', 'folder': folder}) ?? false;

  /// Lets yfme into the picked folders again. Those that have another path since then: before and now.
  Future<Map<String, String>> enterFolders() async => {
    for (final MapEntry(:key, :value) in (await outside('enter') ?? const {}).entries)
      key: str(value),
  };

  /// A recording is over: an iPhone may play as before, and other apps go on.
  Future<void> recorded() => _ask<void>('recorded');

  /// The files of the keyboard changed.
  Future<void> lists() => _ask<void>('lists');

  /// Something is being written, so an iPhone's offer to send what was copied goes out of the way.
  Future<void> writing() async {
    if (Platform.isIOS) await _ask<void>('writing');
  }

  /// Whether the phone's own copies are wanted.
  Future<void> watch({required bool on}) => _ask<void>('watch', {'on': on});

  /// The app group of an iPhone, if it has one.
  Future<String?> group() async => Platform.isIOS ? await _ask<String>('group') : null;

  /// Gives the whole text of a copy.
  static Future<String?> Function(String id)? whole;

  /// One for all, because a channel tells only one.
  static final StreamController<PhoneSays> _says = StreamController<PhoneSays>.broadcast(
    onListen: () => channel.setMethodCallHandler((call) async {
      final a = object(call.arguments);
      if (call.method == 'whole') return whole?.call(str(a['id']));
      final said = switch (call.method) {
        'copied' => PhoneCopied(a),
        'code' => PhoneCode(str(a['code'])),
        'pasted' => const PhonePasted(),
        'place' => PhonePlace(str(a['thing']), inside: yes(a['inside']), rang: yes(a['rang'])),
        'stay' => PhoneStay(on: yes(a['on'])),
        'open' => PhoneOpens(str(a['route'])),
        _ => null,
      };
      if (said != null) _says.add(said);
      return null;
    }),
    onCancel: () => channel.setMethodCallHandler(null),
  );

  @override
  Stream<PhoneSays> get says => _says.stream;
}

/// What is still to be pasted in order on a phone, the first one being on its clipboard now.
final pasteOrderProvider = NotifierProvider<PasteOrder, List<String>>(PasteOrder.new);

class PasteOrder extends Notifier<List<String>> {
  @override
  List<String> build() => const [];
  void start(List<String> ids) => state = [...ids];

  /// The first one was pasted. Gives the next, or null after the last.
  String? next() {
    if (state.isNotEmpty) state = state.sublist(1);
    return state.firstOrNull;
  }
}

/// Hands what the phone tells to the core, and brings to the phone what its own parts need: copies from other devices onto its
/// clipboard, the lists of the keyboard, and the widgets. The app starts it once. [open] gets the addresses, [next] is
/// `PasteOrder.next`.
StreamSubscription<PhoneSays> followPhone(
  PhoneExtras phone,
  CoreApi core, {
  required void Function(String route) open,
  required String? Function() next,
}) {
  final real = phone is PhoneChannel;
  final beside = <Future<void> Function()>[
    FollowClip(core, phone).stop,
    if (real) KeyboardLists(core, changed: phone.lists).stop,
    if (real) PhoneWidgets(core, group: phone.group).stop,
    if (real)
      core.states
          .map((s) => s.setUp && s.on('clip_watch'))
          .distinct()
          .listen((on) => phone.watch(on: on).ignore())
          .cancel,
  ];
  if (real) {
    PhoneChannel.whole = (id) async {
      try {
        final got = await core.run(CopyThing(id));
        return object(got['copy'])['text'] as String?;
      } on Object catch (e) {
        Log.error('phone: a long copy', e);
        return null;
      }
    };
  }
  final out = StreamController<PhoneSays>();
  final sub = phone.says.listen(out.add);
  out.onCancel = () async {
    PhoneChannel.whole = null;
    await sub.cancel();
    for (final stop in beside) {
      await stop();
    }
  };
  // Only after this does the phone tell what it kept.
  if (real) phone.state().ignore();
  return out.stream.listen((s) => _heard(phone, core, s, open: open, next: next).ignore());
}

Future<void> _heard(
  PhoneExtras phone,
  CoreApi core,
  PhoneSays s, {
  required void Function(String route) open,
  required String? Function() next,
}) async {
  try {
    switch (s) {
      case PhoneCopied(:final copied):
        await core.run(TakeCopy(copied));
      case PhoneCode(:final code):
        await _code(core, code);
      case PhonePasted():
        await core.run(const NextCopy());
        final id = next();
        if (id == null) return;
        final got = await core.run(CopyThing(id));
        await phone.put(object(got['copy']));
      case PhonePlace():
        // `Notify` listens for these itself.
        break;
      case PhoneStay(:final on):
        await core.run(Setting('background', on));
      case PhoneOpens(:final route):
        if (route.startsWith('/')) open(route);
    }
  } on Object catch (e) {
    Log.error('phone: what it told was not taken', e);
  }
}

/// Puts what was copied on another device on this phone's clipboard. Android takes it at any time, an iPhone when yfme is open.
class FollowClip {
  FollowClip(this._core, this._phone) {
    // What was copied before yfme started is old news, and may be older than what was copied here since.
    _had = _core.now.clip?.thing;
    _sub = _core.states.listen((s) => _look(s).ignore());
  }

  final CoreApi _core;
  final PhoneExtras _phone;
  late final StreamSubscription<CoreState> _sub;
  String? _had;

  Future<void> _look(CoreState s) async {
    final clip = s.clip;
    if (clip == null || clip.thing.isEmpty || clip.thing == _had) return;
    _had = clip.thing;
    if (clip.by == s.me.id || !s.on('clip_watch')) return;
    // Several in order wait there for their turn.
    if (clip.order > 0) return;
    try {
      final got = await _core.run(CopyThing(clip.thing));
      await _phone.put({...object(got['copy']), 'say': _say(s, clip), 'follow': true});
    } on AppFailure catch (e) {
      // A large file comes when it is pasted.
      Log.info('phone: a copy stays where it is: ${e.code}');
    }
  }

  static String _say(CoreState s, ClipNow clip) {
    final from = s.devices.where((d) => d.id == clip.by).firstOrNull?.name ?? 'Another device';
    final words = clip.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (words.isEmpty) return '$from copied ${clip.clip == 'picture' ? 'a picture' : 'a file'}';
    return '$from copied “${words.length > 60 ? '${String.fromCharCodes(words.runes.take(60))}…' : words}”';
  }

  Future<void> stop() => _sub.cancel();
}

/// A one-time code goes to the computers and is gone from the chat after an hour.
Future<void> _code(CoreApi core, String code) async {
  if (!core.now.on('codes_to_pc') || !RegExp(r'^\w{4,10}$').hasMatch(code)) return;
  await core.drop(
    Drop(
      kind: 'clip',
      text: code,
      until: const Duration(hours: 1),
      more: {
        'clip': 'text',
        'facts': [
          {'f': 'code', 'v': code},
        ],
      },
    ),
  );
}
