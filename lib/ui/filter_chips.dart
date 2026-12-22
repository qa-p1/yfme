import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// One thing to narrow a list by.
@immutable
class Filter {
  const Filter(this.label, {this.icon, this.on = false, required this.onTap, this.close = false});
  final String label;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;

  /// Shows that a tap takes it away for good.
  final bool close;
}

/// Chips of which several can be on, unlike the kit's. In one line that runs out of the page, or wrapped.
class FilterChips extends StatelessWidget {
  const FilterChips(this.filters, {super.key, this.scroll = true, this.edge = YfSpace.xl});

  final List<Filter> filters;
  final bool scroll;
  final double edge;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final chips = [
      for (final f in filters)
        YfPress(
          onTap: f.onTap,
          radius: YfRadii.chip,
          selected: f.on,
          color: f.on ? p.accent : p.surface,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: YfSize.chip),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (f.icon != null) Icon(f.icon, size: 18, color: f.on ? p.onAccent : p.ink),
                  Flexible(
                    child: Text(
                      f.label,
                      style: YfType.strong.copyWith(color: f.on ? p.onAccent : p.ink),
                    ),
                  ),
                  if (f.close)
                    Icon(Ph.x, size: 14, color: f.on ? p.onAccent : p.ink, semanticLabel: 'remove'),
                ],
              ),
            ),
          ),
        ),
    ];
    if (!scroll) return Wrap(spacing: YfSpace.s, runSpacing: YfSpace.s, children: chips);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: edge),
      child: Row(spacing: YfSpace.s, children: chips),
    );
  }
}
