// The whole app on the real core, in a folder of its own. For the tests beside this file.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/app/app.dart';
import 'package:yfme/app/boot.dart' as boot;
import 'package:yfme/app/services.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/real_core.dart';
import 'package:yfme/src/rust/api.dart' as rust;

/// Ends the core of this process, if one runs.
void endCore() => rust.stop();

class RealApp {
  RealApp(this.t, this.dir, {this.name = 'Desk PC'});

  final WidgetTester t;
  final Directory dir;
  final String name;
  late CoreApi core;
  int _starts = 0;

  /// Starts it as `main` does, only with this folder and without the windows and the tray of a computer.
  Future<void> start({
    Future<AppServices> Function(CoreApi core)? services,
    bool settle = true,
  }) async {
    await t.pumpWidget(
      Start(
        key: ValueKey(_starts++),
        boot: () async {
          try {
            await boot.startRust();
          } on Object catch (e) {
            debugPrint('The core was not loaded: $e');
            rethrow;
          }
          return core = await RealCore.start({
            ...await boot.config(),
            'dir': dir.path,
            'name': name,
          });
        },
        services: services,
        showRunning: () async => false,
        quit: () async {},
      ),
    );
    await until(() => find.byType(Yfme).evaluate().isNotEmpty, 'the core starts');
    if (settle) await rest();
  }

  /// Ends the core, as quitting does.
  Future<void> stop() async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
    rust.stop();
    await rest();
  }

  /// Draws until [ok] is true. The real core takes the time it takes.
  Future<void> until(bool Function() ok, String what, {int seconds = 30}) async {
    final watch = Stopwatch()..start();
    while (!ok()) {
      if (watch.elapsed.inSeconds >= seconds) {
        final words = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).nonNulls;
        fail('$what: not after $seconds seconds. On the screen: ${words.join(' | ')}');
      }
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> see(String text, {int seconds = 30}) =>
      until(() => find.textContaining(text).evaluate().isNotEmpty, 'see “$text”', seconds: seconds);

  /// A moment, in which pages move and answers come.
  Future<void> rest([int ms = 600]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tap(Finder what) async {
    await until(() => what.evaluate().isNotEmpty, 'find $what');
    await t.ensureVisible(what.first);
    await t.pump();
    // A message may lie over it for a moment.
    await until(() => what.hitTestable().evaluate().isNotEmpty, 'reach $what');
    await t.tap(what.hitTestable().first);
    await rest();
  }

  Future<void> tapText(String text) => tap(find.text(text));

  GoRouter get router => GoRouter.of(t.element(find.byType(Scaffold).first));

  Future<void> go(String address) async {
    router.go(address);
    await rest();
  }

  Future<void> key(LogicalKeyboardKey key) async {
    await t.sendKeyEvent(key);
    await rest();
  }

  /// A file of the person, outside the chat's folder.
  File file(String name, List<int> bytes) => File(p.join(dir.parent.path, 'own', name))
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}
