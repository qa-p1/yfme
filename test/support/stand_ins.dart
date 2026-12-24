import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart' show TileCoordinates, TileLayer, TileProvider;
import 'package:yfme/system/places.dart';
import 'package:yfme/system/scanner.dart';
import 'package:yfme/ui/qr_card.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/core/fake/pictures.dart';
import 'package:yfme/system/camera_box.dart';
import 'package:yfme/system/film.dart';
import 'package:yfme/system/film_edits.dart';
import 'package:yfme/system/open_file.dart';
import 'package:yfme/system/paper_camera.dart';
import 'package:yfme/system/passing.dart';
import 'package:yfme/system/paste.dart';
import 'package:yfme/system/pdf_book.dart';
import 'package:yfme/system/pick.dart';
import 'package:yfme/system/recorder.dart';
import 'package:yfme/system/screen_recorder.dart';
import 'package:yfme/system/share_out.dart';
import 'package:yfme/system/sound.dart';

/// A microphone that hears what a test says.
class FakeRecorder implements Recorder {
  bool may = true;
  bool refuses = false;
  final did = <String>[];
  final _levels = StreamController<double>.broadcast();

  void hear(double x) => _levels.add(x);

  @override
  Future<bool> get allowed async => may;
  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<String?> start({bool plain = false}) async {
    if (refuses) throw const AppFailure('no_permission');
    may = true;
    did.add('start');
    return plain ? '/tmp/Voice.wav' : null;
  }

  @override
  Future<void> pause() async => did.add('pause');
  @override
  Future<void> resume() async => did.add('resume');
  @override
  Future<void> cancel() async => did.add('cancel');

  @override
  Future<String?> stop() async {
    did.add('stop');
    return '/tmp/Voice.m4a';
  }
}

/// A clipboard that holds what a test puts in it.
class FakePaste implements PasteBoard {
  Pasted holds = const Pasted();
  Map<String, Object?>? got;

  @override
  Future<Pasted> read() async => holds;

  @override
  Future<bool> put(Map<String, Object?> copied) async {
    got = copied;
    return str(copied['text']).isNotEmpty;
  }
}

/// A player without a sound. [now] says what it was told.
class FakeSound extends SoundPlayer {
  @override
  Future<void> play(String thing, Uri address, {Duration from = Duration.zero}) async =>
      now.value = SoundNow(
        thing: thing,
        playing: true,
        at: from,
        length: const Duration(seconds: 38),
        speed: now.value.speed,
      );

  @override
  Future<void> resume() async => now.value = now.value.copyWith(playing: true);
  @override
  Future<void> pause() async => now.value = now.value.copyWith(playing: false);
  @override
  Future<void> seek(Duration to) async => now.value = now.value.copyWith(at: to);
  @override
  Future<void> speed(double x) async => now.value = now.value.copyWith(speed: x);
}

/// Hands out what a test wants to be picked.
class FakePicker implements Picker {
  @override
  bool hasContacts = true;
  bool may = true;
  List<DropFile> picks = const [DropFile(path: 'fake:/house/a.jpg')];
  AppFailure? fails;
  Place place = const Place(lat: 54.97, lon: -1.61, metres: 12);
  final did = <String>[];

  Future<List<DropFile>> _pick(String what) async {
    did.add(what);
    if (fails != null) throw fails!;
    return picks;
  }

  @override
  Future<List<DropFile>> photos() => _pick('photos');
  @override
  Future<List<DropFile>> videos() => _pick('videos');
  @override
  Future<List<DropFile>> files() => _pick('files');
  @override
  Future<List<DropFile>> music() => _pick('music');
  @override
  Future<DropFile?> folder() async {
    did.add('folder');
    return const DropFile(path: '/home/me/Project', folder: true);
  }

  @override
  Future<bool> get mayReadContacts async => may;
  @override
  Future<Person?> contact() async =>
      const Person(name: 'Sam Reed', lines: ['555 0100'], card: 'BEGIN:VCARD');
  @override
  Future<bool> get mayLocate async => may;
  @override
  Future<Place> here() async => fails == null ? place : throw fails!;
  @override
  Future<String> write(List<int> bytes, String ext) async => '/tmp/written.$ext';
}

/// A camera that sees nothing.
class FakeCamera implements CameraBox {
  FakeCamera({this.canUse = true});
  @override
  final bool canUse;
  bool may = true;
  bool refuses = false;
  final did = <String>[];

