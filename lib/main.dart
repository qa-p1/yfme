import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'app/boot.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final version = await startRust();
  runApp(
    MaterialApp(
      theme: yfTheme(YfBrand.yfme.light),
      darkTheme: yfTheme(YfBrand.yfme.dark),
      home: Scaffold(body: Center(child: Text('yfme $version'))),
    ),
  );
}
