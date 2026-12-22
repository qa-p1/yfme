import 'dart:async';

import 'package:yfme/system/windows.dart';

/// A small window that only notes what it was told.
class FakeWindow implements SmallWindow {
  final did = <String>[];
  final comes = StreamController<void>.broadcast(sync: true);
  @override
  Stream<void> get shown => comes.stream;
  @override
  Future<void> hide() async => did.add('hide');
  @override
  Future<void> peek() async => did.add('peek');
  @override
  Future<void> open(String address) async => did.add('open $address');
}
