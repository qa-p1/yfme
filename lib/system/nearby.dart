import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core_api.dart';
import '../core/log.dart';

// Computers find each other in the core. Phones have to ask their system, because an iPhone app may not send into the
// local network by itself, and because both systems save power that way.
//
// What is said comes from the core: `ask('near')` gives `{port, words}`, the same as `saying` in `rust/core/src/near.rs`.
// `words` holds `h`, the short mark of this device, and only while the pairing page is open also `p`, `id`, `name`, `kind`.
// What is heard goes back with `Near`. Nothing of it is ever written to the log.

/// Something another device says in the local network.
@immutable
class HeardService {
  const HeardService({
    required this.name,
    this.addresses = const [],
    this.port = 0,
    this.words = const {},
  });

  /// Only tells two announcements apart. It is new each time.
  final String name;
  final List<String> addresses;
  final int port;
  final Map<String, String> words;

  /// As the core's `near` takes it, or null when it is no yfme or has no address yet.
  Map<String, Object?>? toNear() {
    final h = words['h'] ?? '';
    final at = {for (final a in addresses) ?_plain(a)}.toList();
    if (h.isEmpty || port <= 0 || port > 65535 || at.isEmpty) return null;
    return {
      'h': h,
      'addrs': at,
      'port': port,
      for (final k in const ['id', 'name', 'kind']) k: ?words[k],
    };
  }

  /// The core reads plain addresses. One that holds only on a certain network card says nothing without its name.
  static String? _plain(String address) {
    final a = InternetAddress.tryParse(address.split('%').first);
    return a == null || a.isLoopback || a.type == InternetAddressType.IPv6 && a.isLinkLocal
        ? null
        : a.address;
  }
}

/// The system's own way to say something in the local network and to hear others.
abstract interface class NearbySystem {
  /// Says it until [quiet], in place of what was said before.
  Future<void> say(HeardService me);
  Future<void> quiet();

  /// Hears others until [deaf]. [onLost] gives the name of one that is gone. [onProblem]: it hears nothing any more.
  Future<void> listen({
    required ValueChanged<HeardService> onFound,
    required ValueChanged<String> onLost,
    required VoidCallback onProblem,
  });
  Future<void> deaf();
}

/// Null on computers, where the core does it. The app reads it once at its start and calls `start`.
final nearbyProvider = Provider<Nearness?>((ref) {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final near = Nearness(
    ref.watch(coreProvider),
    BonsoirNearby(),
    // Android lets it go on beside the app, and so other devices still find this one.
    staysInBackground: Platform.isAndroid,
  );
  ref.onDispose(() => near.stop().ignore());
  return near;
});

/// Says who this phone is and tells the core who else is there, while the app is in front.
class Nearness with WidgetsBindingObserver {
  Nearness(this._core, this._system, {this.staysInBackground = false});
  final CoreApi _core;
  final NearbySystem _system;
  final bool staysInBackground;

  /// The port can change with the network, and nobody tells.
  static const _every = Duration(seconds: 30);

  /// Several devices are found at once. The core hears of them together.
  static const _together = Duration(milliseconds: 200);

  final _heard = <String, HeardService>{};
  StreamSubscription<CoreEvent>? _events;
  Timer? _again;
  Timer? _tell;
  bool _runs = false;
  bool _listens = false;
  String _mine = '';
  (int, Map<String, String>)? _said;
  Future<void>? _last;
  String _told = '';

  Future<void> start() {
    if (_runs) return _last ?? Future.value();
    _runs = true;
    WidgetsBinding.instance.addObserver(this);
    // The pairing page opened or closed: only then does this phone say its name.
    _events = _core.events.where((e) => e is OfferChanged).listen((_) => _look().ignore());
    return _wake();
  }

  Future<void> stop() {
    if (!_runs) return _last ?? Future.value();
    _runs = false;
    WidgetsBinding.instance.removeObserver(this);
    _events?.cancel().ignore();
    return _sleep(quiet: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _sleep(quiet: !staysInBackground).ignore();
    } else if (state == AppLifecycleState.resumed) {
      _wake().ignore();
    }
  }

  /// One after the other: a system that still stops cannot start.
  Future<void> _then(Future<void> Function() what) {
    final before = _last;
    Future<void> next() async {
      await before;
      try {
        await what();
      } on Object catch (e) {
        // It is tried twice a minute. Once is enough to read.
        final code = failureOf(e).code;
        if (code != _told) Log.warn('nearby: $code');
        _told = code;
      }
    }

    return _last = next();
  }

