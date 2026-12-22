import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The shelves of the chat: what they are called, and which kinds lie on them. Every kind is on one.
enum Shelf {
  all('All', Ph.chatCircle, {}),
  reels('Reels', Ph.filmStrip, {'reel', 'video'}),
  photos('Photos', Ph.image, {'photo'}),
  files('Files', Ph.file, {'file', 'folder', 'scan'}),
  links('Links', Ph.link, {'link'}),
  voice('Voice', Ph.microphone, {'voice', 'sound'}),
  notes('Notes', Ph.note, {
    'note',
    'text',
    'list',
    'code',
    'sum',
    'event',
    'place',
    'contact',
    'drawing',
  });

  const Shelf(this.label, this.icon, this.kinds);
  final String label;
  final IconData icon;

  /// None means every kind.
  final Set<String> kinds;

  /// The shelf with exactly these kinds.
  static Shelf? of(Set<String> kinds) =>
      values.where((s) => s.kinds.length == kinds.length && s.kinds.containsAll(kinds)).firstOrNull;
}

/// A line of choices that runs out of the page on both sides.
class KindChips<T> extends StatelessWidget {
  const KindChips({
    super.key,
    required this.choices,
    required this.value,
    required this.onChanged,
    this.edge = YfSpace.xl,
  });

  /// One chip for each shelf.
  static KindChips<Shelf> shelves({
    List<Shelf> of = Shelf.values,
    required Shelf value,
    required ValueChanged<Shelf> onChanged,
    double edge = YfSpace.xl,
  }) => KindChips(
    choices: [for (final s in of) YfChoice(s, s.label, icon: s.icon)],
    value: value,
    onChanged: onChanged,
    edge: edge,
  );

  final List<YfChoice<T>> choices;
  final T? value;
  final ValueChanged<T> onChanged;

  /// How far the first one stands from the edge of the screen.
  final double edge;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: edge),
    // In a line without an end the wrap never breaks.
    child: YfChips<T>(choices: choices, value: value, onChanged: onChanged),
  );
}
