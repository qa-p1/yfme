import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The windows beside yfme's own.
enum Small {
  picker('/picker', Size(560, 414)),
  popup('/popup', Size(390, 576)),

  /// Over the whole screen, to choose a part of its picture.
  shot('/shot', Size.zero);

  const Small(this.address, this.size);
  final String address;
  final Size size;
}

/// What the page in a small window can do with it.
abstract interface class SmallWindow {
  /// Each time the window comes up, with what it is for: for a screenshot its file, else nothing. The page begins anew then.
  Stream<String> get shown;

  /// Takes it away and gives the app below back its focus.
  Future<void> hide();

  /// Brings it back for a word, without taking the focus.
  Future<void> peek();

  /// Shows a page in yfme's own window, and takes this one away.
  Future<void> open(String address);
}

/// Null in yfme's own window, where the picker and the popup are ordinary pages.
final smallWindowProvider = Provider<SmallWindow?>((ref) => null);

/// All windows of a computer, as yfme's own window sees them.
abstract interface class DeskWindows {
  /// Someone wants to close yfme's own window. It stays until [hideMain].
  Stream<void> get closing;

  /// An address that a small window wants to see in yfme's own.
  Stream<String> get wanted;

  /// Makes one, hidden, so that it is there at once when it is needed. False where the system does not let it.
  Future<bool> prepare(Small w);
  bool isShown(Small w);
  Future<void> show(Small w, [String what = '']);
  Future<void> hide(Small w);

  bool get mainShown;
  void showMain();
  void hideMain();

  /// The part of the screen with the pointer that apps may use, in real pixels.
  Future<Rect> screen();

  /// Ends the app.
  Future<void> end();
}

/// Null on phones, in small windows and in tests of single pages.
final deskWindowsProvider = Provider<DeskWindows?>((ref) => null);

/// yfme's sign beside the clock.
abstract interface class Tray {
  /// Shows it with a menu; a null in it is a line. False where the desktop has no place for it.
  bool show(List<(String, void Function())?> menu, {required void Function() onTap});
  void remove();
}

final trayProvider = Provider<Tray?>((ref) => null);
