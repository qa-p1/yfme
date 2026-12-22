import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class HoldPage extends StatelessWidget {
  const HoldPage({super.key, required this.things});

  /// What can be done with these things. Mostly one; several when several were picked.
  final List<String> things;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Hold', children: []);
}
