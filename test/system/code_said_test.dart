import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/system/codes.dart';

void main() {
  test('a Wi-Fi goes into its code and back, whatever is in its name', () {
    for (final w in const [
      WifiNet(name: 'Home', password: 'secret'),
      WifiNet(name: r'Caf;e: "1,2" \o/', password: r'a;b:c,d\e"f'),
      WifiNet(name: 'Open', type: 'nopass'),
      WifiNet(name: 'Shy', password: 'x y z ', type: 'SAE', hidden: true),
    ]) {
      expect(WifiNet.of(w.code), w, reason: w.code);
    }
    expect(WifiNet.of('WIFI:S:"1234";P:abc;T:WPA;;')?.name, '1234');
    expect(WifiNet.of('WIFI:T:WPA;;'), isNull);
    expect(WifiNet.of('hello'), isNull);
  });

  test('visiting cards', () {
    final a = personIn(
      'BEGIN:VCARD\r\nVERSION:3.0\r\nN:Reed;Sam;;;\r\nFN:Sam Reed\r\n'
      'TEL;TYPE=CELL:+44 555 0100\r\nitem1.EMAIL:sam@example.com\r\n'
      'ADR;TYPE=HOME:;;1 High St;Newcastle;;NE1;UK\r\nEND:VCARD',
    );
    expect(a!.name, 'Sam Reed');
    expect(a.lines, ['+44 555 0100', 'sam@example.com', '1 High St, Newcastle, NE1, UK']);
    final b = personIn('MECARD:N:Reed,Sam;TEL:5550100;EMAIL:sam@example.com;;');
    expect(b!.name, 'Sam Reed');
    expect(b.lines, ['5550100', 'sam@example.com']);
    expect(personIn(b.card)!.name, 'Sam Reed');
    expect(personIn(cardOf('A; B', phone: '1,2'))!.name, 'A; B');
    expect(personIn('nobody'), isNull);
  });

  test('what a line of a contact is good for', () {
    expect(reachBy('+44 (0) 555-0100'), ReachBy.phone);
    expect(reachBy('sam@example.com'), ReachBy.mail);
    expect(reachBy('www.example.com'), ReachBy.site);
    expect(reachBy('1 High St, Newcastle'), ReachBy.address);
    expect(dialled('+44 (0) 555-0100'), '+4405550100');
  });

  test('what a code says', () {
    expect(CodeSaid.of('https://example.com/a'), isA<CodeSaidLink>());
    expect(CodeSaid.of('www.example.com'), isA<CodeSaidLink>());
    expect(CodeSaid.of('WIFI:S:x;P:y;;'), isA<CodeSaidWifi>());
    expect(CodeSaid.of('geo:54.97,-1.61'), isA<CodeSaidPlace>());
    expect(CodeSaid.of('BEGIN:VCARD\nFN:Sam\nEND:VCARD'), isA<CodeSaidPerson>());
    expect(CodeSaid.of('https://qa-p1.github.io/yfme/#p=abc'), isA<CodeSaidDevice>());
    expect((CodeSaid.of('5012345678900') as CodeSaidText).text, '5012345678900');
    expect((CodeSaid.of('tel:+445550100') as CodeSaidText).text, '+445550100');
    expect((CodeSaid.of('100% sure') as CodeSaidText).text, '100% sure');
  });
}
