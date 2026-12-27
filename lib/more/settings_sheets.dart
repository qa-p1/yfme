import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/ask_sheet.dart';
import '../ui/ear_choice.dart';
import '../ui/say.dart';
import 'ignore_sheet.dart';

/// `1 minute`, `an hour`: how long yfme waits until it locks.
String lockAfterText(Object? seconds) => switch (whole(seconds)) {
  0 => 'at once',
  3600 => 'after 1 hour',
  final n => 'after ${sayCount(n ~/ 60, 'minute')}',
};

/// How good a saved video is, in a word.
String videoText(CoreState s) => s.on('sound_only')
    ? 'Only the sound'
    : s.settings['video_size'] == 'best'
    ? 'The best there is'
    : s.settings['video_size'] == '2160'
    ? 'Up to 4K'
    : 'Up to ${s.settings['video_size'] ?? 1080}p';

String weekText(Object? start) => switch (start) {
  'monday' => 'Monday',
  'sunday' => 'Sunday',
  _ => 'As usual where you live',
};

/// One question with a few answers, which count at once.
Future<void> _choose<T>(
  BuildContext context, {
  required String title,
  required String text,
  required List<YfChoice<T>> choices,
  required T value,
  required void Function(T v) onPick,
}) => showYfSheet<void>(
  context,
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text(title, style: YfType.heading.copyWith(color: context.yf.ink)),
      Text(text, style: YfType.body.copyWith(color: context.yf.inkSoft)),
      YfChips<T>(
        inCard: true,
        choices: choices,
        value: value,
        onChanged: (v) {
          Navigator.of(context).pop();
          onPick(v);
        },
      ),
    ],
  ),
);

Future<void> chooseLockAfter(BuildContext context, WidgetRef ref) => _choose<int>(
  context,
  title: 'When does yfme lock?',
  text: 'Counted from when you last used it. The same on all your devices.',
  choices: const [
    YfChoice(0, 'At once'),
    YfChoice(60, '1 minute'),
    YfChoice(300, '5 minutes'),
    YfChoice(900, '15 minutes'),
    YfChoice(3600, '1 hour'),
  ],
  value: whole(ref.read(coreProvider).now.settings['lock_after']),
  onPick: (v) => ref.run(Setting('lock_after', v)),
);

/// Which model hears, and how far the large one is when it is still on its way.
String earText(bool large, JobState small, JobState better) => !large
    ? 'Small, ${sizeText(small.size)}'
    : better.problem != null && !better.ready
    ? 'The small one. ${AppFailure(better.problem!).text}'
    : better.ready
    ? 'Large, ${sizeText(better.size)}'
    : 'The small one, until the large one is here: ${sayPart(better.part)}';

Future<void> chooseEar(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const _EarSheet());

class _EarSheet extends ConsumerStatefulWidget {
  const _EarSheet();

  @override
  ConsumerState<_EarSheet> createState() => _EarSheetState();
}

class _EarSheetState extends ConsumerState<_EarSheet> {
  late bool _large = ref.read(coreProvider).now.on('ear');

