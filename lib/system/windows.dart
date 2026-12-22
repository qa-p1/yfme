import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The small window that a page is alone in: the picker or the chat over other apps.
abstract interface class SmallWindow {
  /// Each time the window comes up. The page begins anew then.
  Stream<void> get shown;

  /// Takes it away and gives the app below back its focus.
  Future<void> hide();

  /// Brings it back for a word, without taking the focus.
  Future<void> peek();

  /// Shows a page in yfme's own window, and takes this one away.
  Future<void> open(String address);
}

/// Null in yfme's own window, where the picker and the popup are ordinary pages.
final smallWindowProvider = Provider<SmallWindow?>((ref) => null);
