import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../desk/tray.dart';
import '../system/links.dart';
import '../system/windows.dart';
import 'app.dart';
import 'binding.dart';
import 'boot.dart';
import 'services.dart';
import 'windows.dart';

/// Starts yfme, or the page of one of its small windows, which has an engine of its own and comes here too.
Future<void> runYfme(List<String> words) async {
  YfBinding.ensure();
  final desk = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  final small = desk ? await smallWindowHere() : null;
  if (small != null) {
    return runApp(
      Start(
        first: small.which.address,
        // It never ends the app, and never calls a second one to the front.
        showRunning: () async => false,
        quit: () async {},
        overrides: [smallWindowProvider.overrideWithValue(small)],
      ),
    );
  }
  final windows = desk ? SystemDeskWindows() : null;
  final given = Given.of(words);
  runApp(
    Start(
      services: AppServices.system,
      showRunning: () => askRunning(given),
      overrides: [
        // The other systems hand a link to the plugin themselves.
        linksInProvider.overrideWithValue(SystemLinks(first: Platform.isLinux ? given.link : null)),
        givenProvider.overrideWithValue(given.paths),
        ..._own(windows),
      ],
    ),
  );
  // Started with the computer: only the tray.
  if (words.contains('--hidden')) {
    await WidgetsBinding.instance.endOfFrame;
    windows?.hideMain();
  }
}

/// What only yfme's own window has.
List<Override> _own(DeskWindows? windows) => [
  if (windows != null) ...[
    deskWindowsProvider.overrideWithValue(windows),
    trayProvider.overrideWithValue(SystemTray()),
  ],
];
