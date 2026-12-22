import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/links.dart';

void main() {
  WayIn? of(String s) => WayIn.of(Uri.parse(s));
  String page(String s) => (of(s)! as PageWay).address;

  test('pages, by both ways of writing', () {
    expect(page('yfme://thing/pasta'), '/thing/pasta');
    expect(page('yfme:/thing/pasta'), '/thing/pasta');
    expect(page('yfme:search?q=red%20shoes&evil=1'), '/search?q=red+shoes');
    expect(page('yfme://drop'), '/drop');
  });

  test('nothing else opens anything', () {
    for (final s in [
      'yfme://settings',
      'yfme://backup?tab=restore',
      'yfme://hidden',
      'yfme:',
      'https://qa-p1.github.io/yfme/',
      'https://qa-p1.github.io/other/#p=x',
      'https://evil.example/yfme/#p=x',
      'http://qa-p1.github.io/yfme/#p=x',
      'https://qa-p1.github.io.evil.example/yfme/#g=x',
    ]) {
      expect(of(s), isNull, reason: s);
    }
  });

  test('pairing shows who it is, a gift only that it is one', () {
    final data = base64Url
        .encode(utf8.encode(jsonEncode({'v': 1, 'n': 'Desk\n  PC'})))
        .replaceAll('=', '');
    final w = of('https://qa-p1.github.io/yfme/#p=$data')! as PairWay;
    expect(w.name, 'Desk PC');
    expect(w.link, contains('#p=$data'));
    expect((of('yfme:#p=broken')! as PairWay).name, '');
    expect(of('yfme:#g=abc'), isA<GiftWay>());
  });
}
