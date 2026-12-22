import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class PairPage extends StatelessWidget {
  const PairPage({super.key, this.tab});

  /// `scan`, `show` or `type`.
  final String? tab;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Add a device', children: []);
}
