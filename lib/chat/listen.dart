import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/core_api.dart';
import '../core/log.dart';
import '../system/recorder.dart';
import '../ui/drop_box.dart';
import 'hush.dart';
import 'spoken.dart';

/// What came of listening.
@immutable
class Heard {
  const Heard(this.text, {this.others = const [], this.file});
  final String text;

  /// What else it may have been, the likeliest first.
  final List<String> others;

  /// The recording, when its words could not be read. It is the only place where they are.
  final String? file;
}

/// Listens to one sentence after a tap on the microphone. It reads the words while they are said, and is done when somebody
/// stops speaking, or taps again.
class Listening extends ChangeNotifier {
  Listening(this._recorder, this._core, {this.english = true});
  final Recorder _recorder;
  final CoreApi _core;

  /// The device speaks English. A few words are too little to tell a language from. Without it the model finds the language by itself,
  /// and what is said in another one comes into the box as it is.
  final bool english;

  static const _bars = 24;

  /// Nobody said anything.
  static const _nothing = Duration(seconds: 7);

  /// Longer than this is a voice note. What was said until then is still understood.
  static const _most = Duration(seconds: 60);

  /// The next look at the words comes this many tenths of a second after the last one.
  static const _step = 12;

  /// So long a pause may already be the end. The words are read then, so that they are there when it is.
  static const _breath = 6;

  /// Where a reading takes longer than this, only pauses are used for it.
  static const _slow = Duration(milliseconds: 1500);

  /// The words did not change for so many tenths of a second: it is over, however loud the street is.
  static const _same = 20;

  final _hush = Hush();
  final _watch = Stopwatch();
  final _done = Completer<Heard?>();
  StreamSubscription<double>? _levels;
  Timer? _clock;
  Timer? _limit;
  Timer? _silence;
  String? _path;
  bool _open = true;
  bool _gone = false;

  Recording recording = const Recording(held: false);

  /// The words so far.
  String words = '';
  List<String> others = const [];

  /// It is over, and the last words are read.
  bool thinking = false;

  /// The reading that goes on, and how far the last one came.
  Future<void>? _reading;
  int _readAt = 0;
  int _readings = 0;
  int _until = 0;
  int _changed = 0;
  bool _isSlow = false;

  /// Begins, and gives what was said. Null when it was thrown away. Throws when there is no microphone.
  Future<Heard?> begin() async {
    _path = await _recorder.start(plain: true);
    if (!_open) {
      await _throwAway();
      return null;
    }
    _watch.start();
    _levels = _recorder.levels.listen(_level);
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) => _show(recording.levels));
    _silence = Timer(_nothing, () {
      if (_hush.voice == 0 && words.isEmpty) finish();
    });
    _limit = Timer(_most, finish);
    _tell();
    return _done.future;
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  void _show(List<double> levels) {
    if (!_open) return;
    recording = Recording(time: _watch.elapsed, levels: levels, held: false);
    _tell();
  }

  void _level(double x) {
    if (!_open) return;
    final all = [...recording.levels, x];
    _show(all.length > _bars ? all.sublist(all.length - _bars) : all);
    if (_hush.add(x) == Hushed.over) return finish();
    if (_reading != null) return;
    // The very first look has no words yet. It wakes the model up, which takes a moment.
    final first = _readings == 0 && _hush.heard >= 3;
    final pause = _hush.quiet >= _breath && _readAt < _hush.voice + _breath;
    final on = !_isSlow && _hush.voice > _readAt && _hush.heard - _readAt >= _step;
    // Where the room is as loud as the voice, only the words tell that somebody speaks.
    final blind = !_isSlow && _hush.voice == 0 && _hush.heard - _readAt >= _same;
    if (first || pause || on || blind) _reading = _read();
  }

  Future<void> _read() async {
    _readAt = _hush.heard;
    final watch = Stopwatch()..start();
    try {
      await _hear();
    } on Object {
      // It is asked again when everything is there, and that answer counts.
    } finally {
      _isSlow = _readings++ > 0 && watch.elapsed > _slow;
      _reading = null;
    }
    if (words.isNotEmpty && _readAt - _changed >= _same) finish();
  }

  static final _phrases = [for (final p in spokenPhrases) p.replaceAll('…', '').trim()];

  /// All of it is read each time: a sentence is short, and its beginning helps to understand its end.
  Future<void> _hear() async {
    final got = await _core.ask(
      Ask('hear', {
        'path': _path,
        if (english) ...{'lang': 'en', 'hint': spokenHint, 'phrases': _phrases},
      }),
    );
    final now = listOf(
      got['said'],
      (x) => Said.fromJson(object(x)),
    ).map((s) => s.text).join(' ').trim();
    if (now != words) _changed = _readAt;
    words = now;
    others = listOf(got['or'], str);
    _until = whole(got['until']);
    _tell();
  }

  /// Ends it and understands what was said.
  void finish() {
    if (!_open) return;
    _end();
    thinking = true;
    _tell();
    _finish().then(_done.complete, onError: _done.completeError);
  }

  Future<Heard?> _finish() async {
    final file = await _recorder.stop() ?? _path;
    try {
      // A look during the last pause has all of it already.
      await _reading;
      if (_hush.voice == 0 || _until < _hush.voice * 100 + 300) await _hear();
    } on Object catch (e) {
      Log.warn('a command was not heard: ${failureOf(e).code}');
      return Heard(words, others: others, file: file);
    }
    forgetSound(file);
    return Heard(words, others: others);
  }

  /// Ends it without doing anything. Gives the words so far.
  Future<String> stop() async {
    if (!_open) return '';
    _end();
    _done.complete(null);
    if (_path != null) await _throwAway();
    return words;
  }

  Future<void> _throwAway() async {
    await _recorder.cancel();
    await _reading;
    forgetSound(_path);
  }

  void _end() {
    _open = false;
    _watch.stop();
    _levels?.cancel().ignore();
    _clock?.cancel();
    _limit?.cancel();
    _silence?.cancel();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