  @override
  Future<bool> get allowed async => may;
  @override
  bool get canTurn => true;
  @override
  Future<void> open({bool front = false}) async {
    if (refuses) throw const AppFailure('no_permission');
    did.add(front ? 'front' : 'back');
  }

  @override
  Widget view(BuildContext context) => const ColoredBox(color: Color(0xFF336699));
  @override
  Future<void> light(bool on) async => did.add('light $on');
  @override
  Future<String> photo() async => '/tmp/taken.jpg';
  @override
  Future<void> startFilm() async => did.add('film');
  @override
  Future<String> stopFilm() async => '/tmp/taken.mp4';
  @override
  Future<void> close() async {}
}

class FakeScreenRecorder implements ScreenRecorder {
  ScreenWay how = ScreenWay.itself;
  final did = <String>[];
  @override
  Future<ScreenWay> way() async => how;
  @override
  Future<void> start() async => did.add('start');
  @override
  Future<String?> stop() async {
    did.add('stop');
    return '/tmp/screen.mp4';
  }

  /// What the system calls when it ended the recording.
  @override
  void Function()? onEnded;
}

class FakeShare implements ShareOut {
  @override
  bool can = true;
  final did = <(String, List<String>)>[];
  @override
  Future<void> share({String text = '', List<String> files = const [], Rect? from}) async =>
      did.add((text, files));
}

/// Remembers what was opened.
class FakeOpener implements FileOpener {
  FakeOpener({this.canShow = true});
  @override
  final bool canShow;
  final did = <String>[];

  @override
  Future<void> open(String file) async => did.add('open $file');
  @override
  Future<void> show(String file) async => did.add('show $file');
  @override
  Future<void> link(Uri to) async => did.add('link $to');
}

/// A map whose pictures are all the same square, so no test asks a server.
class FakeTiles extends TileProvider {
  static final _square = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    ),
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => _square;
}

/// Keeps what is written in memory. The story reads it back by the first part of its address.
class FakePassing implements Passing {
  final files = <String, List<int>>{};
  final did = <String>[];

  @override
  Future<DropFile> own(DropFile f) async {
    did.add('own ${f.path}');
    return f.copyWith(take: true);
  }

  @override
  Future<List<int>> read(Uri at) async {
    final id = at.pathSegments.first.split('.').first;
    // What was dropped, and is no picture, is only called `file` in the story: the one that was written last.
    final last = files.keys.where((k) => k.startsWith('file')).lastOrNull;
    return files[id == 'file' ? last : id] ?? (throw const AppFailure('no_copy'));
  }

  @override
  Future<String> write(List<int> bytes, String name) async {
    // The story takes the letters of an address for the name of a picture.
    final id = name.endsWith('.png') ? 'map' : 'file${String.fromCharCode(97 + files.length)}';
    files[id] = bytes;
    return 'fake:///$id.made/$name';
  }
}

/// A film that shows nothing and stands where a test puts it.
class FakeFilm extends FilmPlayer {
  final did = <String>[];
  bool closed = false;

  void _say(String what, FilmNow next) {
    did.add(what);
    now.value = next;
  }

  /// Time goes by.
  void run(Duration to) => now.value = now.value.copyWith(at: to);

  @override
  Future<void> open(Uri address, {Duration from = Duration.zero, bool play = true}) async => _say(
    'open ${from.inMilliseconds}',
    FilmNow(
      address: '$address',
      at: from,
      playing: play,
      length: const Duration(seconds: 42),
      sound: now.value.sound,
    ),
  );
  @override
  Future<void> play() async => _say('play', now.value.copyWith(playing: true));
  @override
  Future<void> pause() async {
    if (now.value.playing) _say('pause', now.value.copyWith(playing: false));
  }

  @override
  Future<void> seek(Duration to) async =>
      _say('seek ${to.inMilliseconds}', now.value.copyWith(at: to));
  @override
  Future<void> sound(bool on) async => _say('sound $on', now.value.copyWith(sound: on));
  @override
  Widget view(BoxFit fit) => const SizedBox.expand();
  @override
  void close() {
    closed = true;
    super.close();
  }
}

/// Changes no video, and remembers what was wanted.
class FakeEdits implements FilmEdits {
  FakeEdits([this.info = lifting]);
  static const lifting = VideoInfo(
    length: Duration(seconds: 31),
    w: 1080,
    h: 1620,
    bytes: 84 << 20,
    fps: 30,
    videoBits: 22000000,
    soundBits: 128000,
    codec: 'h264',
    soundCodec: 'aac',
  );
  VideoInfo info;
  AppFailure? fails;
  final wishes = <FilmWish>[];
  bool stopped = false;
  int size = 9 << 20;

