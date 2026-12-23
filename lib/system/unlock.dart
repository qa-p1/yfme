import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import 'phone_extras.dart';

/// What the system can ask for instead of the PIN.
enum LockWay {
  finger('Touch to open', 'your fingerprint'),
  touchId('Touch to open', 'Touch ID'),
  face('Look to open', 'your face'),
  faceId('Look to open', 'Face ID'),
  hello('Open it as you do Windows', 'Windows Hello');

  const LockWay(this.title, this.name);

  /// The one sentence on a locked page.
  final String title;
  final String name;
}

/// The system's own lock, and the safe behind it.
abstract interface class SystemLock {
  /// What this device asks for, or null: it has nothing of the kind, or the person has not set it up.
  Future<LockWay?> way();

  /// Asks for it. False when it was not them, or they changed their mind.
  Future<bool> ask(String why);

  /// The chat's key, as the core gave it.
  Future<String?> key();
  Future<void> keep(String key);
  Future<void> forget();
}

final systemLockProvider = Provider<SystemLock>((ref) => DeviceLock());

class DeviceLock implements SystemLock {
  DeviceLock({LocalAuthentication? auth, FlutterSecureStorage? safe, String? system})
    : _auth = auth ?? LocalAuthentication(),
      _safe =
          safe ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
            // Without a paid account a Mac app has no keychain group of its own.
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
              usesDataProtectionKeychain: false,
            ),
          ),
      _system = system ?? Platform.operatingSystem;

  static const _name = 'chat_key';

  final LocalAuthentication _auth;
  final FlutterSecureStorage _safe;
  final String _system;

  /// Elsewhere only the PIN opens it, so nothing is in the safe. Asking for it there could ask the person for a password.
  bool get _able => const {'android', 'ios', 'macos', 'windows'}.contains(_system);

  @override
  Future<LockWay?> way() async {
    if (!_able) return null;
    try {
      if (_system == 'windows') return await _auth.isDeviceSupported() ? LockWay.hello : null;
      final has = await _auth.getAvailableBiometrics();
      if (has.isEmpty) return null;
      return switch (_system) {
        // Android says only how sure it is. What is less sure than a fingerprint is a face.
        'android' => has.contains(BiometricType.strong) ? LockWay.finger : LockWay.face,
        _ => has.contains(BiometricType.face) ? LockWay.faceId : LockWay.touchId,
      };
    } on Object catch (e) {
      Log.error('unlock: the system does not say what it can', e);
      return null;
    }
  }

  @override
  Future<bool> ask(String why) async {
    try {
      return await _auth.authenticate(
        localizedReason: why,
        // The screen lock of a phone is often known to others in the house. yfme has its own PIN for that.
        biometricOnly: _system != 'windows',
        sensitiveTransaction: false,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      Log.info('unlock: ${e.code.name}');
      return false;
    } on Object catch (e) {
      Log.error('unlock: it could not be asked', e);
      return false;
    }
  }

  @override
  Future<String?> key() async {
    if (!_able) return null;
    try {
      return await _safe.read(key: _name);
    } on Object catch (e) {
      Log.error('unlock: the safe did not open', e);
      return null;
    }
  }

  @override
  Future<void> keep(String key) async {
    if (!_able) return;
    try {
      await _safe.write(key: _name, value: key);
    } on Object catch (e) {
      // The PIN opens it still.
      Log.error('unlock: the safe did not take it', e);
    }
  }

  @override
  Future<void> forget() async {
    if (!_able) return;
    try {
      await _safe.delete(key: _name);
    } on Object catch (e) {
      Log.error('unlock: the safe did not let go', e);
    }
  }
}

/// What a locked page has to know.
class LockerState {
  const LockerState({this.way, this.covered = false});

  /// How the system opens it, or null while only the PIN does. After a new PIN, or on a new device, the PIN comes once first.
  final LockWay? way;

  /// All of yfme is locked: a page lies over it.
  final bool covered;

  LockerState copyWith({LockWay? Function()? way, bool? covered}) =>
      LockerState(way: way == null ? this.way : way(), covered: covered ?? this.covered);

  @override
  bool operator ==(Object other) =>
      other is LockerState && other.way == way && other.covered == covered;
  @override
  int get hashCode => Object.hash(way, covered);
}

/// The one way to open what is locked: hidden things, and all of yfme. The PIN is checked by the core. A fingerprint or a
/// face opens the system's safe, where the chat's key lies since the PIN was right the last time.
final lockerProvider = NotifierProvider<Locker, LockerState>(Locker.new);

