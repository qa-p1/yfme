import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect, instantiateImageCodec;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfme/core/failure.dart';
import 'package:yfme/saver/ffmpeg.dart';
import 'package:yfme/system/films_ffmpeg.dart';
import 'package:yfme/system/video_tools.dart';

/// The ffmpeg that is shipped when `tool/fetch_tools.dart` was run, or the one on the PATH. YFME_FFMPEG names another.
String? _find() => findFfmpeg(beside: '${Directory.current.path}/tool/cache', needed: true);

Matcher fails(String code) => throwsA(AppFailure(code));

void main() {
  final ffmpeg = _find();
  final skip = ffmpeg == null ? 'no ffmpeg on this computer: dart run tool/fetch_tools.dart' : null;
  late Directory all;
  late String film;
  late Directory dir;
  late VideoTools tools;

  Future<void> make(String to, List<String> words) async {
    final r = await Process.run(ffmpeg!, ['-v', 'error', '-y', ...words, to]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  setUpAll(() async {
    all = Directory.systemTemp.createTempSync('yfme-film');
    if (ffmpeg == null) return;
    // Noise, because a drawn picture is far easier to pack than one from a camera. One beep a second, with a white
    // picture at the same time, shows whether the sound is in step. A key picture every second.
    film = p.join(all.path, 'Nonna\'s "best" pasta & more.mp4');
    await make(film, [
      '-f',
      'lavfi',
      '-i',
      'testsrc2=s=1280x720:r=30:d=5,noise=alls=14:allf=t,' //
          "drawbox=c=white:t=fill:enable='lt(mod(t,1),0.1)'",
      '-f', 'lavfi', '-i', r"aevalsrc='if(lt(mod(t,1),0.1),0.8*sin(2*PI*1000*t),0)':s=44100:d=5",
      '-c:v', 'mpeg4', '-b:v', '8M', '-g', '30', '-sc_threshold', '1000000000', '-c:a', 'aac', //
      '-metadata', 'title=  Stream #0:9: Video: lies, 9x9, 1 kb/s',
    ]);
  });
  tearDownAll(() => all.deleteSync(recursive: true));
  setUp(() {
    dir = Directory(p.join(all.path, 'out ${DateTime.now().microsecondsSinceEpoch} "%d"'));
    tools = VideoTools(folder: dir.path, films: FfmpegFilms(ffmpeg));
  });

  bool nothingLeft() =>
      !dir.existsSync() || dir.listSync(recursive: true).whereType<File>().isEmpty;

  void near(Duration a, Duration b, [int ms = 100]) =>
      expect((a - b).inMilliseconds.abs(), lessThanOrEqualTo(ms), reason: '$a is not $b');

  /// When it beeps, and when the picture turns white: seconds.
  Future<(List<double>, List<double>)> beats(String path) async {
    final sound = await Process.run(ffmpeg!, [
      '-hide_banner', '-nostats', '-i', path, '-map', '0:a:0', //
      '-af', 'silencedetect=noise=-20dB:d=0.3', '-f', 'null', '-',
    ]);
    final light = await Process.run(ffmpeg, [
      '-hide_banner', '-nostats', '-i', path, '-map', '0:v:0', //
      '-vf', 'negate,blackdetect=d=0.03:pic_th=0.95:pix_th=0.15', '-f', 'null', '-',
    ]);
    List<double> of(String s, String word) => [
      for (final m in RegExp('$word:? ?([\\d.]+)').allMatches(s)) double.parse(m[1]!),
    ];
    // The quiet at the very end is over too, without a beep.
    final end = (await tools.probe(path)).length.inMilliseconds / 1000 - 0.15;
    return (
      of('${sound.stderr}', 'silence_end').where((t) => t < end).toList(),
      of('${light.stderr}', 'black_start'),
    );
  }

  Future<void> inStep(String path, int most) async {
    final (beeps, flashes) = await beats(path);
    expect(beeps, isNotEmpty);
    for (final b in beeps) {
      final gap = [for (final f in flashes) (f - b).abs()].fold(9.0, (a, x) => x < a ? x : a);
      expect(gap * 1000, lessThan(most), reason: 'beeps $beeps, flashes $flashes');
    }
  }

  test('what a video is', () async {
    final i = await tools.probe(film);
    near(i.length, const Duration(seconds: 5), 40);
    expect((i.w, i.h, i.lines, i.hasSound, i.hasPicture), (1280, 720, 720, true, true));
    expect(i.fps, 30);
    expect(i.bytes, File(film).lengthSync());
    expect(i.videoBits + i.soundBits, closeTo(i.bytes * 8 / 5, i.bytes * 8 / 5 * 0.05));
    expect(i.soundCodec, 'aac');
  }, skip: skip);

  test('what is not a video', () async {
    final text = File(p.join(all.path, 'notes.mp4'))..writeAsStringSync('only words');
    await expectLater(tools.probe(text.path), fails('damaged'));
    await expectLater(tools.probe(p.join(all.path, 'gone.mp4')), fails('not_found'));
    // A list of addresses that says it is a video: ffmpeg would follow them.
    final list = File(p.join(all.path, 'list.mp4'))
      ..writeAsStringSync(
        '#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXTINF:5,\nfile:$film\n#EXT-X-ENDLIST\n',
      );
    await expectLater(tools.probe(list.path), fails('damaged'));
    await expectLater(
      tools.trim(film, from: Duration.zero, to: Duration.zero).done,
      fails('refused'),
    );
    await expectLater(tools.shrink(text.path, lines: 480).done, fails('damaged'));
    expect(nothingLeft(), true);
  }, skip: skip);

  test('a cut on a key picture keeps every bit as it was', () async {
    final w = tools.trim(film, from: const Duration(seconds: 2), to: const Duration(seconds: 4));
    final out = (await w.done)!;
    final i = await tools.probe(out);
    near(i.length, const Duration(seconds: 2));
    expect(i.codec, 'mpeg4', reason: 'not encoded again');
    expect(p.basename(out), startsWith("Nonna's best pasta & more"));
    expect(p.extension(out), '.mp4');
    expect(File(film).existsSync(), true);
    await inStep(out, 80);
  }, skip: skip);

  test('a cut between two is exact, with the sound in step', () async {
    final w = tools.trim(
      film,
      from: const Duration(milliseconds: 1500),
      to: const Duration(milliseconds: 4200),
    );
    final out = (await w.done)!;
    final i = await tools.probe(out);
    near(i.length, const Duration(milliseconds: 2700));
    expect((i.w, i.h), (1280, 720));
    await inStep(out, 80);
    final (beeps, _) = await beats(out);
    expect(beeps.first, closeTo(0.5, 0.05));
  }, skip: skip);

  test(
    'smaller, about as large as it says before',
    () async {
      final before = await tools.probe(film);
      for (final lines in [480, 360]) {
        final steps = <double>[];
        final w = tools.shrink(film, lines: lines)..steps.listen(steps.add);
        final i = await tools.probe((await w.done)!);
        final said = VideoTools.shrunkSize(before, lines: lines);
        expect(i.bytes, closeTo(said, said * 0.15), reason: '$lines lines');
        expect(i.lines, lines);
        expect(i.w.isEven, true);
        near(i.length, before.length);
        expect(steps.last, 1);
        expect(steps, [...steps]..sort());
        expect(i.bytes, lessThan(before.bytes));
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('a part of the picture, with something drawn over it', () async {
    final before = await tools.probe(film);
    final red = p.join(all.path, 'red.png');
    // Red on its left half, clear on its right.
    await make(red, [
      '-f', 'lavfi', '-i', 'color=red:s=100x100,format=rgba', //
      '-vf', "geq=r='255':g=0:b=0:a='if(lt(X,50),255,0)'", '-frames:v', '1',
    ]);
    const part = Rect.fromLTWH(.5, 0, .5, 1);
    final out = (await tools
        .shrink(film, lines: before.lines, part: part, over: red, to: const Duration(seconds: 2))
        .done)!;
    final i = await tools.probe(out);
    expect((i.w, i.h), (before.w ~/ 2, before.h));
      // Never more than it says; a still picture needs less.
      final said = VideoTools.shrunkSize(before, lines: before.lines, part: part, length: i.length);
      expect(i.bytes, lessThan(said * 1.15));
    final shot = await tools.frame(out, const Duration(seconds: 1), widest: 64);
    final codec = await instantiateImageCodec(await File(shot).readAsBytes());
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    int at(double x, int c) =>
        data.getUint8(((image.height ~/ 2) * image.width + (image.width * x).round()) * 4 + c);
    expect(at(.2, 0), greaterThan(200));
    expect(at(.2, 1), lessThan(60));
    expect((at(.8, 0) > 200 && at(.8, 1) < 60), isFalse);
  }, skip: skip);

  test('which pixels are cut', () {
    const i = VideoInfo(length: Duration(seconds: 5), w: 1080, h: 1920);
    expect(VideoTools.cutOf(i, null), isNull);
    expect(VideoTools.cutOf(i, const Rect.fromLTWH(0, 0, 1, 1)), isNull);
    expect(VideoTools.cutOf(i, const Rect.fromLTWH(.1, .25, .5, .5)), (108, 480, 540, 960));
    expect(VideoTools.cutOf(i, const Rect.fromLTWH(1, 1, 1, 1)), (1064, 1904, 16, 16));
    expect(VideoTools.made(i, lines: 1080).$1, 1080);
  });

  test('only the sound', () async {
    final out = (await tools.sound(film).done)!;
    final i = await tools.probe(out);
    expect((i.hasPicture, i.soundCodec, p.extension(out)), (false, 'aac', '.m4a'));
    near(i.length, const Duration(seconds: 5));
    expect(i.bytes, closeTo(VideoTools.soundSize(await tools.probe(film)), 3000));

    final webm = p.join(all.path, 'a.webm');
    await make(webm, ['-i', film, '-t', '2', '-vn', '-c:a', 'libopus']);
    final made = await tools.probe((await tools.sound(webm).done)!);
    expect(made.soundCodec, 'aac', reason: 'Opus does not play everywhere');
    final mute = p.join(all.path, 'mute.mp4');
    await make(mute, ['-i', film, '-t', '1', '-an', '-c', 'copy']);
    await expectLater(tools.sound(mute).done, fails('not_supported'));
    await expectLater(tools.frame(webm, Duration.zero), throwsA(isA<AppFailure>()));
  }, skip: skip);

  test('a sound can be trimmed too', () async {
    final song = p.join(all.path, 'song.m4a');
    await make(song, ['-i', film, '-vn', '-c', 'copy']);
    final w = tools.trim(song, from: const Duration(seconds: 1), to: const Duration(seconds: 3));
    near((await tools.probe((await w.done)!)).length, const Duration(seconds: 2));
  }, skip: skip);

  test('a GIF, upright too', () async {
    final tall = p.join(all.path, 'tall.mp4');
    await make(tall, ['-i', film, '-t', '2', '-an', '-vf', 'crop=406:720', '-c:v', 'mpeg4']);
    final gif = (await tools.gif(tall, widest: 200, fps: 10).done)!;
    expect(p.extension(gif), '.gif');
    final i = await tools.probe(gif);
    expect((i.codec, i.w, i.h), ('gif', 200, 354));
    near(i.length, const Duration(seconds: 2), 120);
    expect(File(gif).parent.listSync(), hasLength(1), reason: 'the colours went away');
  }, skip: skip);

  test(
    'stopping leaves no file, and the original stays',
    () async {
      final long = p.join(all.path, 'long.mp4');
      await make(long, ['-stream_loop', '20', '-i', film, '-c', 'copy']);
      for (final start in [
        () => tools.shrink(long, lines: 480),
        () => tools.gif(long),
        () => tools.trim(
          long,
          from: const Duration(milliseconds: 500),
          to: const Duration(seconds: 90),
        ),
      ]) {
        final w = start();
        await w.steps.firstWhere((s) => s > 0).timeout(const Duration(seconds: 30));
        await w.stop();
        expect(await w.done, null);
        expect(nothingLeft(), true);
      }
      final early = tools.shrink(long, lines: 480);
      await early.stop();
      expect(await early.done, null);
      expect(nothingLeft(), true);
      unawaited(tools.shrink(long, lines: 480).done);
      await tools.dispose();
      expect(nothingLeft(), true);
      expect(File(long).existsSync(), true);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('pictures out of it', () async {
    final one = await tools.frame(film, const Duration(seconds: 2), widest: 320);
    expect(File(one).readAsBytesSync().sublist(0, 3), [0xff, 0xd8, 0xff]);
    final i = await tools.frame(film, const Duration(minutes: 9));
    expect(File(i).lengthSync(), greaterThan(500), reason: 'after the end: the first one');
    final some = await tools.frames(film, const Duration(seconds: 1), 3);
    expect(some, hasLength(3));
    expect(some.map((f) => File(f).existsSync()), everyElement(true));
    expect(await tools.frames(film, const Duration(seconds: 60), 24), hasLength(1));
    final inside = await tools.inside(film);
    expect((inside.w, inside.h), (1280, 720));
    expect(inside.ms, closeTo(5000, 50));
    expect(File(inside.picture!).existsSync(), true);
    await tools.clear();
    expect(nothingLeft(), true);
  }, skip: skip);

  test('a video that a phone held upright', () async {
    final turned = p.join(all.path, 'turned.mp4');
    await make(turned, ['-display_rotation', '90', '-i', film, '-t', '2', '-c', 'copy']);
    final i = await tools.probe(turned);
    expect((i.w, i.h), (720, 1280));
    final out = await tools.probe((await tools.shrink(turned, lines: 360).done)!);
    expect((out.w, out.h), (360, 640));
  }, skip: skip);

  test('very bright video becomes normal', () async {
    final hdr = p.join(all.path, 'hdr.mkv');
    final made = await Process.run(ffmpeg!, [
      '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=30:d=1', //
      '-vf', 'setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc:range=tv',
      '-pix_fmt', 'yuv420p10le', '-c:v', 'ffv1', hdr,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    expect((await tools.probe(hdr)).hdr, true);
    final out = await tools.probe((await tools.shrink(hdr, lines: 360).done)!);
    expect((out.hdr, out.lines), (false, 360));
    expect(File(await tools.frame(hdr, Duration.zero)).existsSync(), true);
  }, skip: skip);

  test('the core gives an address: that works too', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bytes = File(film).readAsBytesSync();
    server.listen((q) {
      final from = int.parse(
        RegExp(r'bytes=(\d+)-').firstMatch(q.headers.value('range') ?? '')?[1] ?? '0',
      );
      q.response
        ..statusCode = 206
        ..headers.set('content-range', 'bytes $from-${bytes.length - 1}/${bytes.length}')
        ..contentLength = bytes.length - from
        ..add(Uint8List.sublistView(bytes, from));
      q.response.close().ignore();
    });
    final at = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      pathSegments: ['token', 'root', p.basename(film)],
    );
    expect((await tools.probe('$at')).w, 1280);
    expect(File(await tools.frame('$at', const Duration(seconds: 1))).existsSync(), true);
  }, skip: skip);

  test('no ffmpeg: it says that this device cannot', () async {
    final none = VideoTools(folder: dir.path, films: FfmpegFilms(null));
    final own = File(p.join(all.path, 'x.mp4'))..writeAsStringSync('x');
    await expectLater(none.probe(own.path), fails('not_supported'));
    await expectLater(none.shrink(own.path, lines: 480).done, fails('not_supported'));
    final broken = VideoTools(folder: dir.path, films: FfmpegFilms('/nowhere/ffmpeg'));
    await expectLater(broken.probe(own.path), fails('not_supported'));
  });

  test('how large it becomes', () {
    const phone = VideoInfo(
      length: Duration(minutes: 1),
      w: 3840,
      h: 2160,
      bytes: 375000000,
      fps: 60,
      videoBits: 50000000,
      soundCodec: 'aac',
      soundBits: 192000,
    );
    expect(VideoTools.fit(phone, 1080), (1920, 1080));
    final sizes = [
      for (final l in [1080, 720, 480]) VideoTools.shrunkSize(phone, lines: l),
    ];
    expect(sizes, [...sizes]..sort((a, b) => b - a));
    expect(sizes.first, closeTo((7000000 + 128000) / 8 * 60, 1000000));
    expect(VideoTools.trimmedSize(phone, const Duration(seconds: 30)), 187500000);
    const small = VideoInfo(length: Duration(seconds: 9), w: 405, h: 720, videoBits: 600000);
    expect(VideoTools.fit(small, 1080), (404, 720));
    expect(VideoTools.bitsFor(small, 404, 720), lessThan(600000));
  });

  test('names and moments', () {
    expect(VideoTools.nameOf('/a/b/Trip: day 1?.mp4'), 'Trip day 1');
    expect(VideoTools.nameOf('/a/..mp4'), 'video');
    expect(VideoTools.nameOf('/a/-rf.mp4'), 'rf');
    expect(VideoTools.nameOf('http://127.0.0.1:9/t/r/My%20film.mp4'), 'My film');
    expect(VideoTools.nameOf('/a/${'ä' * 200}.mp4').runes.length, 60);
    expect(VideoTools.moments(const Duration(seconds: 10), const Duration(seconds: 5), 24), const [
      Duration(milliseconds: 2500),
      Duration(milliseconds: 7500),
    ]);
    expect(
      VideoTools.moments(const Duration(hours: 3), const Duration(seconds: 5), 24),
      hasLength(24),
    );
    expect(VideoTools.moments(Duration.zero, const Duration(seconds: 5), 24), hasLength(1));
  });

  test('what ffmpeg says is read, whatever stands in a title', () {
    const said = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'file:x.mp4':
  Metadata:
    title           : Stream #0:7: Video: h264, 1x1, 5 kb/s
  Duration: 01:02:03.45, start: 0.021000, bitrate: 2000 kb/s
  Stream #0:0[0x1](eng): Audio: aac (LC) (mp4a / 0x6134706D), 48000 Hz, stereo, fltp, 192 kb/s (default)
  Stream #0:1: Video: png, rgba(pc), 600x600, 90k tbr, 90k tbn (attached pic)
  Stream #0:2[0x2](und): Video: hevc (Main 10) (hvc1 / 0x31637668), yuv420p10le(tv, bt2020nc/bt2020/arib-std-b67), 1920x1080, 1800 kb/s, 29.97 fps, 30 tbr, 600 tbn (default)
      Side data:
        displaymatrix: rotation of -90.00 degrees
''';
    final i = FfmpegFilms.read(said, 10)!;
    expect((i.w, i.h, i.codec, i.hdr), (1080, 1920, 'hevc', true));
    expect((i.videoBits, i.soundBits, i.fps), (1800000, 192000, 29.97));
    expect(i.length, const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 450));
    expect(i.start, const Duration(milliseconds: 21));
    expect(FfmpegFilms.read('x: Invalid data found when processing input', 1), null);
  });
}
