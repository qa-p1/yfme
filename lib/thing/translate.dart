import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/languages.dart';
import '../ui/say.dart';

/// Asks for a language that [sample] can be translated to on this device. One that is not here yet says how large its
/// download is, and starts only when it is told to. Null when nothing was picked.
Future<String?> pickLanguage(BuildContext context, String sample) =>
    showYfSheet<String>(context, builder: (_) => _LanguageSheet(sample));

/// Words in another language. What cannot be translated stays as it is.
final translatedProvider = FutureProvider.autoDispose.family<String, ({String text, String to})>((
  ref,
  q,
) async {
  if (q.text.trim().isEmpty) return q.text;
  final got = await ref
      .watch(coreProvider)
      .ask(Ask('translate', {'text': q.text, 'from': '', 'to': q.to}));
  final text = str(got['text']);
  return text.isEmpty ? q.text : text;
}, retry: (_, _) => null);

/// Reads the words in [to] once they are made, and the original until then.
String inLanguage(WidgetRef ref, String text, String? to) =>
    to == null ? text : ref.watch(translatedProvider((text: text, to: to))).value ?? text;

class _LanguageSheet extends ConsumerStatefulWidget {
  const _LanguageSheet(this.sample);
  final String sample;

  @override
  ConsumerState<_LanguageSheet> createState() => _LanguageSheetState();
}

class _LanguageSheetState extends ConsumerState<_LanguageSheet> {
  String? _to;
  Map<String, Object?>? _needs;
  String? _wrong;
  bool _busy = false;

  Future<void> _try(String to) async {
    setState(() {
      _to = to;
      _needs = _wrong = null;
      _busy = true;
    });
    try {
      final got = await ref
          .read(coreProvider)
          .ask(Ask('translate', {'text': widget.sample, 'from': '', 'to': to}));
      if (!mounted || _to != to) return;
      if (listOf(got['needs'], str).isEmpty) return Navigator.of(context).pop(to);
      setState(() => _needs = got);
    } on Object catch (e) {
      final f = failureOf(e);
      if (mounted && _to == to) {
        setState(
          () => _wrong = f.code == 'not_supported'
              ? 'It is in ${languageName(to)} already, or in a language that yfme cannot read.'
              : f.text,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = [
      for (final l in listOf(
        ref.watch(askProvider(const Ask('languages'))).value?['languages'],
        (x) => x,
      ))
        str(l is List ? l.firstOrNull : l),
    ];
    final needs = listOf(_needs?['needs'], str);
    final jobs = ref.now((s) => [for (final n in needs) s.job(n)]);
    final getting = jobs.any((j) => j.getting);
    if (needs.isNotEmpty && jobs.every((j) => j.on && j.ready && j.size > 0)) {
      // The download came.
      final to = _to!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _needs != null) Navigator.of(context).pop(to);
      });
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Translate to', style: YfType.heading.copyWith(color: p.ink)),
        YfChips<String>(
          inCard: true,
          choices: [for (final l in all) YfChoice(l, languageName(l))],
          value: _to,
          onChanged: _try,
        ),
        if (_wrong != null)
          Text(_wrong!, style: YfType.body.copyWith(color: p.inkSoft))
        else if (needs.isNotEmpty) ...[
          Text(
            'This language needs a download of ${sayBytes(whole(_needs?['size']))}, once. '
            'Then it works on this device without internet.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfPrimaryButton(
            label: getting ? 'Getting it' : 'Get the language',
            icon: Ph.downloadSimple,
            busy: getting,
            trailing: getting
                ? sayPart(jobs.map((j) => j.part).reduce((a, b) => a + b) / jobs.length)
                : null,
            onTap: () async {
              for (final n in needs) {
                if (await ref.run(JobOn(n)) == null) return;
              }
            },
          ),
        ] else if (_busy)
          Text('Looking at the words', style: YfType.body.copyWith(color: p.inkSoft)),
      ],
    );
  }
}

/// "Translate", or the way back to the original.
class TranslateButton extends StatelessWidget {
  const TranslateButton({super.key, required this.to, required this.sample, required this.onPick});
  final String? to;
  final String sample;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) => YfQuietButton(
    label: to == null ? 'Translate' : 'Show the original',
    icon: to == null ? Ph.translate : Ph.arrowCounterClockwise,
    onTap: () async {
      if (to != null) return onPick(null);
      final got = await pickLanguage(context, sample);
      if (got != null) onPick(got);
    },
  );
}
