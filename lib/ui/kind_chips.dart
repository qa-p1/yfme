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
class KindChips<T> extends StatefulWidget {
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
  State<KindChips<T>> createState() => _KindChipsState<T>();
}

class _KindChipsState<T> extends State<KindChips<T>> {
  final _chosen = GlobalKey();

  @override
  void initState() {
    super.initState();
    _show(Duration.zero);
  }

  @override
  void didUpdateWidget(KindChips<T> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _show(YfMotion.standard);
  }

  /// A page that opens on its last shelf shows which one it is.
  void _show(Duration how) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final at = _chosen.currentContext;
    if (!mounted || at == null) return;
    Scrollable.ensureVisible(
      at,
      alignment: .5,
      duration: context.yfCalm ? Duration.zero : how,
    ).ignore();
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: widget.edge),
    child: Row(
      spacing: YfSpace.s,
      children: [
        for (final c in widget.choices)
          KeyedSubtree(
            key: c.value == widget.value ? _chosen : ValueKey(c.value),
            child: YfChips<T>(choices: [c], value: widget.value, onChanged: widget.onChanged),
          ),
      ],
    ),
  );
}
