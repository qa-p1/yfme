import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/app/windows.dart';
import 'package:yfme/system/windows.dart';

void main() {
  test('what a small window is for waits until its page listens', () async {
    final w = SystemSmall(Small.shot)..came('/a.png');
    final heard = <String>[];
    final sub = w.shown.listen(heard.add);
    await Future<void>.delayed(Duration.zero);
    w.came('/b.png');
    await Future<void>.delayed(Duration.zero);
    expect(heard, ['/a.png', '/b.png']);

    // A page that is built anew listens before the old one stops.
    final anew = <String>[];
    final second = w.shown.listen(anew.add);
    await Future<void>.delayed(Duration.zero);
    expect(anew, ['/b.png']);
    await sub.cancel();
    await second.cancel();
  });
}
