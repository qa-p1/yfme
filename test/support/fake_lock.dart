import 'package:yfme/system/unlock.dart';

/// A finger that is always the right one, until a test says otherwise.
class FakeLock implements SystemLock {
  FakeLock({this.has = LockWay.finger, this.kept});
  LockWay? has;
  bool right = true;
  String? kept;
  final did = <String>[];

  @override
  Future<LockWay?> way() async => has;
  @override
  Future<bool> ask(String why) async {
    did.add(why);
    return right;
  }

  @override
  Future<String?> key() async => kept;
  @override
  Future<void> keep(String key) async => kept = key;
  @override
  Future<void> forget() async => kept = null;
}
