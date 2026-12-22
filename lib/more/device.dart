import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

class DevicePage extends StatelessWidget {
  const DevicePage({super.key, required this.device});

  final String device;

  @override
  Widget build(BuildContext context) => const YfPage(title: 'Device', children: []);
}
