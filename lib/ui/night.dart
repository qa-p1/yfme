import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

final _dark = yfTheme(YfBrand.yfme.dark);

/// The pages that are always dark, because a picture or a camera fills them. `docs/design.md` lists them.
class Night extends StatelessWidget {
  const Night({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: _dark, child: child);
}
