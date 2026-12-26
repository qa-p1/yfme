import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as path;

import '../core/core_api.dart';
import '../core/log.dart';
import '../core/real_core.dart';
import '../saver/saver.dart';
import '../system/around.dart';
import '../system/background.dart';
import '../system/film_pictures.dart';
import '../system/look_at.dart';
import '../system/notify.dart';
import '../system/outside.dart';
import '../system/pick.dart';
import '../system/plugin_keys.dart';
import '../system/save_again.dart';
import '../system/site_keeper.dart';
import '../system/small_pictures.dart';
import '../system/video_tools.dart';
import '../system/words_asked.dart';
import '../system/words_reader.dart';
import 'boot.dart';
import 'in_background.dart';

/// Something that runs beside the screens, as long as the core does.
class Service {
  const Service(this.name, {required this.start, this.stop});

  /// For the log.
  final String name;
  final FutureOr<void> Function() start;
  final FutureOr<void> Function()? stop;
}

/// Everything that runs beside the screens. Each part stands alone: one that does not start leaves the others as they are.
/// Only yfme's own window has them.
class AppServices {
  AppServices(this._all, {this.overrides = const [], this.patience = const Duration(seconds: 5)});

  final List<Service> _all;

  /// How long the next one waits for the one before. A system without some service of its own may never answer, and links
  /// have to be saved there too.
  final Duration patience;

  /// What screens find in place of the providers' own answers.
  final List<Override> overrides;
  final _running = <Service>[];
  bool _over = false;

  /// One after the other, in the order given, so that the first page has the device to itself for a moment.
  Future<void> start() async {
    for (final s in _all) {
      if (_over) return;
      _running.add(s);
      try {
        // Some give a future of something, which `timeout` would want back from here.
        Future<void> begin() async => await s.start();
        await begin().timeout(
          patience,
          onTimeout: () => Log.info('service ${s.name}: the others do not wait for it'),
        );
      } on Object catch (e) {
        Log.error('service ${s.name}', e);
      }
    }
  }

  Future<void> dispose() async {
    _over = true;
    for (final s in _running.reversed) {
      try {
        await s.stop?.call();
      } on Object catch (e) {
        Log.error('service ${s.name} did not end', e);
      }
    }
    _running.clear();
  }

  /// Those of the running app.
  static Future<AppServices> system(CoreApi core) async {
    // The story has no links to save and no phone to wake.
    if (core is! RealCore) return AppServices(const []);
    final phone = Platform.isAndroid || Platform.isIOS;
    final folder = (await dataDir()).path;
    final passed = (await passing()).path;
    final tools = VideoTools.system(folder: path.join(passed, 'films'));
    final saver = Saver.app(core, folder, inside: tools.inside);
    final small = SmallPictures(path.join(passed, 'small'));
    final films = FilmPictures(core, tools, others: small.call);
    final words = WordsAsked(
      core,
      const SystemWords(),
      folder: path.join(passed, 'words'),
      quiet: () => phone && WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused,
    );
    final watching = Watching(core, SystemSenses(), onBack: saver.tryAgain);
    final activity = Activity(core);
    final outside = CopyOutside(core, SystemOutside());
    final notify = await systemNotify(core);
    final life = phone
        ? PhoneLife(
            core,
            SystemStaying(service: stayConnected, wake: wakeUp),
            iphone: Platform.isIOS,
          )
        : null;
    return AppServices(
      [
        Service('activity', start: activity.start, stop: activity.dispose),
        if (!phone) Service('shortcuts', start: () => core.run(const SetShortcuts())),
        Service('reminders', start: notify.start, stop: notify.dispose),
        // A computer says itself when somebody sits down. A phone was taken in the hand when yfme comes to the front.
        if (phone) atFront('reminders here', () => notify.satDown()),
        if (phone) ...[Service('outside', start: outside.start, stop: outside.dispose)],
        Service('around', start: watching.start, stop: watching.dispose),
        if (life != null) following(life),
        Service(
          'films',
          start: () async {
            await tools.clear();
            films.start();
          },
          stop: () async {
            await films.dispose();
            await tools.dispose();
          },
        ),
        Service('plugin keys', start: () => const SafeKeys().giveAll(core)),
        Service('saver', start: saver.start, stop: saver.dispose),
        Service('words', start: words.start, stop: words.dispose),
      ],
      overrides: [
        siteKeeperProvider.overrideWithValue(SaverSites(saver)),
        lookAtProvider.overrideWithValue(saver.looks),
        saveAgainProvider.overrideWithValue(saver.save),
        notifyProvider.overrideWithValue(notify),
      ],
    );
  }

  /// Does it now and each time the app comes to the front.
  static Service atFront(String name, Future<void> Function() what) {
    AppLifecycleListener? listener;
    return Service(
      name,
      start: () {
        listener = AppLifecycleListener(onResume: () => what().ignore());
        return what();
      },
      stop: () => listener?.dispose(),
    );
  }

  /// Tells [life] when the app comes to the front and leaves it.
  static Service following(PhoneLife life) {
    AppLifecycleListener? listener;
    return Service(
      'phone life',
      start: () async {
        listener = AppLifecycleListener(
          onResume: () => life.inFront().ignore(),
          onPause: () => life.behind().ignore(),
        );
        await life.start();
      },
      stop: () async {
        listener?.dispose();
        await life.dispose();
      },
    );
  }
}

/// Tells the core that a person uses this device, so that others stay quiet, and the time zone when it is another one.
class Activity {
  Activity(this._core, {this.zone, this.locale, this.every = const Duration(minutes: 1)});

  final CoreApi _core;

  /// The clock and the language of the system. Tests give their own.
  final List<List<int>> Function()? zone;
  final String Function()? locale;

  /// Using it goes on all the time; the core needs to hear of it only now and then.
  final Duration every;

  DateTime? _told;
  String _zone = '';
  String _locale = '';
  Timer? _timer;
  AppLifecycleListener? _life;

  /// The offset and its name now. Making the whole list each time would be work for nothing.
  static String _clock() {
    final now = DateTime.now();
    return '${now.timeZoneOffset.inMinutes} ${now.timeZoneName}';
  }

  String get _zoneNow => zone == null ? _clock() : '${zone!()}';
  String get _localeNow => locale?.call() ?? localeOf(Platform.localeName);

  void start() {
    // The core knows both from its start.
    _zone = _zoneNow;
    _locale = _localeNow;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    _life = AppLifecycleListener(onResume: () => look().ignore());
    _timer = Timer.periodic(const Duration(minutes: 30), (_) => look().ignore());
    _used();
  }

  bool _key(KeyEvent e) {
    _used();
    return false;
  }

  void _pointer(PointerEvent e) => _used();

  void _used() {
    final now = Clock.now();
    final last = _told;
    if (last != null && now.difference(last).abs() < every) return;
    _told = now;
    _core.run(const Using()).ignore();
  }

  /// Whether the clock or the language is another one than before.
  Future<void> look() async {
    _used();
    final z = _zoneNow;
    if (z != _zone) {
      _zone = z;
      await _core.run(Setting('zone', zone?.call() ?? zoneAround(DateTime.now())));
    }
    final l = _localeNow;
    if (l != _locale) {
      _locale = l;
      await _core.run(Setting('locale', l));
    }
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    _life?.dispose();
    _timer?.cancel();
  }
}
