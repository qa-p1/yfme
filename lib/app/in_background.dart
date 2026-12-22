import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:workmanager/workmanager.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import '../system/background.dart';
import 'boot.dart';

// Android and iOS call these in an engine without pages. They join the core that runs, or start it.

/// While the quiet notification is there. The core lives as long as somebody listens to it, also after yfme was swiped away.
@pragma('vm:entry-point')
void stayConnected() => FlutterForegroundTask.setTaskHandler(_Stays());

class _Stays extends TaskHandler {
  CoreApi? _core;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    try {
      final core = _core = await bootCore();
      await core.run(const Resume());
    } on Object catch (e) {
      Log.error('background: the core did not start', e);
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async => _core?.dispose();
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
    await core.dispose();
  } on Object catch (e) {
    Log.error('background: catching up', e);
  }
  // The next time comes anyway, so there is nothing to ask the system to repeat.
  return true;
});
