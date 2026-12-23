// How long the app takes to open a chat with very many things, and how long one frame takes while it scrolls. For
// `tool/measure.dart --app`, which makes the chat first and runs this in profile mode.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/ui/thing_list.dart';

import 'real_app.dart';

const _dir = String.fromEnvironment('CHAT');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('opens and scrolls', (t) async {
    final app = RealApp(t, Directory(_dir));
    final watch = Stopwatch()..start();
    await app.start(settle: false);
    if (!app.core.now.setUp) await app.core.run(const Setting('set_up', true));
    await app.until(() => find.textContaining('number').evaluate().isNotEmpty, 'the chat');
    final opened = watch.elapsedMilliseconds;
    await app.rest(2000);
    await app.tap(find.textContaining('Show'));
    await app.rest(1000);

    final frames = <double>[];
    void note(List<FrameTiming> all) =>
        frames.addAll(all.map((f) => f.buildDuration.inMicroseconds / 1000));
    SchedulerBinding.instance.addTimingsCallback(note);
    final list = find.descendant(
      of: find.byType(ThingList),
      matching: find.byType(CustomScrollView),
    );
    for (var i = 0; i < 25; i++) {
      await t.fling(list, const Offset(0, 1500), 6000);
      await app.rest(400);
    }
    // The timings come in bunches.
    await app.rest(1500);
    SchedulerBinding.instance.removeTimingsCallback(note);
    frames.sort();
    double at(double p) => frames[((frames.length - 1) * p).round()];
    // The one line that `tool/measure.dart` looks for.
    debugPrint(
      'MEASURED ${jsonEncode({
        'open_app_ms': opened,
        'frame_ms': {'middle': at(.5), 'p95': at(.95), 'worst': at(1), 'tries': frames.length},
      })}',
    );
    expect(frames, isNotEmpty);
    await app.stop();
  });
}
