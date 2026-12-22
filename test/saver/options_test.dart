import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/json.dart';
import 'package:yfme/saver/models.dart';
import 'package:yfme/saver/options.dart';

import 'support.dart';

List<Fmt> of(String name) => formatsOf(object(recorded(name)['answer'])['formats']);

void main() {
  test('the best MP4 up to 1080 lines, also upright, with its sound', () {
    final v = bestVideo(of('reel'))!;
    expect(v.key, 'dash-v2-dash-a');
    expect((v.join, v.ext, v.w, v.h), (true, 'mp4', 1080, 1920));
    expect(v.size, 15862500 + 349500);
    expect(v.parts.map((x) => x.kind), [PartKind.http, PartKind.http]);
  });

  test('the setting says how large', () {
    String key(int? most) => bestVideo(of('long_title'), most: most)!.key;
    expect(key(720), '136-140');
    expect(key(1080), '137-140');
    expect(key(null), '401-140', reason: 'VP9 does not go into an MP4 that plays everywhere');
    expect(key(100), '18', reason: 'only larger ones: the smallest of them');
    expect(linesOf('720'), 720);
    expect(linesOf('best'), null);
    expect(linesOf(null), 1080);
    expect(linesOf('nonsense'), 1080);
  });

  test('one without a mark over it, and a plain file rather than a stream', () {
    expect(bestVideo(of('tiktok'), most: 480)!.key, 'h264_540p_1');
    final two = object(recorded('two_videos')['answer']);
    final first = formatsOf(object((two['items']! as List).first)['formats']);
    expect(bestVideo(first)!.key, 'http-2176');
  });

  test('streams become an MP4', () {
    final v = bestVideo(of('streams'))!;
    expect((v.key, v.ext, v.join), ('hls-1080-hls-audio', 'mp4', true));
    expect(v.parts.map((x) => x.kind), [PartKind.hls, PartKind.hls]);
  });

  test('what the engine does not speak goes to yt-dlp', () {
    final v = bestVideo(of('old_protocol'), page: 'https://old.example/1')!;
    expect((v.format, v.page), ('rtmp', 'https://old.example/1'));
    expect(v.parts, isEmpty);
  });

  test('no MP4 at all: with ffmpeg one file, without it both halves', () {
    final apart = bestVideo(of('only_webm'))!;
    expect((apart.format, apart.join, apart.ext, apart.parts.length), (null, true, 'webm', 2));
    expect(bestVideo(of('only_webm'), joiner: true)!.format, 'v+a');
  });

  test('sound: a file that plays everywhere', () {
    final s = bestSound(of('song'))!;
    expect(s.ext, anyOf('mp3', 'm4a'));
    expect(s.join, false);
    expect(bestSound(of('long_title'))!.key, '140');
    expect(bestSound(of('tiktok')), null);
    expect(bestVideo(of('song')), null);
  });

  test('pieces keep their order and their addresses are whole', () {
    final f = Fmt({
      'format_id': 'd',
      'protocol': 'http_dash_segments',
      'url': 'https://a.example/m.mpd',
      'fragment_base_url': 'https://cdn.example/v/',
      'ext': 'mp4',
      'fragments': [
        {'path': 'init.mp4'},
        {'path': '1.m4s'},
        {'url': 'https://other.example/2.m4s'},
        <String, Object?>{},
      ],
    });
    expect(f.part().segments, [
      'https://cdn.example/v/init.mp4',
      'https://cdn.example/v/1.m4s',
      'https://other.example/2.m4s',
    ]);
    expect(f.hasSound, true);
  });
}
