import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_imports.dart' as tool;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('yfme_imports'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, String text) => File('${dir.path}/lib/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  test('ui importing chat is a break, with file and line', () {
    write('chat/a.dart', '');
    write('ui/b.dart', "// a part\nimport '../chat/a.dart';\n");
    expect(tool.check(Directory('${dir.path}/lib')), [
      'lib/ui/b.dart:2: ui may not import chat/a.dart',
    ]);
  });

  test('screens do not import each other, and nobody prints', () {
    write('find/a.dart', "import 'package:yfme/more/b.dart';\nvoid f() => print('x');\n");
    final found = tool.check(Directory('${dir.path}/lib'));
    expect(found, hasLength(2));
    expect(found.first, contains('find may not import more/b.dart'));
    expect(found.last, contains('lib/find/a.dart:2: print'));
  });

  test('a clean tree passes, and ui may use the models only', () {
    write('core/models.dart', '');
    write('core/real_core.dart', '');
    write('ui/a.dart', "import '../core/models.dart';\nimport 'dart:io';\n");
    write('chat/b.dart', "import '../ui/a.dart';\nimport '../core/real_core.dart';\n");
    expect(tool.check(Directory('${dir.path}/lib')), isEmpty);
    write('ui/c.dart', "import '../core/real_core.dart';\n");
    expect(tool.check(Directory('${dir.path}/lib')), hasLength(1));
  });

  test('the app itself passes', () {
    expect(tool.check(Directory('lib')), isEmpty);
  });
}
