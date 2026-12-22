import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/folders.dart';

/// Gives the folder a test wants to be picked.
class FakeFolders implements Folders {
  String? picks = '/media/Other disk';
  bool first = false;
  AppFailure? fails;
  final gone = <DropFile>[];

  @override
  Future<bool> get asks async => first;
  @override
  Future<String?> pick() async => fails == null ? picks : throw fails!;
  @override
  Future<void> done(DropFile picked) async => gone.add(picked);
}
