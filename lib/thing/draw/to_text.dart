import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../ui/pen.dart';
import '../photo_view.dart' show Mark;

/// Puts [written] where the words in [found] were written by hand, and takes the handwriting out. With as many lines as
/// were found each goes to its own place, and otherwise all of it goes to the first.
void textInPlace(PenSheet sheet, List<Mark> found, String written) {
  final lines = [
    for (final l in written.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  if (lines.isEmpty) return;
  final shape = sheet.shape ?? 1;
  const all = Size(1, 1);
  final gone = [
    for (final i in sheet.lines)
      if (found.any((m) => m.box.inflate(.02).contains(i.box(all).center))) i,
  ];
  PenText text(String s, Rect? at) => PenText(
    s,
    at: at?.topLeft ?? const Offset(.06, .06),
    // A box is a little higher than its letters.
    size: at == null ? .045 : (at.height / shape * .8).clamp(.02, .2),
    color: gone.isEmpty ? hexOf(YfBrand.yfme.light.ink) : gone.first.color,
  );
  sheet.replace(gone, [
    if (lines.length == found.length)
      for (final (i, l) in lines.indexed) text(l, found[i].box)
    else
      text(lines.join('\n'), found.firstOrNull?.box),
  ]);
}

/// Waits until the core has read the drawing [thing], shows the words, and lets them be put right. Gives what was found
/// and what is to stand there instead.
class WordsSheet extends ConsumerStatefulWidget {
  const WordsSheet({super.key, required this.thing, required this.canPut});
  final String thing;

  /// False for a drawing that is only a picture: nothing can be taken out of it.
  final bool canPut;

  /// A device that is busy with other things should not keep anybody waiting.
  static const patience = Duration(seconds: 20);

  @override
  ConsumerState<WordsSheet> createState() => _WordsSheetState();
}

class _WordsSheetState extends ConsumerState<WordsSheet> {
  final _text = TextEditingController();
  List<Mark>? _found;
  bool _reads = true;
  Timer? _enough;

  @override
  void initState() {
    super.initState();
    _enough = Timer(WordsSheet.patience, () => _done(const []));
  }

  @override
  void dispose() {
    _enough?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _done(List<Mark> found) {
    if (!mounted || _found != null) return;
    _enough?.cancel();
    setState(() {
      _found = found;
      _text.text = found.map((m) => m.text).join('\n');
    });
  }

  /// The job says when it is over, with or without words.
  void _look(Thing? t) {
    if (_found != null || t == null) return;
    final on = ref.read(coreProvider).now.on('words') && !t.yes('hidden');
    if (!on) {
      _reads = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _done(const []));
    } else if (object(t.f['job/words'])['done'] != null) {
      _ask().ignore();
    }
  }

  Future<void> _ask() async {
    try {
      final got = await ref.read(coreProvider).ask(Ask('boxes', {'thing': widget.thing}));
      _done([for (final l in listOf(got['lines'], object)) ?Mark.of(l)]);
    } on Object {
      _done(const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    _look(ref.watch(thingProvider(widget.thing)).value);
    final found = _found;
    if (found == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text('Reading what you wrote', style: YfType.heading.copyWith(color: p.ink)),
          Text(
            'This device does it itself. It takes a moment.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfQuietButton(label: 'Write it myself', onTap: () => _done(const [])),
        ],
      );
    }
    return ListenableBuilder(
      listenable: _text,
      builder: (context, _) {
        final some = _text.text.trim().isNotEmpty;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            Text(
              found.isEmpty ? 'No words found' : 'This is what it says',
              style: YfType.heading.copyWith(color: p.ink),
            ),
            Text(
              found.isNotEmpty
                  ? 'Put right what was read wrong.'
                  : _reads
                  ? 'Handwriting is hard to read. Write it here instead.'
                  : 'Drawings are not read on this device. Write it here instead.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            TextField(
              controller: _text,
              autofocus: found.isEmpty,
              minLines: 1,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              style: YfType.body.copyWith(color: p.ink),
              decoration: const InputDecoration(labelText: 'Text'),
            ),
            if (widget.canPut)
              YfPrimaryButton(
                label: found.isEmpty ? 'Put it in the drawing' : 'Put it in place of the writing',
                icon: Ph.textAa,
                onTap: some ? () => Navigator.of(context).pop((found, _text.text)) : null,
              ),
            YfQuietButton(
              label: 'Copy it',
              icon: Ph.copy,
              onTap: !some
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: _text.text.trim())).ignore();
                      showYfToast(context, 'Copied');
                      Navigator.of(context).pop();
                    },
            ),
          ],
        );
      },
    );
  }
}
