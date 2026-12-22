import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A pill with words of any length: names from the web can be longer than the screen.
class FitPill extends StatelessWidget {
  const FitPill(this.label, {super.key, this.icon, this.accent = false});
  final String label;
  final IconData? icon;
  final bool accent;

  static const _most = 42;

  @override
  Widget build(BuildContext context) {
    final letters = label.characters;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: YfPill(
          letters.length > _most ? '${letters.take(_most - 1).string.trimRight()}…' : label,
          icon: icon,
          accent: accent,
        ),
      ),
    );
  }
}
