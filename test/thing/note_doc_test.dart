import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/thing/note/doc.dart';

/// Two devices with the same thing. What one saves reaches the other when a test says so.
class Desk {
  Desk(this.t) : doc = NoteDoc.of(t);
  Thing t;
  final NoteDoc doc;

  Map<String, Object?> save() {
    final out = doc.takeChanges();
    t = put(t, out);
    return out;
  }

  void hear(Map<String, Object?> set) {
    t = put(t, set);
    doc.take(t);
  }

  List<String> get words => [for (final l in doc.lines) l.s];
}

Thing put(Thing t, Map<String, Object?> set) => t.copyWith(
  kind: set['kind'] as String? ?? t.kind,
  f: {...t.f, ...set}
    ..remove('kind')
    ..removeWhere((_, v) => v == null),
);

Thing thing(String kind, Map<String, Object?> f) =>
    Thing(id: 'x', kind: kind, at: DateTime(2026), f: f);

Thing note(List<String> lines) => thing('note', {
  'title': 'Trip',
  for (final (i, s) in lines.indexed) 'p/$i': {'o': placeOf(i), 't': 'p', 's': s},
});

/// Types letter by letter at the end of a line.
void write(NoteDoc d, String id, String text) {
  for (final c in text.split('')) {
    d.type(id, d.line(id)!.s + c);
  }
}

