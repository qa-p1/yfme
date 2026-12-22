import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../desk/tray.dart';
import '../system/links.dart';
import '../system/windows.dart';
import 'app.dart';
import 'binding.dart';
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
  // The other systems hand it to the plugin themselves.
  final link = !Platform.isLinux
      ? null
      : words.map(Uri.tryParse).nonNulls.where((u) => WayIn.of(u) != null).firstOrNull;
  runApp(
    Start(
      services: AppServices.system,
      overrides: [
        linksInProvider.overrideWithValue(SystemLinks(first: link)),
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
