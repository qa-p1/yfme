import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/paste.dart';
import '../system/phone_extras.dart';
import '../system/pick.dart';
import '../system/recorder.dart';
import '../system/screen_recorder.dart';
import '../ui/drop_box.dart';
import '../ui/explain.dart';
import 'at.dart';
import 'at_do.dart';
import 'at_strip.dart';
import 'drop_ways.dart';
import 'listen.dart';
import 'spoken.dart';
import 'spoken_do.dart';

/// The drop box with what it does: drops what is written, takes what was copied, does what is said after a tap on the microphone, and records while it is held.
class ChatBox extends ConsumerStatefulWidget {
  const ChatBox({
    super.key,
    this.focus,
    this.hint = 'Drop anything, or @',
    this.wide = false,
    this.paste = true,
  });

  final FocusNode? focus;
  final String hint;
  final bool wide;
  final bool paste;

  @override
  ConsumerState<ChatBox> createState() => _ChatBoxState();
}

/// What was written and not dropped yet. It is still there after a look at another page.
final _draftProvider = Provider((ref) {
  final c = TextEditingController();
  ref.onDispose(c.dispose);
  return c;
});

class _ChatBoxState extends ConsumerState<ChatBox> {
  /// Shorter than this is a slip of the finger.
  static const _least = Duration(milliseconds: 600);
  static const _bars = 24;

  Recording? _recording;
  StreamSubscription<double>? _levels;
  Timer? _clock;
  DateTime _since = DateTime(0);

  /// The finger may be gone before the microphone runs.
  bool _held = false;

  late final Recorder _recorder = ref.read(recorderProvider);

  /// While the microphone listens to what shall be done, until it is done.
  Listening? _listening;

  /// Another example each time.
  static int _turn = 0;

  /// Nothing is listened to that nobody sees. What was said until then stands in the box.
  late final AppLifecycleListener _seen;

  @override
  void initState() {
    super.initState();
    _text.addListener(_written);
    _seen = AppLifecycleListener(onHide: () => _silence(keep: true).ignore());
  }

  @override
  void dispose() {
    _text.removeListener(_written);
    _seen.dispose();
    if (_recording != null) _recorder.cancel().ignore();
    _listening?.stop().ignore();
    _listening = null;
    _stopClock();
    super.dispose();
  }

  late final TextEditingController _text = ref.read(_draftProvider);

  /// The words with an @ that shall stand as they are.
  bool _plain = false;

  /// The same for the words that just left the box: it is empty before they are dropped.
  bool _sentPlain = false;

  /// What this device can do. It is asked while the box is built.
  Set<At> _cans = const {};
  bool _can(At a) => _cans.contains(a);

  bool _empty = true;

  /// Another text begins anew.
  void _written() {
    final text = _text.text;
    if (_empty && text.isNotEmpty) {
      if (ref.read(phoneExtrasProvider) case final PhoneChannel phone) phone.writing().ignore();
    }
    _empty = text.isEmpty;
    _sentPlain = text.isEmpty && (_plain || _sentPlain);
    if (_plain && !text.contains('@')) setState(() => _plain = false);
  }

  Future<bool> _drop(String text) async {
    final plain = _sentPlain;
    _sentPlain = false;
    final call = plain ? null : AtCall.of(text);
    if (call != null && _can(call.what)) return doAt(context, ref, call);
    // `@rem` and Enter: the first that begins so, to go on writing.
    final half = RegExp(r'^@([\p{L}-]*)$', unicode: true).firstMatch(text.trim())?[1];
    final like = plain || half == null ? null : At.like(half).where(_can).firstOrNull;
    if (like != null) {
      _text.value = TextEditingValue(
        text: '@${like.name} ',
        selection: TextSelection.collapsed(offset: like.name.length + 2),
      );
      return true;
    }
    final done = await ref.dropNext(Drop(text: text)) != null;
    // The words come back into the box as they were.
    if (!done && plain && mounted) setState(() => _plain = true);
    return done;
  }

