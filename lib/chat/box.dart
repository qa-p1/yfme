import 'dart:async';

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
import '../ui/drop_box.dart';
import '../ui/explain.dart';
import 'at.dart';
import 'at_do.dart';
import 'at_strip.dart';
import 'drop_ways.dart';

/// The drop box with what it does: drops what is written, takes what was copied, records while the microphone is held.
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

  @override
  void initState() {
    super.initState();
    _text.addListener(_written);
  }

  @override
  void dispose() {
    _text.removeListener(_written);
    if (_recording != null) _recorder.cancel().ignore();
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
    if (a.opens == null) return _put('@${a.name} ');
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

  Future<void> _hold() async {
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
        child: _box(context),
      ),
    );
  }

  Widget _box(BuildContext context) => DropBox(
    controller: _text,
    focus: widget.focus,
    hint: widget.hint,
    wide: widget.wide,
    onDrop: _drop,
    onAdd: () => context.push('/drop').ignore(),
    onPaste: widget.paste ? _paste : null,
    onCopies: () => context.push('/clipboard').ignore(),
    onVoice: () => context.push('/voice').ignore(),
    onHold: _hold,
    onSlide: _slide,
    onRelease: _release,
    recording: _recording,
    onContent: _content,
  );
}
