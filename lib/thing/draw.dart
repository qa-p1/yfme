import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class DrawPage extends StatelessWidget {
  const DrawPage({super.key, this.thing});

  /// Without a thing it is a new one.
  final String? thing;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Drawing', children: []);
}
