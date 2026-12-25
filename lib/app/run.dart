import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../desk/drop_target.dart';
import '../desk/tray.dart';
import '../system/links.dart';
import '../system/windows.dart';
import 'app.dart';
import 'binding.dart';
import 'boot.dart';
import 'services.dart';
import 'smoke.dart';
import 'windows.dart';

/// Starts yfme, or the page of one of its small windows, which has an engine of its own and comes here too.
Future<void> runYfme(List<String> words) async {
  YfBinding.ensure();
  final desk = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  final small = desk ? await smallWindowHere() : null;
  if (desk) {
    answerSmoke(switch (small) {
      SystemSmall(:final which) => which.name,
      _ => 'main',
    });
  }
  if (small != null) return runApp(_small(small, null));
  final views = Platform.isWindows ? ViewsInOne() : null;
  final windows = desk ? SystemDeskWindows(views: views) : null;
  final given = Given.of(words);
  final own = Start(
    services: AppServices.system,
    showRunning: () => askRunning(given),
    overrides: [
      // The other systems hand a link to the plugin themselves.
      linksInProvider.overrideWithValue(SystemLinks(first: Platform.isLinux ? given.link : null)),
      givenProvider.overrideWithValue(given.paths),
      ..._own(windows),
    ],
  );
  views == null
      ? runApp(own)
      : runWidget(AllViews(views: views, main: own, small: (w) => _small(w, w.drags.stream)));
  // Started with the computer: only the tray.
  if (words.contains('--hidden')) {
    await WidgetsBinding.instance.endOfFrame;
    windows?.hideMain();
  }
}

/// The page of a small window.
Widget _small(SmallWindow small, Stream<Dragged>? drags) => Start(
  first: switch (small) {
    SystemSmall(:final which) || SmallInOne(:final which) => which.address,
    _ => null,
  },
  // It never ends the app, and never calls a second one to the front.
  showRunning: () async => false,
  quit: () async {},
  overrides: [
    smallWindowProvider.overrideWithValue(small),
    if (drags != null) draggedProvider.overrideWithValue(drags),
  ],
);

/// What only yfme's own window has.
List<Override> _own(DeskWindows? windows) => [
  if (windows != null) ...[
    deskWindowsProvider.overrideWithValue(windows),
    trayProvider.overrideWithValue(SystemTray()),
  ],
];
