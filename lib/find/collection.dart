import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key, required this.collection});

  /// An id, or one that sorts itself: `receipts`, `tickets`, `codes`, `places`.
  final String collection;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Collection', children: []);
}
