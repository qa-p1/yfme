/// What time it is, for everything on a screen. The story of `FakeCore` has a day of its own, and so do tests.
abstract final class Clock {
  static DateTime Function() _now = DateTime.now;

  static DateTime now() => _now();

  /// It is this time, and stays it.
  static void stop(DateTime at) => _now = () => at;

  /// It is this time, and goes on from here.
  static void start(DateTime at) {
    final since = Stopwatch()..start();
    _now = () => at.add(since.elapsed);
  }

  /// The time of the device again.
  static void reset() => _now = DateTime.now;
}
