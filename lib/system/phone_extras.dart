import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/log.dart';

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
// `put {text?: String, picture?: String, files?: [String]}` → bool
//     Puts it on the phone's clipboard. `picture` and `files` are paths. Android hands them out through its `FileProvider`;
//     iPhones put the file's data on `UIPasteboard`. The app marks what it put there, so that `copied` below never tells it back.
//
// `secure {on: bool}` → null
//     `FLAG_SECURE` on Android; on iPhones a blurred view over the app while it is not in front.
//
// The keyboard and the widgets read the last 50 copies from `keyboard/copies.json` in the data folder, which the core writes
// after every copy (`keyboard_file` in `rust/core/src/clip/mod.rs`): never a hidden thing, never a secret. On iPhones the app
// copies it into the app group's container.
//
// ## What the phone tells
//
// `copied {text?, picture?, files?, app?, secret?}`: read by the tile, the bubble, the keyboard or the paste button. The same map
//     as `TakeCopy`; `secret` is Android's `EXTRA_IS_SENSITIVE`. `picture` is a PNG at a path that may be taken away.
// `code {code: String}`: a one-time code came in a text message. Only the code, never the message.
// `pasted {}`: the keyboard pasted the first of several in order; the next one is due.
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
    'yfme may not see text messages. It reads only the code, and only on this phone.',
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

  late final StreamController<PhoneSays> _says = StreamController<PhoneSays>.broadcast(
    onListen: () => channel.setMethodCallHandler((call) async {
      final a = object(call.arguments);
      final said = switch (call.method) {
        'copied' => PhoneCopied(a),
        'code' => PhoneCode(str(a['code'])),
        'pasted' => const PhonePasted(),
        'open' => PhoneOpens(str(a['route'])),
        _ => null,
      };
      if (said != null) _says.add(said);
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

/// Hands what the phone tells to the core. The app starts it once. [open] gets the addresses, [next] is
/// `PasteOrder.next`.
StreamSubscription<PhoneSays> followPhone(
  PhoneExtras phone,
  CoreApi core, {
  required void Function(String route) open,
  required String? Function() next,
}) => phone.says.listen((s) async {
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
      case PhoneOpens(:final route):
        if (route.startsWith('/')) open(route);
    }
  } on Object catch (e) {
    Log.error('phone: what it told was not taken', e);
  }
});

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
