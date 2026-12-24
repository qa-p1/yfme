import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tray icons are bundled for every desktop system', () async {
    Future<void> check(String path) async {
      final data = await rootBundle.load(path);
      expect(data.lengthInBytes, greaterThan(0), reason: path);
    }

    await check('assets/icon/tray.ico');
    await check('assets/icon/tray_template.png');
    await check('assets/icon/tray.png');
  });
}
