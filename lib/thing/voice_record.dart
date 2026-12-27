import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/recorder.dart';
import '../ui/explain.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/sound_wave.dart';
import 'voice.dart';

/// Records as soon as it is opened. Stop keeps it, and nothing else throws it away without asking.
class VoiceRecord extends ConsumerStatefulWidget {
  const VoiceRecord({super.key});

  @override
  ConsumerState<VoiceRecord> createState() => _VoiceRecordState();
}

enum _How { waiting, on, paused, keeping }

class _VoiceRecordState extends ConsumerState<VoiceRecord> {
  static const _bars = 34;

  late final Recorder _recorder = ref.read(recorderProvider);
  late CoreApi _core;
  NextDrop _next = const NextDrop();
  final _watch = Stopwatch();
  final _levels = <double>[];
  StreamSubscription<double>? _loud;
  Timer? _clock;
  DateTime _since = Clock.now();

  /// The recording as far as it goes, when its words are read meanwhile.
  String? _file;
  Timer? _ear;
  bool _hearing = false;

  /// What was understood for good, what may still change, and from where on that is.
  String _sure = '';
  String _maybe = '';
  int _from = 0;
  _How _how = _How.waiting;

  bool get _has => _how == _How.on || _how == _How.paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin().ignore());
  }

  @override
  void dispose() {
    // The page went without a question, as when another one was opened from outside. What was said is kept.
    if (_has) _save(_core, (file) => _next.on(_drop(file)), _recorder).ignore();
    _loud?.cancel().ignore();
    _clock?.cancel();
    _ear?.cancel();
    super.dispose();
  }

  static Future<void> _save(
    CoreApi core,
    Drop Function(String file) make,
    Recorder recorder,
  ) async {
    final file = await recorder.stop();
    if (file != null) await core.drop(make(file));
  }

  Drop _drop(String file) => Drop(
    kind: 'voice',
    at: _since,
    files: [DropFile(path: file, take: true)],
  );

  Future<void> _begin() async {
    try {
      if (!await _recorder.allowed) {
        if (!mounted) return;
        final go = await explain(
          context,
          icon: Ph.microphone,
          title: 'Record your voice',
          text: 'yfme uses the microphone only while you record. The sound stays on your devices.',
        );
        if (!go || !mounted) return;
      }
      _file = await _recorder.start(plain: _words(ref.read(coreProvider).now));
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
      return;
    }
    if (!mounted) return _recorder.cancel();
    _since = Clock.now();
    _next = ref.read(nextDropProvider);
    _core = ref.read(coreProvider);
    _watch
      ..reset()
      ..start();
    setState(() => _how = _How.on);
    _loud = _recorder.levels.listen((x) {
      if (_how != _How.on) return;
      setState(() {
        _levels.add(x);
        if (_levels.length > _bars) _levels.removeAt(0);
      });
    });
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
    if (_file != null) _ear = Timer.periodic(const Duration(seconds: 3), (_) => _hear().ignore());
  }

  static bool _words(CoreState s) => s.on('speech') && s.job('speech').usable;

  /// Reads the words that came since the last look. The newest sentence is read again until another one follows it.
  Future<void> _hear() async {
    final file = _file;
    if (_hearing || file == null || _how != _How.on) return;
    _hearing = true;
    try {
      final got = await _core.ask(Ask('hear', {'path': file, 'from': _from}));
      final said = listOf(got['said'], (x) => Said.fromJson(object(x)));
      final until = whole(got['until']);
      if (!mounted || _file == null) return;
      final open = said.isNotEmpty && until - _from < 25000 ? 1 : 0;
      setState(() {
        for (final s in said.take(said.length - open)) {
          _sure = '$_sure ${s.text}'.trim();
        }
        _maybe = open == 0 ? '' : said.last.text;
        if (open == 0) {
          _from = until;
        } else if (said.length > 1) {
          _from = said.last.ms;
        }
      });
    } on AppFailure catch (e) {
      // They come when the recording is kept.
      if (e.code != 'not_found') _file = null;
    } finally {
      _hearing = false;
    }
  }

  /// The end of what was said, as much as there is room for.
  String get _heard {
    final all = '$_sure $_maybe'.trim();
    if (all.length < 180) return all;
    final cut = all.substring(all.length - 170);
    return '… ${cut.substring(cut.indexOf(' ') + 1)}';
  }

  Future<void> _pause() async {
    final on = _how == _How.on;
    on ? _watch.stop() : _watch.start();
    setState(() => _how = on ? _How.paused : _How.on);
    await (on ? _recorder.pause() : _recorder.resume());
  }

  void _quiet() {
    _watch.stop();
    _loud?.cancel().ignore();
    _loud = null;
    _clock?.cancel();
    _clock = null;
    _ear?.cancel();
    _file = null;
  }

  Future<void> _keep() async {
    if (!_has) return;
    _quiet();
    setState(() => _how = _How.keeping);
    String? file;
    try {
      file = await _recorder.stop();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
    if (!mounted) return;
    if (file == null) {
      showYfToast(context, 'Nothing was recorded');
      return setState(() => _how = _How.waiting);
    }
    final id = await ref.dropNext(_drop(file));
    if (!mounted) return;
    if (id == null) return setState(() => _how = _How.waiting);
    _leave();
  }

  Future<void> _throw() async {
    _quiet();
    setState(() => _how = _How.waiting);
    await _recorder.cancel();
    if (mounted) _leave();
  }

  /// What is short is thrown away at once. Longer ones are asked about, because they cannot be said again.
  Future<void> _away() async {
    if (_watch.elapsed < const Duration(seconds: 5)) return _throw();
    final was = _how;
    if (was == _How.on) await _pause();
    if (!mounted) return;
    final what = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text(
            'Keep these ${sayLength(_watch.elapsedMilliseconds)}?',
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
          YfPrimaryButton(label: 'Keep it', onTap: () => Navigator.of(context).pop(true)),
          YfQuietButton(
            label: 'Throw it away',
            icon: Ph.trash,
            danger: true,
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (what == null) return was == _How.on ? _pause() : null;
    return what ? _keep() : _throw();
  }

  void _leave() {
    final here = Navigator.of(context);
    here.canPop() ? here.pop() : context.go('/chat');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final (words, me) = ref.now((s) => (_words(s), s.me));
    final quiet = _bars - _levels.length;
    return PopScope(
      canPop: !_has,
      onPopInvokedWithResult: (gone, _) {
        if (!gone && _has) _away().ignore();
      },
      child: VoiceFrame(
        title: 'Voice note',
        time: sayLength(_watch.elapsedMilliseconds),
        wave: SoundWave(levels: [...List.filled(quiet, .06), ..._levels], height: 96, bar: 6),
        words: Text(
          switch (_how) {
            _How.waiting => 'Tap the microphone and speak',
            _How.on || _How.paused when _heard.isNotEmpty => _heard,
            _How.on => 'Listening',
            _How.paused => 'Paused',
            _How.keeping => 'Keeping it',
          },
          textAlign: TextAlign.center,
          style: YfType.title.weight(430).copyWith(color: p.inkSoft),
        ),
        buttons: _has
            ? [
                RoundButton(icon: Ph.trash, label: 'Throw away', onTap: () => _away().ignore()),
                RoundButton(
                  icon: PhFill.stop,
                  label: 'Stop and keep',
                  large: true,
                  onTap: () => _keep().ignore(),
                ),
                RoundButton(
                  icon: _how == _How.on ? Ph.pause : Ph.microphone,
                  label: _how == _How.on ? 'Pause' : 'Go on',
                  onTap: () => _pause().ignore(),
                ),
              ]
            : [
                RoundButton(
                  icon: PhFill.microphone,
                  label: 'Record',
                  large: true,
                  onTap: _how == _How.keeping ? null : () => _begin().ignore(),
                ),
              ],
        foot: [
          if (words)
            VoiceNote(Ph.lockKey, 'Turned into words on ${sayHere(me)}')
          else
            const VoiceNote(Ph.lockKey, 'It stays on your own devices'),
        ],
      ),
    );
  }
}
