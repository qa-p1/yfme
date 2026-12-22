import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class RemindPage extends StatelessWidget {
  const RemindPage({super.key, this.thing, this.text});

  final String? thing;

  /// What it is for, and words that stand there already.
  final String? text;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Remind me', children: []);
}
