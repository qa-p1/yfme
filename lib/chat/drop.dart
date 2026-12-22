import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class DropPage extends StatelessWidget {
  const DropPage({super.key, this.way});

  /// What opens at once: `photos`, `camera`, `voice` and so on. Null shows all ways in.
  final String? way;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Drop anything', children: []);
}
