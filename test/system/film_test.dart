import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/film.dart';

void main() {
  test('a film that complains and plays on is not one that cannot be played', () {
    const was = FilmNow(address: 'http://127.0.0.1/a.mp4', playing: true);
    expect(stuck(was, was.copyWith(at: const Duration(seconds: 3))), false);
    expect(stuck(was, was), true);
    // What comes next is not here yet.
    expect(stuck(was, was.copyWith(waiting: true)), false);
    // Another film was opened meanwhile.
    expect(stuck(was, was.copyWith(address: 'http://127.0.0.1/b.mp4')), false);
  });
}
