import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/core_api.dart';
import '../core/fake_core.dart';
import '../core/log.dart';
import '../core/real_core.dart';
import '../system/links.dart';
import '../src/rust/api.dart' as rust;
import '../src/rust/frb_generated.dart';

const _defined = String.fromEnvironment('YFME_FAKE');

/// Loads the Rust library once and gives its version.
Future<String> startRust() async {
  if (!RustLib.instance.initialized) await RustLib.init();
  return rust.version();
}

/// The core of this process. `YFME_FAKE` (in the environment, or with `--dart-define`) gives the story instead: `1` seen
/// from the phone, `pc` from the computer, `empty` its first day. Throws `AppFailure`.
Future<CoreApi> bootCore() async {
  final fake = _defined.isNotEmpty ? _defined : Platform.environment['YFME_FAKE'] ?? '';
  if (fake.isNotEmpty && fake != '0') return fakeCore(fake);
  HttpOverrides.global = _Straight();
  try {
    await startRust();
    return await RealCore.start(await config());
  } on Object catch (e) {
    Log.error('boot: the core did not start', e);
    throw failureOf(e);
  }
}

CoreApi fakeCore(String how) {
  final core = switch (how) {
    'empty' => FakeCore.empty(),
    'pc' => FakeCore.full(on: 'pc'),
    _ => FakeCore.full(),
  };
  Clock.start(Story.now);
  return core;
}

/// What the core has to know about this device. `struct Config` in `rust/core/src/engine.rs`.
Future<Map<String, Object?>> config() async {
  final phone = Platform.isAndroid || Platform.isIOS;
  final (name, kind) = await _device();
  return {
    'dir': (await dataDir()).path,
    // Computers keep their key in a file that only the owner can read; the core does that itself.
    if (phone) 'key': await _key(),
    'name': name,
    'kind': kind,
    'locale': localeOf(Platform.localeName),
    'zone': zoneAround(DateTime.now()),
    'own_near': phone,
  };
}

/// The folder with the chat. `rust/core/src/local.rs` says the same for the command line.
Future<Directory> dataDir() async {
  if (Platform.isAndroid || Platform.isIOS) return getApplicationSupportDirectory();
  return Directory(dataPath(Platform.operatingSystem, Platform.environment));
}

String dataPath(String system, Map<String, String> env) {
  String? get(String k) => (env[k] ?? '').isEmpty ? null : env[k];
  final tmp = Directory.systemTemp.path;
  final path = system == 'windows' ? p.windows : p.posix;
  return get('YFME_DIR') ??
      switch (system) {
        'windows' => path.join(get('APPDATA') ?? tmp, 'yfme'),
        'macos' => path.join(get('HOME') ?? tmp, 'Library', 'Application Support', 'yfme'),
        _ => path.join(
          get('XDG_DATA_HOME') ?? path.join(get('HOME') ?? tmp, '.local', 'share'),
          'yfme',
        ),
      };
}

/// `en_US.UTF-8` as the core reads it: `en_US`.
String localeOf(String name) => name.split(RegExp('[.@]')).first.replaceAll('-', '_');

/// From when on the clock is how many minutes ahead of Greenwich, from ten years ago to ten years on. So the core needs no
/// time zone data of its own.
List<List<int>> zoneAround(DateTime now, {int Function(DateTime)? offset}) {
  final at = offset ?? (DateTime t) => t.toLocal().timeZoneOffset.inMinutes;
  const step = Duration(days: 7);
  var from = now.toUtc().subtract(const Duration(days: 3653));
  final last = now.toUtc().add(const Duration(days: 3653));
  var minutes = at(from);
  final out = [
    [0, minutes],
  ];
  while (from.isBefore(last)) {
    final to = from.add(step);
    if (at(to) != minutes) {
      // The clocks change somewhere in this week: halve it down to the millisecond.
      var (a, b) = (from.millisecondsSinceEpoch, to.millisecondsSinceEpoch);
      while (b - a > 1) {
        final middle = (a + b) ~/ 2;
        final m = DateTime.fromMillisecondsSinceEpoch(middle, isUtc: true);
        at(m) == minutes ? a = middle : b = middle;
      }
      minutes = at(DateTime.fromMillisecondsSinceEpoch(b, isUtc: true));
      out.add([b, minutes]);
    }
    from = to;
  }
  return out;
}

Future<(String name, String kind)> _device() async {
  final info = DeviceInfoPlugin();
  if (Platform.isAndroid) {
    final a = await info.androidInfo;
    return (a.name.isNotEmpty ? a.name : a.model, 'android');
  }
  if (Platform.isIOS) {
    final i = await info.iosInfo;
    final pad = i.model.toLowerCase().contains('ipad');
    return (i.name, pad ? 'ipad' : 'iphone');
  }
  if (Platform.isMacOS) return ((await info.macOsInfo).computerName, 'macos');
  return (Platform.localHostname, Platform.isWindows ? 'windows' : 'linux');
}

/// The phone's key, 32 random bytes in the system's own safe.
Future<String> _key() async {
  const safe = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  final kept = await safe.read(key: 'device_key');
  if (kept != null && kept.length == 64) return kept;
  final r = Random.secure();
  final key = [for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')]
      .join();
  await safe.write(key: 'device_key', value: key);
  return key;
}

/// Asks the yfme that runs on the same folder to show its window, and hands over what this one was started with. False when
/// it does not answer.
Future<bool> askRunning([Given given = const Given()]) async {
  final what = given.link?.toString() ?? 'chat';
  final dir = (await dataDir()).path;
  try {
    // The command line lies in `bin` next to the app and knows the way on every system.
    final own = p.joinAll([
      p.dirname(Platform.resolvedExecutable),
      if (Platform.isMacOS) ...['..', 'Resources'],
      'bin',
      Platform.isWindows ? 'yfme.exe' : 'yfme',
    ]);
    if (File(own).existsSync()) {
      final r = await Process.run(own, [
        '--dir',
        dir,
        'open',
        what,
        if (given.paths.isNotEmpty) ...['--files', ...given.paths],
      ]);
      if (r.exitCode == 0) return true;
    }
    if (Platform.isWindows) return false;
    final to = InternetAddress(p.join(dir, 'yfme.sock'), type: InternetAddressType.unix);
    final s = await Socket.connect(to, 0, timeout: const Duration(seconds: 2));
    try {
      s.write('${jsonEncode({'open': what, 'paths': given.paths})}\n');
      await s.flush();
      final line = await s.first.timeout(const Duration(seconds: 2));
      return utf8.decode(line, allowMalformed: true).contains('"ok"');
    } finally {
      s.destroy();
    }
  } on Object catch (e) {
    Log.error('boot: the running yfme did not answer', e);
    return false;
  }
}

/// The core's own address is never asked for through a proxy of the system.
class _Straight extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) =>
            uri.host == '127.0.0.1' ? 'DIRECT' : HttpClient.findProxyFromEnvironment(uri);
}