  Future<void> _wake() {
    _again?.cancel();
    _again = Timer.periodic(_every, (_) => _wake().ignore());
    _look().ignore();
    return _then(() async {
      if (_listens || !_runs) return;
      _listens = true;
      try {
        await _system.listen(
          onFound: _found,
          onLost: (name) {
            if (_heard.remove(name) != null) _soon();
          },
          // The next look tries again.
          onProblem: () => _then(() async {
            _listens = false;
            await _system.deaf();
          }).ignore(),
        );
      } on Object {
        _listens = false;
        rethrow;
      }
    });
  }

  Future<void> _sleep({required bool quiet}) {
    _again?.cancel();
    _tell?.cancel();
    return _then(() async {
      if (_listens) {
        _listens = false;
        await _system.deaf();
      }
      // The core keeps the addresses it knows. Who is there is heard again on waking.
      _heard.clear();
      if (quiet && _said != null) {
        _said = null;
        await _system.quiet();
      }
    });
  }

  /// Says who this is, when that is not what is said already.
  Future<void> _look() => _then(() async {
    if (!_runs) return;
    final got = await _core.ask(const Ask('near'));
    final port = whole(got['port']);
    final words = {for (final e in object(got['words']).entries) e.key: str(e.value)};
    if (port <= 0 || words['h'] == null) return;
    final said = _said;
    if (said != null && said.$1 == port && mapEquals(said.$2, words)) return;
    if (said != null) await _system.quiet();
    _said = null;
    // A new name each time: nobody can follow this phone from one network to the next.
    _mine = _name();
    await _system.say(HeardService(name: _mine, port: port, words: words));
    _said = (port, words);
  });

  static String _name() {
    final r = Random.secure();
    return [for (var i = 0; i < 12; i++) r.nextInt(16).toRadixString(16)].join();
  }

  void _found(HeardService s) {
    if (s.name == _mine || s.words['h'] != null && s.words['h'] == _said?.$2['h']) return;
    if (s.toNear() == null) return;
    _heard[s.name] = s;
    _soon();
  }

  void _soon() {
    _tell?.cancel();
    _tell = Timer(_together, () {
      _core
          .run(Near([for (final s in _heard.values) s.toNear()!]))
          .then(
            (_) {},
            onError: (Object e) {
              Log.warn('nearby: the core took nothing: ${failureOf(e).code}');
            },
          )
          .ignore();
    });
  }
}

/// Bonjour on iPhones, network service discovery on Android. It holds Android's multicast lock itself while it searches.
class BonsoirNearby implements NearbySystem {
  static const type = '_yfme._udp';
  BonsoirBroadcast? _says;
  BonsoirDiscovery? _hears;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;

  @override
  Future<void> say(HeardService me) async {
    final b = _says = BonsoirBroadcast(
      printLogs: false,
      service: BonsoirService(name: me.name, type: type, port: me.port, attributes: me.words),
    );
    await b.initialize();
    await b.start();
  }

  @override
  Future<void> quiet() async {
    final b = _says;
    _says = null;
    if (b != null && b.isReady) await b.stop();
  }

  @override
  Future<void> listen({
    required ValueChanged<HeardService> onFound,
    required ValueChanged<String> onLost,
    required VoidCallback onProblem,
  }) async {
    final d = _hears = BonsoirDiscovery(printLogs: false, type: type);
    await d.initialize();
    void found(BonsoirService s) => onFound(
      HeardService(name: s.name, addresses: s.hostAddresses, port: s.port, words: s.attributes),
    );
    _events = d.eventStream!.listen(
      (e) {
        switch (e) {
          case BonsoirDiscoveryServiceFoundEvent(:final service):
            // Its address comes only when it is asked for.
            Future.sync(() => service.resolve(d.serviceResolver)).ignore();
          case BonsoirDiscoveryServiceResolvedEvent(:final service):
          case BonsoirDiscoveryServiceUpdatedEvent(:final service):
            found(service);
          case BonsoirDiscoveryServiceLostEvent(:final service):
            onLost(service.name);
          case _:
            break;
        }
      },
      onError: (Object e) {
        Log.warn('nearby: ${e.runtimeType}');
        onProblem();
      },
    );
    await d.start();
  }

  @override
  Future<void> deaf() async {
    _events?.cancel().ignore();
    _events = null;
    final d = _hears;
    _hears = null;
    if (d != null && d.isReady) await d.stop();
  }
}
