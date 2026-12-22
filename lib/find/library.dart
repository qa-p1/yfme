import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, this.tab});

  /// `reels`, `photos`, `files`, `links` or `voice`.
  final String? tab;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Library', children: []);
}
