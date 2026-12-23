import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// What this device is connected with, and how full it is.
@immutable
class Surroundings {
  const Surroundings({
    this.network = true,
    this.wifi = true,
    this.battery = 100,
    this.charging = true,
  });

  final bool network;

  /// Wi-Fi or a cable: what costs nothing.
  final bool wifi;
  final int battery;
  final bool charging;

  Around get command => Around(wifi, battery, charging);

  @override
  bool operator ==(Object other) =>
      other is Surroundings &&
      other.network == network &&
      other.wifi == wifi &&
      other.battery == battery &&
      other.charging == charging;
  @override
  int get hashCode => Object.hash(network, wifi, battery, charging);
}

abstract interface class Senses {
  Future<Surroundings> look();

  /// Something may be different now.
  Stream<void> get changes;
}

/// A desktop without a battery, or without the service that tells about the network, counts as plugged in and connected.
class SystemSenses implements Senses {
  final _net = Connectivity();
  final _battery = Battery();

  /// On Linux both are asked over the system's bus. In a container, and on systems without it, there is none, and the
  /// packages would throw where nobody can catch it.
  static final bool _there =
      !Platform.isLinux ||
      (Platform.environment['DBUS_SYSTEM_BUS_ADDRESS'] ?? '').isNotEmpty ||
      const [
        '/var/run/dbus/system_bus_socket',
        '/run/dbus/system_bus_socket',
      ].any((p) => FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound);

  /// A bus without the service that is asked for may never answer.
  static const _most = Duration(seconds: 3);

  @override
  Future<Surroundings> look() async {
    if (!_there) return const Surroundings();
    var net = const [ConnectivityResult.other];
    try {
      net = await _net.checkConnectivity().timeout(_most);
    } on Object catch (e) {
      Log.info('around: the network says nothing: ${e.runtimeType}');
    }
    var (level, charging) = (100, true);
    try {
      level = await _battery.batteryLevel.timeout(_most);
      charging = switch (await _battery.batteryState.timeout(_most)) {
        BatteryState.discharging => false,
        _ => true,
      };
    } on Object catch (e) {
      Log.info('around: the battery says nothing: ${e.runtimeType}');
    }
    // Some computers without a battery say 0.
    if (charging && level <= 0) level = 100;
    return Surroundings(
      network: isConnected(net),
      wifi: isFree(net),
      battery: level.clamp(0, 100),
      charging: charging,
    );
  }

  @override
  Stream<void> get changes => Stream.multi((c) {
    if (!_there) return;
    final subs = [
      for (final s in <Stream<Object?>>[_net.onConnectivityChanged, _battery.onBatteryStateChanged])
        s.listen((_) => c.add(null), onError: (Object _) {}),
    ];
    c.onCancel = () async {
      for (final s in subs) {
        await s.cancel();
      }
    };
  });
}

bool isConnected(List<ConnectivityResult> net) => net.any((n) => n != ConnectivityResult.none);

/// A VPN stands beside what it runs over. Alone it says nothing, so only a phone's own network counts as one that costs.
bool isFree(List<ConnectivityResult> net) =>
    net.contains(ConnectivityResult.wifi) ||
    net.contains(ConnectivityResult.ethernet) ||
    isConnected(net) && !net.contains(ConnectivityResult.mobile);

/// Tells the core about the network and the battery whenever they change, so that big files wait for Wi-Fi and nothing
/// long runs on the last percent.
class Watching {
  Watching(
    this._core,
    this._senses, {
    this._onBack,
    this.every = const Duration(minutes: 5),
    this.still = const Duration(milliseconds: 400),
  });

  final CoreApi _core;
  final Senses _senses;

  /// The network is there again.
  final VoidCallback? _onBack;

  /// The system tells when charging begins, but not each percent.
  final Duration every;

  /// Changes come in a bunch when a network goes and the next one comes.
  final Duration still;

  Surroundings? _was;
  StreamSubscription<void>? _sub;
  Timer? _timer;
  Timer? _soon;

  Future<void> start() async {
    _sub = _senses.changes.listen((_) {
      _soon?.cancel();
      _soon = Timer(still, () => look().ignore());
    });
    _timer = Timer.periodic(every, (_) => look().ignore());
    await look();
  }

  Future<void> look() async {
    final now = await _senses.look();
    final was = _was;
    if (now == was) return;
    _was = now;
    await _core.run(now.command);
    if (was != null && !was.network && now.network) _onBack?.call();
  }

  Future<void> dispose() async {
    _timer?.cancel();
    _soon?.cancel();
    await _sub?.cancel();
  }
}
