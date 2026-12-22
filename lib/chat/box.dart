import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/paste.dart';
import '../system/recorder.dart';
import '../ui/drop_box.dart';
import '../ui/explain.dart';

/// The drop box with what it does: drops what is written, takes what was copied, records while the microphone is held.
class ChatBox extends ConsumerStatefulWidget {
  const ChatBox({
    super.key,
    this.focus,
    this.hint = 'Drop anything',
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
  void dispose() {
    if (_recording != null) _recorder.cancel().ignore();
    _stopClock();
    super.dispose();
  }

  Future<bool> _drop(String text) async => await ref.drop(Drop(text: text)) != null;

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
      await ref.drop(Drop(files: got.files));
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
      final folder = Directory(path.join((await getTemporaryDirectory()).path, 'yfme'));
      await folder.create(recursive: true);
      final to = path.join(folder.path, '${Clock.now().microsecondsSinceEpoch}.$ext');
      await File(to).writeAsBytes(data, flush: true);
      file = DropFile(path: to, name: name, take: true);
    }
    if (mounted) await ref.drop(Drop(files: [file]));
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
    await ref.drop(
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
  Widget build(BuildContext context) => DropBox(
    controller: ref.watch(_draftProvider),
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