void main() {
  test('places between others keep their order, also after many', () {
    final dice = Random(7);
    final all = <String>[between(null, null)];
    for (var i = 0; i < 3000; i++) {
      final at = dice.nextInt(all.length + 1);
      final x = between(at == 0 ? null : all[at - 1], at == all.length ? null : all[at]);
      if (at > 0) expect(x.compareTo(all[at - 1]), greaterThan(0));
      if (at < all.length) expect(x.compareTo(all[at]), lessThan(0));
      all.insert(at, x);
    }
    expect(between(null, placeOf(0)).compareTo(placeOf(0)), lessThan(0));
    expect(between(placeOf(8), placeOf(9)).compareTo(placeOf(9)), lessThan(0));
  });

  group('writing', () {
    test('Enter makes a line, also in the middle, and lists go on until an empty one', () {
      final d = NoteDoc.of(note(['Bring the pot', 'End']));
      var at = d.type('0', 'Bring\n the pot')!;
      expect([for (final l in d.lines) l.s], ['Bring', ' the pot', 'End']);
      expect(at.at, 0);
      expect(d.line(at.line)!.s, ' the pot');
      d.make('1', 'check');
      d.tick('1');
      at = d.type('1', 'End\n')!;
      expect((d.line(at.line)!.t, d.line(at.line)!.done), ('check', false));
      at = d.type(at.line, '\n')!;
      expect(d.line(at.line)!.t, 'p');
      expect(d.lines, hasLength(4));
      d.make('0', 'h');
      at = d.type('0', 'Bring\n')!;
      expect((d.line('0')!.t, d.line(at.line)!.t), ('h', 'p'));
    });

    test('signs at the start of a line make it what they mean', () {
      for (final (sign, t) in [
        ('# ', 'h'),
        ('- ', 'bullet'),
        ('[] ', 'check'),
        ('1. ', 'num'),
        ('> ', 'quote'),
      ]) {
        final d = NoteDoc();
        final id = d.lines.single.id;
        write(d, id, '${sign}Bread');
        expect((d.lines.single.t, d.lines.single.s), (t, 'Bread'), reason: sign);
      }
      final d = NoteDoc.of(note(['1 2']));
      d.type('0', '1. 2', cursor: 2);
      expect(d.lines.single.t, 'p');
    });

    test('what is pasted becomes its lines', () {
      final d = NoteDoc();
      final at = d.type(d.lines.single.id, 'Trip\n- [x] Tent\n- [ ] Rope\n1. First\nEnd')!;
      expect(
        [for (final l in d.lines) (l.t, l.s, l.done)],
        [
          ('p', 'Trip', false),
          ('check', 'Tent', true),
          ('check', 'Rope', false),
          ('num', 'First', false),
          ('p', 'End', false),
        ],
      );
      expect(at.at, 3);
      expect(d.numberOf(3), 1);
    });

    test('delete at the start of a line: plain first, then joined', () {
      final d = NoteDoc.of(note(['One', 'Two']));
      d.setBold('1', 0, 3, on: true);
      d.make('1', 'bullet');
      d.joinBack('1');
      expect(d.line('1')!.t, 'p');
      expect(d.joinBack('1'), (line: '0', at: 3));
      expect(d.lines.single.s, 'OneTwo');
      expect(d.lines.single.bold, [const Span(3, 6)]);
      expect(d.joinBack('0'), isNull);
    });

    test('a picture keeps a line below it, and takes the place of an empty one', () {
      final d = NoteDoc();
      final id = d.add(d.lines.single.id, t: 'img', file: {'root': 'a', 'name': 'a.jpg'});
      expect([for (final l in d.lines) l.t], ['img', 'p']);
      expect(d.line(id)!.ref!.root, 'a');
      expect(d.joinBack(d.lines.last.id), isNull);
      expect(d.lines, hasLength(1));
    });

    test('code keeps its line breaks, and two at the end leave it', () {
      final d = NoteDoc();
      final id = d.lines.single.id;
      d.make(id, 'code');
      expect(d.type(id, 'a\n'), isNull);
      d.type(id, 'a\nb');
      d.type(id, 'a\nb\n');
      final at = d.type(id, 'a\nb\n\n')!;
      expect(d.line(id)!.s, 'a\nb');
      expect(d.line(at.line)!.t, 'p');
    });
  });

  group('bold and links', () {
    test('stay on their letters', () {
      var l = const Line('a', s: 'one two three', bold: [Span(4, 7)], links: [Span(8, 13, 'x')]);
      l = l.withText('one  two three');
      expect(l.bold, [const Span(5, 8)]);
      expect(l.links, [const Span(9, 14, 'x')]);
      l = l.withText('one  twos three');
      expect(l.bold, [const Span(5, 9)], reason: 'typed right behind it');
      l = l.withText('one  twos three.');
      expect(l.links, [const Span(10, 15, 'x')], reason: 'a link does not grow');
      l = l.withText('one  t three.');
      expect(l.bold, [const Span(5, 6)]);
      l = l.withText('one');
      expect([...l.bold, ...l.links], isEmpty);
    });

    test('can be switched on before a letter is typed, and off', () {
      var l = const Line('a', s: 'ab').withText('abc', asBold: true);
      expect(l.bold, [const Span(2, 3)]);
      l = l.withText('abcd', asBold: false);
      expect(l.bold, [const Span(2, 3)]);
    });

    test('part of a bold word is made plain', () {
      final d = NoteDoc.of(note(['one two three']));
      d.setBold('0', 0, 13, on: true);
      expect(d.isBold('0', 4, 7), isTrue);
      d.setBold('0', 4, 7, on: false);
      expect(d.line('0')!.bold, [const Span(0, 4), const Span(7, 13)]);
      d.setLink('0', 4, 7, 'https://a.example');
      d.setLink('0', 4, 7, null);
      expect(d.line('0')!.links, isEmpty);
    });

    test('are split with their line', () {
      final d = NoteDoc.of(note(['one two']));
      d.setBold('0', 2, 6, on: true);
      d.type('0', 'one\n two');
      expect(d.lines[0].bold, [const Span(2, 3)]);
      expect(d.lines[1].bold, [const Span(0, 3)]);
    });
  });

  group('undo', () {
    test('goes back word by word, and forward again', () {
      final d = NoteDoc.of(note(['']));
      write(d, '0', 'one two');
      d.make('0', 'h');
      d.undo();
      expect(d.line('0')!.t, 'p');
      expect(d.undo(), (line: '0', at: 4));
      expect(d.line('0')!.s, 'one ');
      d.undo();
      expect(d.line('0')!.s, '');
      expect(d.canUndo, isFalse);
      d.redo();
      d.redo();
      expect(d.line('0')!.s, 'one two');
      d.redo();
      expect(d.line('0')!.t, 'h');
      d.undo();
      write(d, '0', '!');
      expect(d.canRedo, isFalse);
    });

    test('brings a removed line back', () {
      final d = NoteDoc.of(note(['One', 'Two']));
      d.type('0', 'One\nand a half');
      d.removeLine('1');
      d.undo();
      d.undo();
      expect([for (final l in d.lines) l.s], ['One', 'Two']);
    });

    test('leaves alone what another device wrote since', () {
      final a = Desk(note(['One', 'Two']));
      a.doc.type('0', 'One!');
      a.doc.type('1', 'Two!');
      a.save();
      a.hear({
        'p/1': {'o': placeOf(1), 't': 'p', 's': 'Theirs'},
      });
      a.doc.undo();
      expect(a.words, ['One', 'Theirs']);
    });
  });

  group('saving', () {
    test('writes only what changed', () {
      final a = Desk(note(['One', 'Two']));
      expect(a.save(), isEmpty);
      a.doc.type('1', 'Two!');
      a.doc.setTitle('Trips');
      expect(a.save().keys, unorderedEquals(['title', 'p/1']));
      expect(a.save(), isEmpty);
      a.doc.removeLine('0');
      expect(a.save(), {'p/0': null});
    });

    test('what was not kept is saved again', () {
      final a = NoteDoc.of(note(['One']));
      a.type('0', 'One!');
      final out = a.takeChanges();
      a.failed(out);
      expect(a.takeChanges(), out);
    });

    test('a note without paragraphs gets the same ones on every device', () {
      final (a, b) = (
        Desk(thing('note', {'text': 'Flour\nWater'})),
        Desk(thing('note', {'text': 'Flour\nWater'})),
      );
      a.doc.type('t0', 'Flour, 500 g');
      b.doc.type('t1', 'Water, 325 g');
      final (x, y) = (a.save(), b.save());
      expect(x['text'], isNull);
      a.hear(y);
      expect(a.words, ['Flour', 'Water, 325 g'], reason: 'the later one of each paragraph');
      b.hear(x);
    });

    test('a text stays one until it gets what words cannot hold', () {
      final a = Desk(thing('text', {'text': 'Wi-Fi at the cabin'}));
      a.doc.type('t0', 'Wi-Fi at the cabin: pine');
      expect(a.save(), {'text': 'Wi-Fi at the cabin: pine'});
      a.doc.setBold('t0', 0, 5, on: true);
      final out = a.save();
      expect((out['kind'], out['text'], out.containsKey('p/t0')), ('note', null, true));
      expect(a.t.kind, 'note');
    });

    test('a list keeps its ticks when a line changes or goes', () {
      final ticks = [for (final (f, _) in tickLines('Milk\nEggs\nTea')) f];
      final a = Desk(
        thing('list', {'title': 'Shopping', 'text': 'Milk\nEggs\nTea', ticks[1]: true}),
      );
      a.doc.type(a.doc.lines[1].id, 'Six eggs');
      final out = a.save();
      expect(out, {
        'text': 'Milk\nSix eggs\nTea',
        ticks[1]: null,
        tickLines('Six eggs').first.$1: true,
      });
      a.doc.type(a.doc.lines.last.id, 'Tea\n');
      expect(a.save(), isEmpty, reason: 'an empty line is only a place to write');
      expect(a.doc.removeDone(), 1);
      expect(a.save()['text'], 'Milk\nTea');
      expect(a.doc.kind, 'list');
    });
  });

  group('two devices at once', () {
    test('both paragraphs stay, in whatever order they arrive', () {
      final (a, b) = (Desk(note(['One', 'Two'])), Desk(note(['One', 'Two'])));
      a.doc.type('0', 'One from A');
      b.doc.type('1', 'Two from B');
      final (x, y) = (a.save(), b.save());
      a.hear(y);
      b.hear(x);
      expect(a.words, ['One from A', 'Two from B']);
      expect(b.words, a.words);
    });

    test('a line that is being written here stays, the others come in', () {
      final a = Desk(note(['One', 'Two']));
      a.doc.type('0', 'One here');
      a.hear({
        'p/0': {'o': placeOf(0), 't': 'p', 's': 'One there'},
        'p/1': {'o': placeOf(1), 't': 'check', 's': 'Two there', 'done': true},
        'p/9': {'o': placeOf(5), 't': 'p', 's': 'New there'},
      });
      expect(a.words, ['One here', 'Two there', 'New there']);
      expect(a.save().keys, ['p/0']);
    });

    test('an answer from before the last change does not take letters away', () {
      final a = Desk(note(['One']));
      final before = a.t;
      a.doc.type('0', 'One t');
      final one = put(before, a.doc.takeChanges());
      a.doc.type('0', 'One tw');
      final two = put(one, a.doc.takeChanges());
      a.doc
        ..take(before)
        ..take(one);
      expect(a.words, ['One tw']);
      a.doc.take(two);
      expect(a.words, ['One tw']);
      // From here on the same words again are somebody else's change.
      a.doc.take(before);
      expect(a.words, ['One']);
    });

    test('two lines at the same place: one more fits between and behind them', () {
      final d = NoteDoc.of(
        thing('note', {
          for (final id in ['a', 'b', 'c']) 'p/$id': {'o': 'V', 't': 'p', 's': id},
        }),
      );
      d.type('a', 'a\nnew');
      expect([for (final l in d.lines) l.s], ['a', 'new', 'b', 'c']);
    });

    test('a line removed there goes here, unless it was written on', () {
      final a = Desk(note(['One', 'Two', 'Three']));
      a.doc.type('1', 'Two!');
      a.hear({'p/0': null, 'p/1': null});
      expect(a.words, ['Two!', 'Three']);
      expect(a.save().keys, ['p/1']);
    });
  });

  test('what a newer yfme wrote in a line stays', () {
    final a = Desk(
      thing('note', {
        'p/a': {'o': 'a', 't': 'p', 's': 'One', 'colour': 'sun'},
      }),
    );
    a.doc.type('a', 'One!');
    expect(object(a.save()['p/a'])['colour'], 'sun');
  });

  test('a cursor moves with the words around it', () {
    expect(moved('one two', 'zero one two', 4), 9);
    expect(moved('one two', 'one two three', 3), 3);
    expect(moved('one two', 'one', 7), 3);
  });
}