  /// Puts [word] in place of the @ that is being written.
  void _put(String word) {
    final now = atBeingWritten(_text.value);
    if (now == null) return;
    var end = now.end;
    // One space behind it is enough.
    if (word.isNotEmpty && end < _text.text.length && _text.text[end] == ' ') end++;
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(now.start, end, word),
      selection: TextSelection.collapsed(offset: now.start + word.length),
    );
  }

  Future<void> _pick(At a) async {
    if (a.takesWords) return _put('@${a.name} ');
    _put('');
    final note = _text.text.trim();
    if (await goIn(context, ref, a.opens!, note: note) && mounted) _text.clear();
  }

  void _only(Device d) {
    _put('');
    ref.read(nextDropProvider.notifier).to(d.id);
  }

  Future<void> _paste() async {
    final Pasted got;
    try {
      got = await ref.read(pasteProvider).read();
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
      return;
    }
    if (!mounted) return;
    if (got.files.isNotEmpty) {
      await ref.dropNext(Drop(files: got.files));
    } else if (got.isEmpty) {
      showYfToast(context, 'Nothing is copied on this device');
    } else {
      insertText(ref.read(_draftProvider), got.text);
    }
  }

  /// A picture from the phone's keyboard.
  Future<void> _content(KeyboardInsertedContent c) async {
    final ext = switch (c.mimeType) {
      'image/jpeg' => 'jpg',
      'image/svg+xml' => 'svg',
      final m => m.split('/').last,
    };
    final name = 'Picture.$ext';
    final data = c.data;
    var file = DropFile(uri: c.uri, name: name);
    if (data != null) {
      final to = await ref.read(pickerProvider).write(data, ext);
      file = DropFile(path: to, name: name, take: true);
    } else {
      try {
        file = await SystemPicker.readable(file);
      } on AppFailure catch (e) {
        if (mounted) showFailure(context, e);
        return;
      }
    }
    if (mounted) await ref.dropNext(Drop(files: [file]));
  }

  /// A tap on the microphone: listens to one sentence and does it. The next tap ends it.
  Future<void> _speak() async {
    if (_listening case final l?) return l.finish();
    if (_recording != null) return;
    final s = ref.read(coreProvider).now;
    final job = s.job('speech');
    if (!s.on('speech') || !job.usable) {
      // Its processor cannot do it. A voice note it still can.
      if (job.problem == 'not_supported') return context.push('/voice').ignore();
      return _first();
    }
    if (!await _recorder.allowed) {
      if (!mounted) return;
      final go = await explain(
        context,
        icon: Ph.microphone,
        title: 'Tell yfme what to do',
        text: 'yfme uses the microphone only while it listens. What you say is understood on this device and not kept.',
      );
      if (!go || !mounted) return;
    }
    if (!job.ready && !job.getting && !listOf(s.settings['first_done'], str).contains('ear')) {
      if (!mounted) return;
      await _better(s);
      if (!mounted) return;
    }
    if (_listening != null) return;
    final english = PlatformDispatcher.instance.locale.languageCode == 'en';
    final l = Listening(_recorder, ref.read(coreProvider), english: english);
    _turn++;
    setState(() => _listening = l);
    final Heard? got;
    try {
      got = await l.begin();
    } on Object catch (e) {
      l.dispose();
      if (!mounted) return;
      if (_listening == l) setState(() => _listening = null);
      return showFailure(context, e);
    }
    // The cross was tapped while the last words were read.
    if (!mounted || _listening != l) {
      l.dispose();
      return forgetSound(got?.file);
    }
    setState(() => _listening = null);
    l.dispose();
    if (got != null) await _heard(got);
  }

  /// Once, where the smaller one is here that yfme had before.
  Future<void> _better(CoreState s) async {
    final what = await showYfSheet<FirstWords>(
      context,
      builder: (_) => const FirstWordsSheet(better: true),
    );
    final done = [...listOf(s.settings['first_done'], str), 'ear'];
    if (!mounted || await ref.run(Setting('first_done', done)) == null) return;
    if (what == FirstWords.get) await ref.run(const JobOn('speech'));
  }

  /// Before the words can be understood.
  Future<void> _first() async {
    final what = await showYfSheet<FirstWords>(context, builder: (_) => const FirstWordsSheet());
    if (!mounted) return;
    if (what == FirstWords.record) context.push('/voice').ignore();
    if (what != FirstWords.get || await ref.run(const JobOn('speech')) == null || !mounted) return;
    showYfToast(context, 'It is on its way. Tap the microphone again in a while.');
  }

  Future<void> _heard(Heard got) async {
    if (got.file case final file?) {
      // The words could not be read. What was said is kept, so that nobody has to say it again.
      final id = await ref.dropNext(
        Drop(
          kind: 'voice',
          files: [DropFile(path: file, take: true)],
        ),
      );
      if (id != null && mounted) {
        showYfToast(context, 'It could not be understood. It is kept as a voice note.');
      }
      return;
    }
    if (got.text.isEmpty) return showYfToast(context, 'Nothing was heard');
    final said = Spoken.of(
      got.text,
      others: got.others,
      devices: ref.read(coreProvider).now.devices,
      screen: ref.read(screenRecordingProvider) != null,
    );
    final left = await doSpoken(context, ref, said, can: _can, paste: _paste);
    if (mounted) _write(left);
  }

  /// Puts what was said behind what stands in the box.
  void _write(String words) {
    if (words.isEmpty) return;
    final was = _text.text.trimRight();
    final all = was.isEmpty ? words : '$was $words';
    _text.value = TextEditingValue(
      text: all,
      selection: TextSelection.collapsed(offset: all.length),
    );
  }

  /// Ends listening without doing anything.
  Future<void> _silence({bool keep = false}) async {
    final l = _listening;
    if (l == null || keep && l.thinking) return;
    setState(() => _listening = null);
    final words = await l.stop();
    if (keep && mounted) _write(words);
  }

  Future<void> _hold() async {
    if (_listening != null) return _listening!.finish();
    _held = true;
    try {
      if (!await _recorder.allowed) {
        _held = false;
        if (!mounted) return;
        final go = await explain(
          context,
          icon: Ph.microphone,
          title: 'Record your voice',
          text: 'yfme uses the microphone only while you record. The sound stays on your devices.',
        );
        if (!go) return;
        await _recorder.start();
        await _recorder.cancel();
        if (mounted) showYfToast(context, 'Now hold it and speak');
        return;
      }
      await _recorder.start();
    } on Object catch (e) {
      _held = false;
      if (mounted) showFailure(context, e);
      return;
    }
    if (!mounted || !_held) return _recorder.cancel();
    _since = Clock.now();
    final watch = Stopwatch()..start();
    setState(() => _recording = const Recording());
    _levels = _recorder.levels.listen((x) {
      final r = _recording;
      if (r == null) return;
      final all = [...r.levels, x];
      setState(() {
        _recording = Recording(
          time: watch.elapsed,
          levels: all.length > _bars ? all.sublist(all.length - _bars) : all,
          away: r.away,
        );
      });
    });
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final r = _recording;
      if (r == null) return;
      setState(() => _recording = Recording(time: watch.elapsed, levels: r.levels, away: r.away));
    });
  }

  void _slide(bool away) {
    final r = _recording;
    if (r == null || r.away == away) return;
    HapticFeedback.selectionClick().ignore();
    setState(() => _recording = Recording(time: r.time, levels: r.levels, away: away));
  }

  Future<void> _release() async {
    _held = false;
    final r = _recording;
    if (r == null) return;
    _stopClock();
    setState(() => _recording = null);
    if (r.away) return _recorder.cancel();
    if (r.time < _least) {
      await _recorder.cancel();
      if (mounted) showYfToast(context, 'Hold it while you speak');
      return;
    }
    final file = await _recorder.stop();
    if (file == null || !mounted) return;
    await ref.dropNext(
      Drop(
        kind: 'voice',
        at: _since,
        files: [DropFile(path: file, take: true)],
      ),
    );
  }

  void _stopClock() {
    _levels?.cancel().ignore();
    _levels = null;
    _clock?.cancel();
    _clock = null;
  }

  @override
  Widget build(BuildContext context) {
    final l = _listening;
    return l == null
        ? _strip(context, null)
        : ListenableBuilder(listenable: l, builder: (context, _) => _strip(context, l));
  }

  Widget _strip(BuildContext context, Listening? l) {
    _cans = {
      for (final a in At.values)
        if (a.opens == null || canGo(ref, a.opens!)) a,
    };
    return TextFieldTapRegion(
      child: AtStrip(
        text: _text,
        off: _plain,
        can: _can,
        onPick: (a) => _pick(a).ignore(),
        onDevice: _only,
        onPlain: () => setState(() => _plain = true),
        spoken: l == null
            ? null
            : sayListening(l.words, others: l.others, thinking: l.thinking, turn: _turn),
        onSilence: () => _silence().ignore(),
        child: _box(context, l),
      ),
    );
  }

  Widget _box(BuildContext context, Listening? l) => DropBox(
    controller: _text,
    focus: widget.focus,
    hint: widget.hint,
    wide: widget.wide,
    onDrop: _drop,
    onAdd: () => context.push('/drop').ignore(),
    onPaste: widget.paste ? _paste : null,
    onCopies: () => context.push('/clipboard').ignore(),
    onVoice: () => _speak().ignore(),
    onHold: _hold,
    onSlide: _slide,
    onRelease: _release,
    recording: _recording ?? l?.recording,
    onContent: _content,
  );
}