  /// Set to keep it going until a test ends it.
  Completer<(String, int)?>? holds;
  StreamController<double> steps = StreamController.broadcast(sync: true);

  @override
  Future<VideoInfo> probe(String file) async => fails == null ? info : throw fails!;
  @override
  Future<List<String>> strip(String file, Duration length, int count) async => [
    for (var i = 0; i < count; i++) 'fake:///lifting.made/$i.jpg',
  ];
  @override
  EditWork make(String file, VideoInfo info, FilmWish wish) {
    wishes.add(wish);
    final ending = switch (wish.as) {
      FilmAs.gif => 'gif',
      FilmAs.sound => 'm4a',
      FilmAs.video => 'mp4',
    };
    return EditWork(
      steps: steps.stream,
      done: holds?.future ?? Future.value(('fake:///lifting.made/new.$ending', size)),
      stop: () async {
        stopped = true;
        if (!(holds?.isCompleted ?? true)) holds!.complete(null);
      },
    );
  }
}

/// A PDF of blank pages with their numbers on them.
class FakeBook implements PdfBook {
  FakeBook([this.pages = 14]);
  @override
  final int pages;
  bool closed = false;

  @override
  double shape(int page) => 210 / 297;
  @override
  Widget view(int page) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: Center(
      child: Text('$page', style: const TextStyle(color: Color(0xFF333333), fontSize: 20)),
    ),
  );
  @override
  Future<List<int>> picture(int page, {int width = 1654}) async => [page];
  @override
  void close() => closed = true;
}

/// A camera above the receipt of the story.
class FakePaper implements PaperCamera {
  FakePaper({this.canUse = true});
  @override
  final bool canUse;
  bool may = true;
  bool refuses = false;

  /// It gives small pictures. Off, nothing is taken by itself.
  bool sees = true;
  final did = <String>[];

  @override
  Future<bool> get allowed async => may;
  @override
  Future<void> open() async {
    if (refuses) throw const AppFailure('no_permission');
    did.add('open');
  }

  @override
  double get shape => 2 / 3;
  @override
  Widget view() =>
      Image(image: FakePicture.of(Uri.parse('fake:///receipt.seen/now.jpg'))!, fit: BoxFit.fill);
  @override
  Future<String?> look() async => sees ? 'fake:///receipt.seen/look.bmp' : null;
  @override
  Future<String> photo() async {
    did.add('photo');
    return 'fake:///receipt.taken/${did.length}.jpg';
  }

  @override
  Future<void> light(bool on) async => did.add('light $on');
  @override
  Future<void> close() async => did.add('close');
}

/// A device that knows where it is, with a square in place of a map.
class FakePlaces implements Places {
  AppFailure? fails;
  PlaceRight right = PlaceRight.always;
  int asked = 0;
  int opened = 0;
  ValueChanged<Spot>? moved;

  @override
  Future<Spot> here() async => fails == null ? (lat: 54.97, lon: -1.61) : throw fails!;

  /// The system was not asked yet.
  bool fresh = false;
  @override
  Future<PlaceRight?> given() async => fresh ? null : right;
  @override
  Future<PlaceRight> askAlways() async {
    asked++;
    return right;
  }

  @override
  Future<void> openSettings() async => opened++;
  @override
  Widget map({
    required Spot at,
    required bool known,
    required int metres,
    required Color colour,
    required ValueChanged<Spot> onMoved,
    ValueKey<Object>? key,
  }) {
    moved = onMoved;
    return const ColoredBox(color: Color(0xFFDDE5DD));
  }
}

/// A camera that sees what a test tells it to.
class FakeScanner implements CodeScanner {
  FakeScanner({this.can = true});
  @override
  final bool can;
  late ValueChanged<String> code;
  late ValueChanged<ScanProblem> problem;
  int opened = 0;

  @override
  Widget view({
    required ValueChanged<String> onCode,
    required ValueChanged<ScanProblem> onProblem,
    bool any = false,
  }) {
    code = onCode;
    problem = onProblem;
    return const Center(
      child: SizedBox.square(
        dimension: 200,
        child: QrCard(data: 'https://qa-p1.github.io/yfme/#p=eyJ2IjoxLCJpZ'),
      ),
    );
  }

  @override
  Future<void> openSettings() async => opened++;
}
