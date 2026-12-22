import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfme/core/fake/pictures.dart';
import 'package:yfme/core/models.dart';
import 'package:yfme/ui/pictures.dart';

import 'shots.dart';

void main() {
  testWidgets('a shot is written at double size, light and dark', (t) async {
    for (final n in ['light', 'dark']) {
      final f = File('build/shots/own-test-$n.png');
      if (f.existsSync()) f.deleteSync();
    }
    await shoot(t, 'own-test', const YfPage(title: 'A page', children: [Icon(Ph.paperPlaneRight)]));
    for (final n in ['light', 'dark']) {
      final png = File('build/shots/own-test-$n.png').readAsBytesSync();
      final size = [
        for (final at in [18, 22]) png[at] << 8 | png[at + 1],
      ];
      expect(size, [780, 1688], reason: n);
    }
  });

  testWidgets('every drawn picture draws, and is on the screen in the first frame', (t) async {
    final names = {
      for (final scene in const [
        'pasta', 'lifting', 'shoe', 'mountains', 'room', 'house', 'receipt', 'map', 'cabin', //
      ])
        scene: FileRef(name: 'a.jpg', root: '$scene.x', mime: 'image/jpeg', size: 1),
    };
    await shoot(
      t,
      'scenes',
      size: const Size(800, 900),
      dark: false,
      Scaffold(
        body: Builder(
          builder: (context) => GridView.count(
            crossAxisCount: 3,
            children: [
              for (final e in names.entries)
                Image(image: Pictures.of(context)(e.value)!, fit: BoxFit.contain),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(RawImage), findsNWidgets(names.length));
    for (final i in t.widgetList<RawImage>(find.byType(RawImage))) {
      expect(i.image, isNotNull);
    }
    expect(FakePicture.of(Uri.parse('fake:///pasta.x/a.jpg')), isA<ImageProvider>());
  });
}
