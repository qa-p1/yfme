import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class DaysPage extends StatelessWidget {
  const DaysPage({super.key, this.day});

  /// The day that is picked first. Today without it.
  final DateTime? day;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Days', children: []);
}