class Locker extends Notifier<LockerState> {
  late CoreApi _core;
  late SystemLock _system;
  bool _asking = false;
  bool _hadPin = false;
  Future<void> _last = Future.value();

  /// True while the system asks. Its window takes the front from yfme, which must not count as leaving.
  bool get asking => _asking;

  @override
  LockerState build() {
    _core = ref.watch(coreProvider);
    _system = ref.watch(systemLockProvider);
    final s = _core.now;
    _hadPin = s.lock.pin;
    final states = _core.states.listen(_follow);
    final events = _core.events.listen((e) {
      // Two chats became one: the key in the safe is the old one, and would open nothing.
      if (e is Paired) _then(_forget);
    });
    ref.onDispose(() {
      states.cancel().ignore();
      events.cancel().ignore();
    });
    // The safe of an iPhone outlives the app. Without a PIN there is nothing that its key could belong to.
    _then(s.lock.pin ? _look : _forget);
    return LockerState(covered: s.on('lock') && s.lock.pin);
  }

  void _follow(CoreState s) {
    final fresh = s.lock.pin && !_hadPin;
    _hadPin = s.lock.pin;
    // The first PIN: from now on there is something to open.
    if (fresh && s.lock.open) _then(_remember);
  }

  /// One after the other, so that the safe never holds what an earlier step left.
  Future<void> _then(Future<void> Function() step) => _last = _last.then((_) async {
    if (ref.mounted) await step();
  });

  Future<void> _look() async {
    final way = await _system.way();
    final has = way != null && (await _system.key() ?? '').isNotEmpty;
    if (ref.mounted) state = state.copyWith(way: () => has ? way : null);
  }

  Future<void> _remember() async {
    final way = await _system.way();
    if (way == null) return;
    try {
      final key = str((await _core.ask(const Ask('key')))['key']);
      if (key.isEmpty) return;
      await _system.keep(key);
    } on Object catch (e) {
      return Log.error('unlock: the key was not given', e);
    }
    if (ref.mounted) state = state.copyWith(way: () => way);
  }

  Future<void> _forget() async {
    await _system.forget();
    if (ref.mounted) state = state.copyWith(way: () => null);
  }

  /// Asks the system. True when it is open now.
  Future<bool> bySystem([String why = 'Open what only you may see']) async {
    if (_asking || state.way == null) return false;
    _asking = true;
    try {
      if (!await _system.ask(why)) return false;
      final key = await _system.key() ?? '';
      if (key.isEmpty) {
        state = state.copyWith(way: () => null);
        return false;
      }
      await _core.run(Unlock(key: key));
      return true;
    } on Object catch (e) {
      Log.error('unlock: the key did not fit', e);
      await _forget();
      return false;
    } finally {
      _asking = false;
    }
  }

  /// Null when it was right, else what to say.
  Future<String?> byPin(String pin) async {
    try {
      await _core.run(Unlock(pin: pin));
      // Before anybody locks it again, so that a finger is enough the next time.
      await _then(_remember);
      return null;
    } on Object catch (e) {
      final f = failureOf(e);
      // The core tells its state after every command but a failed one, and how long to wait stands in the state.
      _core.run(const Using()).ignore();
      return switch (f.code) {
        'wrong_password' => 'That PIN is wrong.',
        'refused' => 'Too many tries. Wait a little.',
        _ => f.text,
      };
    }
  }

  /// Locks what is hidden.
  Future<void> close() async {
    if (!_core.now.lock.pin) return;
    await _core.run(const LockNow()).then<void>((_) {}).onError((e, _) {
      Log.error('unlock: it did not lock', e ?? 'nothing');
    });
  }

  /// Lays the lock over all of yfme, if the person wants that.
  void cover() {
    if (!_core.now.on('lock') || !_core.now.lock.pin || state.covered) return;
    state = state.copyWith(covered: true);
    close().ignore();
  }

  /// It was them. What is hidden stays locked: it has its own page, which asks again.
  void uncover() {
    if (!state.covered) return;
    state = state.copyWith(covered: false);
    close().ignore();
  }
}

/// Why nothing of yfme may show among the open apps: the person's own setting, or something hidden that is open.
final secretsProvider = NotifierProvider<Secrets, Set<Object>>(Secrets.new);

class Secrets extends Notifier<Set<Object>> {
  @override
  Set<Object> build() => const {};

  void add(Object why) => _set({...state, why});
  void remove(Object why) => _set({...state}..remove(why));

  void _set(Set<Object> next) {
    final was = state.isNotEmpty;
    state = next;
    if (was != next.isNotEmpty) {
      ref.read(phoneExtrasProvider).secure(on: next.isNotEmpty).ignore();
    }
  }
}
