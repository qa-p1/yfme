import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class VoicePage extends StatelessWidget {
  const VoicePage({super.key, this.thing, this.ms});

  final String? thing;

  /// Without a thing it records a new one.
  final int? ms;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Voice note', children: []);
}