  @override
  Widget build(BuildContext context) {
    final (on, small, better) = ref.now((s) => (s.on('ear'), s.job('speech'), s.job('ear')));
    return AskSheet(
      title: 'How well yfme hears',
      text: 'For the microphone in the chat, voice notes and videos. What yfme can do for you is the same with both.',
      children: [
        EarChoice(
          large: _large,
          small: small,
          better: better,
          onChanged: (v) => setState(() => _large = v),
        ),
        if (_large == on)
          YfPrimaryButton(label: 'Keep it so', onTap: () => Navigator.of(context).pop())
        else
          YfPrimaryButton(
            label: _large ? 'Download it' : 'Use the small one',
            trailing: _large ? null : 'frees ${sizeText(better.here)}',
            onTap: () async {
              if (await ref.run(JobOn('ear', on: _large)) != null && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
      ],
    );
  }
}

Future<void> chooseWeek(BuildContext context, WidgetRef ref) => _choose<String>(
  context,
  title: 'When does your week start?',
  text: 'For “next week”, and for the calendar.',
  choices: const [
    YfChoice('', 'As usual where I live'),
    YfChoice('monday', 'Monday'),
    YfChoice('sunday', 'Sunday'),
  ],
  value: str(ref.read(coreProvider).now.settings['week_start']),
  onPick: (v) => ref.run(Setting('week_start', v.isEmpty ? null : v)),
);

/// How links are saved: how sharp, or only the sound, and their words.
Future<void> showVideoChoices(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const _VideoSheet());

class _VideoSheet extends ConsumerWidget {
  const _VideoSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final size = ref.now((s) => str(s.settings['video_size']));
    final sound = ref.now((s) => s.on('sound_only'));
    final words = ref.now((s) => s.settings['save_captions'] != false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('How videos are saved', style: YfType.heading.copyWith(color: p.ink)),
        YfSwitchRow(
          icon: Ph.musicNotes,
          title: 'Only the sound',
          detail: 'For talks and music, much smaller',
          value: sound,
          onChanged: (v) => ref.run(Setting('sound_only', v)),
        ),
        if (!sound) ...[
          Text(
            'How sharp, at most. Sharper ones need more space.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfChips<String>(
            inCard: true,
            choices: const [
              YfChoice('480', '480p'),
              YfChoice('720', '720p'),
              YfChoice('1080', '1080p'),
              YfChoice('1440', '1440p'),
              YfChoice('2160', '4K'),
              YfChoice('best', 'The best there is'),
            ],
            value: size,
            onChanged: (v) => ref.run(Setting('video_size', v)),
          ),
        ],
        YfSwitchRow(
          icon: Ph.textAa,
          title: 'Keep the words of a post',
          detail: 'So that you find it by them',
          value: words,
          onChanged: (v) => ref.run(Setting('save_captions', v)),
        ),
      ],
    );
  }
}

/// Everything about what was copied, for a phone. On a computer these stand in a card.
Future<void> showClipChoices(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const _ClipSheet());

class _ClipSheet extends ConsumerWidget {
  const _ClipSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('What you copy', style: YfType.heading.copyWith(color: context.yf.ink)),
      YfSwitchRow(
        icon: Ph.clipboardText,
        title: 'Keep what I copy',
        value: ref.now((s) => s.on('clip_watch')),
        onChanged: (v) => ref.run(Setting('clip_watch', v)),
      ),
      const ClipDays(),
      YfSwitchRow(
        icon: Ph.chatCircle,
        title: 'Show copies in the chat',
        value: ref.now((s) => s.on('clip_lines')),
        onChanged: (v) => ref.run(Setting('clip_lines', v)),
      ),
      YfRow(
        icon: Ph.prohibit,
        title: 'Ignore some apps',
        detail: ignoredText(ref.now((s) => listOf(s.settings['clip_ignore'], str).length)),
        onTap: () => showIgnored(context),
      ),
    ],
  );
}

String ignoredText(int n) => n == 0 ? 'None yet' : sayCount(n, 'app');

/// After how many days a copy goes, unless it is pinned.
class ClipDays extends ConsumerWidget {
  const ClipDays({super.key});

  static const _days = [1, 7, 30, 90, 365];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.now((s) => wholeOr(s.settings['clip_days']) ?? 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        Text(
          'A copy goes after this long. What you pin stays.',
          style: YfType.body.copyWith(color: context.yf.inkSoft),
        ),
        YfChips<int>(
          inCard: true,
          choices: [
            for (final n in {..._days, now}.toList()..sort())
              YfChoice(n, n == 365 ? '1 year' : sayCount(n, 'day')),
          ],
          value: now,
          onChanged: (n) => ref.run(Setting('clip_days', n)),
        ),
      ],
    );
  }
}

/// Asks for a new PIN, twice. True when it is set.
Future<bool> askNewPin(BuildContext context) async =>
    await showYfSheet<bool>(context, builder: (_) => const PinSheet()) ?? false;

class PinSheet extends ConsumerStatefulWidget {
  const PinSheet({super.key});

  @override
  ConsumerState<PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends ConsumerState<PinSheet> {
  final _pin = TextEditingController();
  String? _first;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final pin = _pin.text;
    if (pin.length < 4) return setState(() => _problem = 'At least 4 numbers');
    if (_first == null) {
      _pin.clear();
      return setState(() => (_first = pin, _problem = null));
    }
    if (_first != pin) {
      _pin.clear();
      return setState(() => (_first = null, _problem = 'They were not the same. Once more.'));
    }
    setState(() => _busy = true);
    final done = await ref.run(SetPin(pin));
    if (!mounted) return;
    if (done != null) return Navigator.of(context).pop(true);
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(
          _first == null ? 'Choose a PIN' : 'The same PIN again',
          style: YfType.heading.copyWith(color: p.ink),
        ),
        Text(
          'It opens yfme and what you hide. Nobody can tell it to you when you forget it.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        TextField(
          controller: _pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 12,
          style: YfType.heading.copyWith(color: p.ink),
          decoration: InputDecoration(labelText: 'PIN', counterText: '', errorText: _problem),
          onSubmitted: (_) => _next(),
        ),
        YfPrimaryButton(
          label: _first == null ? 'Go on' : 'Use this PIN',
          busy: _busy,
          onTap: _next,
        ),
      ],
    );
  }
}
