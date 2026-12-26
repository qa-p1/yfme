import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:workmanager/workmanager.dart';

import '../core/core_api.dart';
import '../core/log.dart';

/// How a phone lets yfme go on while another app is in front.
abstract interface class Staying {
  /// Android: a quiet notification, and with it yfme stays connected.
  bool get canStay;

  /// Throws nothing: a phone that refuses only wakes yfme now and then.
  Future<bool> stay({required bool on});

  /// Every 15 minutes or so, when the system likes.
  Future<void> nowAndThen({required bool on});
}

/// The system needs functions that it can call in an engine of its own. The app gives them.
class SystemStaying implements Staying {
  SystemStaying({required this.service, required this.wake});

  /// Runs while the notification is there.
  final void Function() service;

  /// Runs now and then.
  final void Function() wake;

  /// The same as in `ios/Runner/Info.plist`.
  static const task = 'io.github.qap1.yfme.catchup';

  bool _ready = false;

  @override
  bool get canStay => defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> stay({required bool on}) async {
    if (!canStay) return false;
    try {
      if (!on) {
        if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
        return false;
      }
      if (await FlutterForegroundTask.isRunningService) return true;
      _describe();
      final r = await FlutterForegroundTask.startService(
        serviceId: 71,
        serviceTypes: [ForegroundServiceTypes.connectedDevice],
        notificationTitle: 'yfme stays connected',
        notificationText: 'What you drop elsewhere comes right away',
        callback: service,
      );
      return r is ServiceRequestSuccess;
    } on Object catch (e) {
      Log.error('background: staying', e);
      return false;
    }
  }

  static void _describe() => FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'staying',
      channelName: 'Staying connected',
      channelDescription: 'Shows that yfme is reachable for your other devices',
      channelImportance: NotificationChannelImportance.MIN,
      priority: NotificationPriority.MIN,
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      autoRunOnBoot: true,
      autoRunOnMyPackageReplaced: true,
      // The connection wakes the phone itself. Keeping it awake all day would empty the battery.
      allowWakeLock: false,
      stopWithTask: false,
    ),
  );

  @override
  Future<void> nowAndThen({required bool on}) async {
    try {
      if (!_ready) await Workmanager().initialize(wake);
      _ready = true;
      if (!on) return await Workmanager().cancelByUniqueName(task);
      await Workmanager().registerPeriodicTask(
        task,
        task,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } on Object catch (e) {
      Log.error('background: now and then', e);
    }
  }
}

/// A phone's life: in front, behind other apps, asleep. Computers run all the time and need none of this.
class PhoneLife {
  PhoneLife(
    this._core,
    this._staying, {
    required this.iphone,
    this.patience = const Duration(minutes: 1),
  });

  final CoreApi _core;
  final Staying _staying;
  final bool iphone;

  /// Android lets an app go on for a while, so a look at another app does not break off what is being sent.
  final Duration patience;

  StreamSubscription<CoreState>? _sub;
  Timer? _pause;
  bool? _wanted;
  bool _stays = false;
  bool _paused = false;

  Future<void> start() async {
    _sub = _core.states.listen((s) => _set(s.setUp && s.on('background')).ignore());
    await _set(_core.now.setUp && _core.now.on('background'));
  }

  Future<void> _set(bool on) async {
    if (on == _wanted) return;
    _wanted = on;
    _stays = await _staying.stay(on: on);
    // An iPhone gives time only now and then, whatever is wanted. Before there is a chat there is nothing to fetch.
    await _staying.nowAndThen(on: _core.now.setUp && !_stays);
  }

  Future<void> inFront() async {
    _pause?.cancel();
    if (!_paused) return;
    _paused = false;
    await _core.run(const Resume());
  }

  /// Android may stop the notification too. It comes back when yfme is opened.
  Future<void> behind() async {
    // It may be the last moment before the app is deleted, or stopped.
    if (_core.now.setUp) _core.run(const CopyNow()).ignore();
    if (_stays) return;
    // An iPhone stops an app that does not end its connections in time.
    if (iphone) return _rest();
    _pause?.cancel();
    _pause = Timer(patience, () => _rest().ignore());
  }

  Future<void> _rest() async {
    if (_paused) return;
    _paused = true;
    await _core.run(const Pause());
  }

  Future<void> dispose() async {
    _pause?.cancel();
    await _sub?.cancel();
  }
}

/// Fetches what waits on the other devices, for as long as the system gives and no longer than needed. True when it is all
/// here.
Future<bool> catchUp(
  CoreApi core, {
  required Duration most,
  Duration least = const Duration(seconds: 12),
  Future<bool> Function()? inFront,
}) async {
  if (!core.now.setUp) return true;
  await core.run(const Resume());
  var quiet = false;
  // Devices need a moment to find each other, so silence at the beginning says nothing.
  for (var past = 1; past <= most.inSeconds && !(quiet && past > least.inSeconds); past++) {
    await Future<void>.delayed(const Duration(seconds: 1));
    quiet = !core.now.moving && core.now.taking.isEmpty;
  }
  // The person may have opened yfme meanwhile, on the same core.
  if (!(await inFront?.call() ?? false)) await core.run(const Pause());
  return quiet;
}
