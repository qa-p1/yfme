import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, this.thing});

  /// Whose older versions show at once.
  final String? thing;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Removed', children: []);
}
