import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/log.dart';

/// What the system lets yfme do with notifications.
enum BellRight {
  /// None at all.
  none,

  /// They ring, but Android may let them wait a while to save power.
  late,

  /// To the minute.
  exact,
}

/// What a person did with a notification.
enum BellAnswer { open, done, ten, tomorrow }

/// One notification.
@immutable
class Ring {
  const Ring({
    required this.id,
    required this.thing,
    required this.at,
    required this.title,
    this.text = '',
  });

  final int id;
  final String thing;
  final DateTime at;
  final String title;
  final String text;

  /// What the system gives back with it.
  String get tag => 'open|$thing|${at.millisecondsSinceEpoch}';

  @override
  bool operator ==(Object other) =>
      other is Ring &&
      other.id == id &&
      other.tag == tag &&
      other.title == title &&
      other.text == text;
  @override
  int get hashCode => Object.hash(id, tag, title, text);
}

/// The answer to one: what, for which thing, and when it was to ring.
typedef Answered = ({BellAnswer what, String thing, DateTime at});

/// Reads what the system gives back. Null when it is none of yfme's.
Answered? answeredOf(String? action, String? tag) {
  final parts = (tag ?? '').split('|');
  if (parts.length != 3 || parts[1].isEmpty) return null;
  // Windows gives the action in place of the tag.
  final name = BellAnswer.values.any((a) => a.name == action) ? action! : parts.first;
  return (
    what: BellAnswer.values.where((a) => a.name == name).firstOrNull ?? BellAnswer.open,
    thing: parts[1],
    at: DateTime.fromMillisecondsSinceEpoch(int.tryParse(parts[2]) ?? 0),
  );
}

/// The notifications of the system.
abstract interface class Bell {
  /// The system rings at a time by itself, also when yfme does not run. Elsewhere yfme has to be awake, which it is on
  /// computers.
  bool get plans;

  /// [ask] shows the system's own question.
  Future<BellRight> right({bool ask = false});
  Future<void> openSettings();
  Future<void> plan(Ring r, {required bool exact});
  Future<void> show(Ring r);
  Future<void> cancel(int id);

  /// What the system still has to ring.
  Future<List<Ring>> planned();

  /// The ones that are to be seen now, as far as the system tells.
  Future<List<(int id, String thing)>> showing();
  Stream<Answered> get answers;
}

const _labels = {
  BellAnswer.done: 'Done',
  BellAnswer.ten: 'In 10 minutes',
  BellAnswer.tomorrow: 'Tomorrow',
};

class SystemBell implements Bell {
  /// [asleep] gets the answers when yfme does not run. The system calls it by itself, so it has to be a function that
  /// stands alone.
  SystemBell({this.asleep});

  final void Function(NotificationResponse)? asleep;

  final _plugin = FlutterLocalNotificationsPlugin();
  final _answers = StreamController<Answered>.broadcast();
  Future<void>? _ready;

  static TargetPlatform get _on => defaultTargetPlatform;
  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  bool get plans =>
      const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(_on);

  @override
  Stream<Answered> get answers => _answers.stream;

  Future<void> _start() => _ready ??= () async {
    final apple = DarwinInitializationSettings(
      // Asked for with the first reminder, when the person knows why.
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          'remind',
          actions: [
            for (final MapEntry(key: a, value: label) in _labels.entries)
              DarwinNotificationAction.plain(a.name, label),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: apple,
        macOS: apple,
        linux: const LinuxInitializationSettings(defaultActionName: 'Open'),
        windows: const WindowsInitializationSettings(
          appName: 'yfme',
          appUserModelId: 'io.github.qap1.yfme',
          guid: '6b0f3a52-7f0e-4c0b-9a37-3f1f5d2a8c71',
        ),
      ),
      onDidReceiveNotificationResponse: _said,
      onDidReceiveBackgroundNotificationResponse: asleep,
    );
    // The one that started yfme.
    if (plans) {
      final how = await _plugin.getNotificationAppLaunchDetails();
      if (how?.notificationResponse case final r? when how!.didNotificationLaunchApp) _said(r);
    }
  }();

  void _said(NotificationResponse r) {
    final a = answeredOf(r.actionId, r.payload);
    if (a != null) _answers.add(a);
  }

