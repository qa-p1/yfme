import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class SearchPage extends StatelessWidget {
  const SearchPage({super.key, this.text});

  /// What is searched for at once.
  final String? text;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Search', children: []);
}
