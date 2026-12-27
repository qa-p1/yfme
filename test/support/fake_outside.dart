import 'package:yfme/system/outside.dart';

/// A phone's place outside of the app, as a test wants it.
class FakeOutside implements Outside {
  FakeOutside({this.can = true, this.picks = false, this.place, this.after});
  @override
  bool can;
  @override
  bool picks;

  /// What is there now, and after the person was asked.
  OutsidePlace? place;
  OutsidePlace? after;
  List<String> chats = const [];
  int asked = 0;
  int forgot = 0;

  static const documents = '/storage/emulated/0/Documents/yfme';

  @override
  Future<OutsidePlace?> at() async => place;
  @override
  Future<OutsidePlace?> ask() async {
    asked++;
    if (after != null) place = after;
    return after;
  }

  @override
  Future<List<String>> found() async => chats;
  Map<String, String> moved = const {};
  String? knew;
  final adopted = <String>[];
  bool adopts = true;
  @override
  Future<String?> remembered() async => knew;
  @override
  Future<bool> adopt(String folder) async {
    adopted.add(folder);
    return adopts;
  }

  @override
  Future<Map<String, String>> enter() async => moved;
  @override
  Future<void> forget() async => forgot++;
}
