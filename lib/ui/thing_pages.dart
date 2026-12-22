import 'package:material_ui/material_ui.dart';

/// Builds the page of a thing for a place beside the chat. Screens do not know each other, so the app puts it above
/// them. Where there is none, the chat shows its own short look at the thing.
class ThingPages extends InheritedWidget {
  const ThingPages({super.key, required this.page, required super.child});

  final Widget Function(String thing) page;

  static Widget Function(String thing)? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThingPages>()?.page;

  @override
  bool updateShouldNotify(ThingPages old) => old.page != page;
}
