import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class NotePage extends StatelessWidget {
  const NotePage({super.key, this.thing});

  /// Without a thing it is a new one.
  final String? thing;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Note', children: []);
}
