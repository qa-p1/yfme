import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class EditPage extends StatelessWidget {
  const EditPage({super.key, required this.thing, this.tool});

  final String thing;

  /// The tool that is open first: `trim`, `crop`, `shrink`, `type`, `draw`, `sign`.
  final String? tool;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Edit', children: []);
}