  @override
  Future<BellRight> right({bool ask = false}) async {
    await _start();
    switch (_on) {
      case TargetPlatform.android:
        final a = _android;
        if (a == null) return BellRight.none;
        var may = await a.areNotificationsEnabled() ?? false;
        if (!may && ask) may = await a.requestNotificationsPermission() ?? false;
        if (!may) return BellRight.none;
        var exact = await a.canScheduleExactNotifications() ?? false;
        if (!exact && ask) exact = await a.requestExactAlarmsPermission() ?? false;
        return exact ? BellRight.exact : BellRight.late;
      case TargetPlatform.iOS:
        final i = _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        final may = ask
            ? await i?.requestPermissions(alert: true, sound: true)
            : (await i?.checkPermissions())?.isEnabled;
        return may ?? false ? BellRight.exact : BellRight.none;
      case TargetPlatform.macOS:
        final m = _plugin
            .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
        final may = ask
            ? await m?.requestPermissions(alert: true, sound: true)
            : (await m?.checkPermissions())?.isEnabled;
        return may ?? false ? BellRight.exact : BellRight.none;
      default:
        return BellRight.exact;
    }
  }

  @override
  Future<void> openSettings() async {
    await _start();
    await _plugin.openAppNotificationSettings();
  }

  static NotificationDetails _how(Ring r) {
    const apple = DarwinNotificationDetails(
      categoryIdentifier: 'remind',
      interruptionLevel: InterruptionLevel.timeSensitive,
    );
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'reminders',
        'Reminders',
        channelDescription: 'What you asked yfme to remind you of',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        // Told a second time by another part of yfme, it stays quiet.
        onlyAlertOnce: true,
        // A locked phone shows that there is one, not what it says, if the person wants that of the system.
        visibility: NotificationVisibility.private,
        when: r.at.millisecondsSinceEpoch,
        actions: [
          for (final MapEntry(key: a, value: label) in _labels.entries)
            AndroidNotificationAction(a.name, label),
        ],
      ),
      iOS: apple,
      macOS: apple,
      linux: LinuxNotificationDetails(
        urgency: LinuxNotificationUrgency.critical,
        category: LinuxNotificationCategory.imReceived,
        actions: [
          for (final MapEntry(key: a, value: label) in _labels.entries)
            LinuxNotificationAction(key: a.name, label: label),
        ],
      ),
      windows: WindowsNotificationDetails(
        scenario: WindowsNotificationScenario.reminder,
        actions: [
          for (final MapEntry(key: a, value: label) in _labels.entries)
            WindowsAction(content: label, arguments: r.tag.replaceFirst('open', a.name)),
        ],
      ),
    );
  }

  @override
  Future<void> plan(Ring r, {required bool exact}) async {
    await _start();
    await _plugin.zonedSchedule(
      id: r.id,
      title: r.title,
      body: r.text.isEmpty ? null : r.text,
      // The core counted the summer time already. This is one moment, wherever the phone is then.
      scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
      notificationDetails: _how(r),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: r.tag,
    );
  }

  @override
  Future<void> show(Ring r) async {
    await _start();
    await _plugin.show(
      id: r.id,
      title: r.title,
      body: r.text.isEmpty ? null : r.text,
      notificationDetails: _how(r),
      payload: r.tag,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _start();
    await _plugin.cancel(id: id);
  }

  @override
  Future<List<Ring>> planned() async {
    if (!plans) return const [];
    await _start();
    return [
      for (final p in await _plugin.pendingNotificationRequests())
        if (answeredOf(null, p.payload) case final a?)
          Ring(id: p.id, thing: a.thing, at: a.at, title: p.title ?? '', text: p.body ?? ''),
    ];
  }

  @override
  Future<List<(int, String)>> showing() async {
    if (!plans) return const [];
    await _start();
    try {
      return [
        for (final n in await _plugin.getActiveNotifications())
          if ((n.id, answeredOf(null, n.payload)) case (final id?, final a?)) (id, a.thing),
      ];
    } on Object catch (e) {
      Log.info('bell: what is showing is not told: ${e.runtimeType}');
      return const [];
    }
  }
}
