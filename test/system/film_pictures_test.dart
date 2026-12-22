import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/film_pictures.dart';
import 'package:yfme/system/video_tools.dart';

import '../saver/support.dart';

class _Core extends FakeCore {
  @override
  Uri file(String root, String name) => Uri.parse('http://127.0.0.1:1/t/$root/$name');
}

class _Films implements Films {
  final asked = <String>[];
  @override
  Future<VideoInfo> probe(String from) async =>
      const VideoInfo(length: Duration(seconds: 20), w: 100, h: 100);
  @override
  Future<bool> picture(String from, Duration at, String to, {required int widest}) async {
    asked.add(from);
    if (from.contains('bad')) return false;
    File(to).writeAsBytesSync(jpeg);
    return true;
  }

  @override
  Future<String?> run(FilmJob job, VideoWork work) => throw UnimplementedError();
  @override
  Future<void> dispose() async {}
}

void main() {
  test('the core asks for pictures and gets them', () async {
    final core = _Core();
    final films = _Films();
    final pictures = FilmPictures(
      core,
      VideoTools(folder: folderFor().path, films: films),
      others: (from, f) async => f.mime == 'application/pdf' ? '/made/page.jpg' : null,
    )..start();
    addTearDown(pictures.dispose);
    Map<String, Object?> file(String name, String mime, [String role = 'main']) => {
      'role': role,
      'name': name,
      'root': 'r-$name',
      'mime': mime,
    };
    core.things_['t'] = Thing(
      id: 't',
      kind: 'video',
      at: DateTime(2026),
      f: {
        'files': [
          file('bad.mp4', 'video/mp4'),
          file('a.mp4', 'video/mp4'),
          file('b.mp4', 'video/mp4'),
          file('b.mp4', 'image/jpeg', 'thumb'),
          file('c.pdf', 'application/pdf'),
          file('d.zip', 'application/zip'),
        ],
      },
    );
    core
      ..add(const ThumbWanted('gone'))
      ..add(const ThumbWanted('t'));
    await until(() => core.ran.length == 2);
    final (a, c) = (core.ran[0] as Attach, core.ran[1] as Attach);
    expect((a.thing, a.files.single.name, a.files.single.role), ('t', 'a.mp4', 'thumb'));
    expect(File(a.files.single.path!).existsSync(), true);
    expect((c.files.single.name, c.files.single.path), ('c.pdf', '/made/page.jpg'));
    expect(films.asked.where((u) => u.contains('b.mp4')), isEmpty, reason: 'it has one');

    core.things_['u'] = core.things_['t']!;
    core.add(const FramesWanted('u'));
    await until(() => core.ran.length == 3 || films.asked.length > 6);
    // The first video has no pictures to give: nothing is told, and nothing breaks.
    core.things_['v'] = Thing(
      id: 'v',
      kind: 'video',
      at: DateTime(2026),
      f: {
        'files': [file('a.mp4', 'video/mp4')],
      },
    );
    core.add(const FramesWanted('v'));
    await until(() => core.ran.length == 3);
    expect((core.ran[2] as Frames).paths, hasLength(4));
  });
}
