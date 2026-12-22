import '../core/core_api.dart';

/// Unlocks with a PIN. Gives what to say when that did not work, and null when yfme is open now.
Future<String?> tryPin(CoreApi core, String pin) async {
  try {
    await core.run(Unlock(pin: pin));
    return null;
  } on Object catch (e) {
    final wait = core.now.lock.wait;
    final f = failureOf(e);
    if (wait > 0) return 'Too many tries. Wait ${(wait / 1000).ceil()} seconds.';
    return f.code == 'wrong_password' ? 'That PIN is wrong.' : f.text;
  }
}
