import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse;
import 'package:path/path.dart' as p;
import 'package:workmanager/workmanager.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import '../system/background.dart';
import '../system/bell.dart';
import '../system/notify.dart';
import 'boot.dart';

// Android and iOS call these in an engine without pages. They join the core that runs, or start it.

/// While the quiet notification is there. The core lives as long as somebody listens to it, also after yfme was swiped away.
@pragma('vm:entry-point')
void stayConnected() => FlutterForegroundTask.setTaskHandler(_Stays());

class _Stays extends TaskHandler {
  CoreApi? _core;
  Notify? _notify;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    try {
      final core = _core = await bootCore();
      await core.run(const Resume());
      // Reminders set on other devices, and places, while no window is there to look after them.
      final notify = _notify = await systemNotify(core);
      await notify.start();
    } on Object catch (e) {
      Log.error('background: the core did not start', e);
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _notify?.dispose();
    await _core?.dispose();
  }
}

/// Now and then, where there is no such notification.
@pragma('vm:entry-point')
void wakeUp() => Workmanager().executeTask((task, _) async {
  try {
    final core = await bootCore();
    await catchUp(
      core,
      // iOS gives about 30 seconds, Android 10 minutes.
      most: Platform.isIOS ? const Duration(seconds: 22) : const Duration(minutes: 8),
      least: Platform.isIOS ? const Duration(seconds: 8) : const Duration(seconds: 12),
      inFront: () => FlutterForegroundTask.isAppOnForeground,
    );
    final notify = await systemNotify(core);
    await notify.once();
    await notify.dispose();
    await core.dispose();
  } on Object catch (e) {
    Log.error('background: catching up', e);
  }
  // The next time comes anyway, so there is nothing to ask the system to repeat.
  return true;
});

/// A button on a notification was pressed while yfme does not run. Android calls this even when it does.
@pragma('vm:entry-point')
Future<void> answerAsleep(NotificationResponse r) async {
  final a = answeredOf(r.actionId, r.payload);
  if (a == null || a.what == BellAnswer.open) return;
  try {
    final core = await bootCore();
    final notify = await systemNotify(core);
    await notify.answerOnce(a);
    // The other devices should stop ringing too, so it is given the time to tell them.
    await Future<void>.delayed(const Duration(seconds: 4));
    await notify.dispose();
    await core.dispose();
  } on Object catch (e) {
    Log.error('background: an answer to a reminder', e);
  }
}

/// The reminders of this device. All engines of one yfme share what rang already.
Future<Notify> systemNotify(CoreApi core) async => Notify(
  core,
  SystemBell(asleep: answerAsleep),
  FileMemory(p.join((await dataDir()).path, 'rung.json')),
);
