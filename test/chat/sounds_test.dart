import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/chat/sounds.dart';

void main() {
  double far(String a, String b) => apart(soundsOf(a), soundsOf(b));

  test('what sounds alike is near, however it is written', () {
    expect(soundsOf('knight'), soundsOf('nite'));
    expect(soundsOf('note, to self!'), soundsOf('Note to-self'));
    expect(far('mind me to', 'remind me to'), lessThan(.2));
    expect(far('dave my location', 'save my location'), lessThan(.1));
    expect(far('scan this', 'can this'), lessThan(.15));
    expect(far('save my location', 'the weather is nice'), greaterThan(.4));
    expect(far('', 'anything'), 1);
    expect(far('', ''), 0);
  });

  test('only the beginning or the end is put right where the rest is free', () {
    final phrases = [
      Phrase('remind me to …'),
      Phrase('… to my shopping list'),
      Phrase('undo that'),
    ];
    expect(soundsLike('mind me to call Mum', phrases), ['remind me to call Mum']);
    expect(soundsLike('add milk to my shabby list', phrases), ['add milk to my shopping list']);
    expect(soundsLike('under that', phrases), ['undo that']);
    expect(soundsLike('the cat sat on the mat', phrases), isEmpty);
    // Somebody tells something.
    expect(soundsLike('they had remained to call Mum', phrases), isEmpty);
  });
}
