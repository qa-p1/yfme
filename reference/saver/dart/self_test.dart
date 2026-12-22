/// Release-build smoke test, used only by CI: with `YFDM_SELFTEST=<file>` set,
/// the app checks its own engine and extractor, writes a report and quits.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../src/rust/api/engine.dart' as rust;
import '../src/rust/api/types.dart' as rt;
import 'extractor.dart';
import 'models.dart';
import 'resolver.dart';

Future<void> runSelfTest(String reportPath, String dataDir) async {
  final report = <String, Object?>{};
  Future<void> step(String name, Future<Object?> Function() f) async {
    final sw = Stopwatch()..start();
    try {
      report[name] = {
        'ok': true,
        'result': await f().timeout(const Duration(minutes: 3)),
        'ms': sw.elapsedMilliseconds,
      };
    } catch (e) {
      report[name] = {'ok': false, 'error': '$e', 'ms': sw.elapsedMilliseconds};
    }
  }

  await step(
    'js',
    () => rust.jsEval(script: 'console.log([1,2,3].map(x => x * 2).join(","))'),
  );
  await step('extractor', () async {
    await Extractor.instance
        .probe('https://www.w3schools.com/html/mov_bbb.mp4')
        .catchError((_) => <String, Object?>{});
    return Extractor.instance.info;
  });
  final resolver = Resolver();
  await step('page', () async {
    final r = await resolver.resolve(
      'https://www.ted.com/talks/dan_dennett_on_our_consciousness',
    );
    if (r.video.isEmpty) throw StateError('no video choices: ${r.kind.name}');
    return {
      'kind': r.kind.name,
      'title': r.title,
      'video': r.video.map((c) => c.label).toList(),
      'audio': r.audio.length,
    };
  });
  await step('download', () async {
    final r = await resolver.resolve(
      'https://www.w3schools.com/html/mov_bbb.mp4',
    );
    final c = r.files.first;
    final plan = c.plan as EnginePlan;
    final done = Completer<String>();
    final sub = rust.engineEvents().listen((e) {
      if (e.id != 'selftest') return;
      if (e.state == rt.JobState.done) done.complete(e.path);
      if (e.state == rt.JobState.failed) {
        done.completeError(e.error ?? 'failed');
      }
    });
    await rust.jobStart(
      spec: rt.JobSpec(
        id: 'selftest',
        dir: '$dataDir/selftest',
        stem: 'selftest',
        ext: plan.ext,
        mux: false,
        parts: [
          rt.PartSpec(
            kind: rt.PartKind.http,
            url: plan.parts.first.url,
            headers: const [],
            ext: plan.ext,
            segmentUrls: const [],
          ),
        ],
      ),
    );
    final path = await done.future;
    await sub.cancel();
    return {'path': path, 'bytes': File(path).lengthSync()};
  });
  File(reportPath)
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
  exit(report.values.every((v) => (v as Map)['ok'] == true) ? 0 : 1);
}
