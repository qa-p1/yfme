// Goes through every page of the real app on the real core and keeps a picture of each, to look at them.
//
//   TOUR_DIR=<folder with a chat> TOUR_TO=<folder for the pictures> flutter test integration_test/tour.dart -d linux
//
// A chat that is empty is filled with one thing of each kind first. TOUR_DARK=1 shows it at night.
// TOUR_PAGES can name the pages to open, with spaces between them. Without it, all that need no thing are opened, and each
// thing of the chat.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/app/router.dart';
import 'package:yfme/app/services.dart';
import 'package:yfme/core/core_api.dart';

import 'real_app.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('every page', timeout: const Timeout(Duration(minutes: 20)), (t) async {
    final env = Platform.environment;
    final to = Directory(env['TOUR_TO']!)..createSync(recursive: true);
    final app = RealApp(t, Directory(env['TOUR_DIR']!));
    final size = (env['TOUR_SIZE'] ?? '1280x800').split('x').map(double.parse).toList();
    t.view
      ..physicalSize = Size(size[0], size[1])
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await app.start(services: AppServices.system);
    if (!app.core.now.setUp) await app.core.run(const Setting('set_up', true));
    if (env['TOUR_DARK'] == '1') await app.core.run(const Setting('look', 'dark'));
    if ((await app.core.things(const Query(), limit: 1)).things.isEmpty) await _fill(app);
    await app.rest(2000);

    var n = 0;
    Future<void> take(String name) async {
      final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
      final picture = await layer.toImage(Offset.zero & t.view.physicalSize);
      final png = await picture.toByteData(format: ui.ImageByteFormat.png);
      final file =
          '${(++n).toString().padLeft(2, '0')} ${name.replaceAll(RegExp(r'[^\w]+'), '_')}.png';
      File('${to.path}/$file').writeAsBytesSync(png!.buffer.asUint8List());
    }

    final things = (await app.core.things(const Query(clips: true), limit: 40)).things;
    final given = (env['TOUR_PAGES'] ?? '').split(' ').where((x) => x.isNotEmpty).toList();
    final pages = given.isNotEmpty
        ? given
        : [
            for (final r in allRoutes)
              if (!r.contains(':')) r,
            for (final x in things) ...['/thing/${x.id}', '/hold/${x.id}'],
          ];
    for (final page in pages) {
      await app.go(page);
      await app.rest(1500);
      await take(page);
      for (Object? e = t.takeException(); e != null; e = t.takeException()) {
        debugPrint('TOUR $page: $e');
      }
      if (find.byType(ErrorWidget).evaluate().isNotEmpty) debugPrint('TOUR $page: an error widget');
    }
  });
}

/// One of each kind.
Future<void> _fill(RealApp app) async {
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  for (final d in [
    const Drop(text: 'The gate code of the cabin is under the stone'),
    const Drop(text: '18% of 129'),
    const Drop(kind: 'note', title: 'Cabin weekend', text: 'Bring the big pot.\nMeet at eight.'),
    const Drop(kind: 'list', title: 'Camping', text: 'Tent\nTorch\nRope'),
    const Drop(
      kind: 'place',
      title: 'Home',
      text: 'Blue door',
      more: {
        'place': {'lat': 54.9743, 'lon': -1.6087, 'metres': 20},
        'tag/home': true,
      },
    ),
    const Drop(
      kind: 'contact',
      title: 'Sam Reed',
      text: '+44 555 0100\nsam@example.com\n1 High St, Newcastle',
    ),
    const Drop(kind: 'code', title: 'Guests', text: 'WIFI:T:WPA;S:Guests;P:open sesame;;'),
    const Drop(kind: 'code', text: 'git stash pop'),
    Drop(
      kind: 'event',
      title: 'Dentist',
      remind: Remind(at: tomorrow, text: 'Dentist'),
    ),
    const Drop(text: 'https://maps.google.com/?q=54.97,-1.61'),
    Drop(files: [DropFile(path: app.file('Song.txt', 'snow on the roof'.codeUnits).path)]),
  ]) {
    await app.core.drop(d);
  }
}
