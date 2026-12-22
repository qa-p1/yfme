import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class BackupPage extends StatelessWidget {
  const BackupPage({super.key, this.tab});

  /// `backup`, `in` or `out`.
  final String? tab;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Your stuff', children: []);
}
