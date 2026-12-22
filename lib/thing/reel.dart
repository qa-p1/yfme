import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class ReelPage extends StatelessWidget {
  const ReelPage({super.key, required this.thing, this.ms});

  final String thing;
  final int? ms;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Reel', children: []);
}
