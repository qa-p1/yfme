import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/disk_lock.dart';
import '../system/site_keeper.dart';
import '../system/way_there.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/say.dart';
import '../ui/slider_row.dart';
import '../ui/wide_page.dart';
import 'about.dart';
import 'away.dart';
import 'settings_computer.dart';
import 'settings_sheets.dart';

/// Everything a person can change. On a wide screen the parts are cards beside each other.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final computer = ref.now((s) => s.me.computer);
    if (!context.yfWide) {
      Widget rows(List<Widget> all) => YfCard.rows(all, gap: 6);
      return YfPage(
        title: 'Settings',
        children: [
          const YfSection('Look'),
          LookChoice(match: 'Match ${thisIs(ref.now((s) => s.me))}'),
          rows([const TextSizeRow(), ...lookRows(context, ref)]),
          if (computer) ...[
            const YfSection('Reach it from anywhere'),
            rows(reachRows(context, ref)),
            const YfSection('Space here'),
            const YfCard(child: SpaceHere()),
          ],
          const YfSection('Things that arrive'),
          rows(arriveRows(context, ref)),
          const YfSection('Private'),
          rows([...lockRows(context, ref), ...privateRows(context, ref)]),
          const YfSection('Your stuff'),
          rows([_bringRow(context), const BackupRow(), _outRow(context)]),
          rows([
            if (!computer)
              YfRow(
                icon: Ph.squaresFour,
                title: 'Phone extras',
                detail: ref.now((s) => s.me.kind) == DeviceKind.android
                    ? 'Bubble, tile, widgets'
                    : 'Keyboard, widgets, sharing',
                onTap: () => context.push('/extras'),
              ),
            _aboutRow(context),
          ]),
        ],
      );
    }
    return WidePage(
      title: 'Settings',
      children: [
        CardGrid(
          least: 360,
          most: 2,
          children: [
            if (computer) ...[
              _Card('Reach it from anywhere', reachRows(context, ref)),
              _Card('Clipboard', clipRows(context, ref)),
              const _Card('Space here', [SpaceHere()]),
            ],
            _Card('Look and lock', [
              const LookChoice(match: 'Match'),
              ...lockRows(context, ref, wide: true),
              const BackupRow(button: true),
            ]),
            _Card('Things that arrive', arriveRows(context, ref)),
            _Card('More', [
              const TextSizeRow(),
              ...lookRows(context, ref),
              if (!computer)
                YfRow(
                  icon: Ph.squaresFour,
                  title: 'Tablet extras',
                  detail: 'What else this tablet can do',
                  onTap: () => context.push('/extras'),
                ),
              _aboutRow(context),
            ]),
            _Card('Your stuff', [_bringRow(context), _outRow(context)]),
            _Card('Private', privateRows(context, ref, clipboard: !computer)),
          ],
        ),
      ],
    );
  }
}

Widget _bringRow(BuildContext context) => YfRow(
  icon: Ph.download,
  title: 'Bring in WhatsApp or Telegram',
  detail: 'Chat exports, with photos',
  onTap: () => context.push('/backup?tab=in'),
);

Widget _outRow(BuildContext context) => YfRow(
  icon: Ph.export,
  title: 'Take everything out',
  detail: 'Plain folders and files',
  onTap: () => context.push('/backup?tab=out'),
);

Widget _aboutRow(BuildContext context) => YfRow(
  icon: Ph.info,
  title: 'About',
  detail: 'Version, licences, no tracking',
  onTap: () =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutPage())),
);

/// A card with its title inside, for a wide screen.
class _Card extends StatelessWidget {
  const _Card(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => YfCard(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.s,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: YfType.title.copyWith(color: context.yf.ink)),
        ),
        ...children,
      ],
    ),
  );
}

/// As the system has it, light, or dark.
class LookChoice extends ConsumerWidget {
  const LookChoice({super.key, required this.match});
  final String match;

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfSegmented<String>(
    values: const ['system', 'light', 'dark'],
    labels: [match, 'Light', 'Dark'],
    value: ref.now((s) => s.settings['look'] as String? ?? 'system'),
    onChanged: (v) => ref.run(Setting('look', v)),
  );
}

/// Takes effect when the finger leaves it. Before that the slider would move away under it.
class TextSizeRow extends ConsumerStatefulWidget {
  const TextSizeRow({super.key});

  @override
  ConsumerState<TextSizeRow> createState() => _TextSizeRowState();
}

class _TextSizeRowState extends ConsumerState<TextSizeRow> {
  double? _drag;

  @override
  Widget build(BuildContext context) => SliderRow(
    label: 'Text size',
    min: 80,
    max: 200,
    value: _drag ?? ref.now((s) => realOr(s.settings['text_size']) ?? 1) * 100,
    onChanged: (v) => setState(() => _drag = v),
    onChangeEnd: (v) async {
      await ref.run(Setting('text_size', v.round() / 100));
      if (mounted) setState(() => _drag = null);
    },
  );
}

List<Widget> lookRows(BuildContext context, WidgetRef ref) => [
  if (ref.now((s) => s.me.phone))
    YfSwitchRow(
      icon: Ph.vibrate,
      title: 'Buzz on a tap',
      value: ref.now((s) => s.on('haptics')),
      onChanged: (v) => ref.run(Setting('haptics', v)),
    ),
  YfRow(
    icon: Ph.calendarBlank,
    title: 'Your week starts on',
    detail: weekText(ref.now((s) => s.settings['week_start'])),
    onTap: () => chooseWeek(context, ref),
  ),
  YfRow(
    icon: Ph.navigationArrow,
    title: 'Show the way in',
    detail: ref.now((s) => mapsOf(s)?.label) ?? 'Ask me each time',
    onTap: () => chooseMaps(context, ref),
  ),
];

List<Widget> arriveRows(BuildContext context, WidgetRef ref) {
  final video = ref.now((s) => s.on('save_video'));
  final keeper = ref.watch(siteKeeperProvider);
  final signed = keeper?.sites.where(keeper.signedIn).length ?? 0;
  final here = thisIs(ref.now((s) => s.me));
  return [
    YfSwitchRow(
      icon: Ph.downloadSimple,
      title: 'Save the real video',
      detail: 'When you share a reel or post',
      value: video,
      onChanged: (v) => ref.run(Setting('save_video', v)),
    ),
    if (video)
      YfRow(
        icon: Ph.slidersHorizontal,
        title: 'How videos are saved',
        detail: ref.now(videoText),
        onTap: () => showVideoChoices(context),
      ),
    const JobRow(
      icon: Ph.textAa,
      title: 'Read words in pictures',
      jobs: ['words'],
      detail: 'On this device',
    ),
    const JobRow(icon: Ph.waveform, title: 'Turn speech into words', jobs: ['speech']),
    if (ref.now((s) => s.on('speech')))
      YfRow(
        icon: Ph.microphone,
        title: 'How well it hears',
        detail: ref.now((s) => earText(s.on('ear'), s.job('speech'), s.job('ear'))),
        onTap: () => chooseEar(context),
      ),
    const JobRow(
      icon: Ph.sparkle,
      title: 'Find things by what they mean',
      jobs: ['meaning', 'picture'],
    ),
    YfRow(
      icon: Ph.key,
      title: 'Sites you signed in to',
      detail: signed == 0 ? 'None. Some reels need it' : '$signed, only on this $here',
      onTap: () => context.push('/sites'),
    ),
  ];
}

/// Work this device does by itself. Turning it on gets its model once.
class JobRow extends ConsumerWidget {
  const JobRow({
    super.key,
    required this.icon,
    required this.title,
    required this.jobs,
    this.detail,
  });

  final IconData icon;
  final String title;

  /// More than one when they are only of use together.
  final List<String> jobs;

  /// Instead of the size of what it gets.
  final String? detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = [for (final j in jobs) ref.now((s) => s.jobs[j] ?? const JobState())];
    final size = all.fold(0, (n, j) => n + j.size);
    final here = all.fold(0, (n, j) => n + j.here);
    final problem = all.map((j) => j.problem).nonNulls.firstOrNull;
    final on = all.every((j) => j.on);
    return YfSwitchRow(
      icon: icon,
      title: title,
      detail: problem != null
          ? AppFailure(problem).text
          : all.any((j) => j.getting)
          ? 'Getting it, ${sayPart(size == 0 ? 0 : here / size)} of ${sizeText(size)}'
          : detail ?? 'Downloads ${sizeText(size)} once',
      value: on,
      onChanged: (v) async {
        for (final j in jobs) {
          if (await ref.run(JobOn(j, on: v)) == null) return;
        }
      },
    );
  }
}

/// What opens yfme besides the PIN, by the names the systems have for it.
String _withWhat(DeviceKind k) => switch (k) {
  DeviceKind.windows => 'With Windows Hello',
  DeviceKind.macos => 'With Touch ID or your PIN',
  DeviceKind.iphone || DeviceKind.ipad => 'With Face ID, Touch ID or your PIN',
  DeviceKind.android => 'With your fingerprint or your PIN',
  DeviceKind.linux => 'With your PIN',
};

List<Widget> lockRows(BuildContext context, WidgetRef ref, {bool wide = false}) {
  final on = ref.now((s) => s.on('lock'));
  final after = lockAfterText(ref.now((s) => s.settings['lock_after']));
  Future<void> turn(bool v) async {
    if (v && !ref.read(coreProvider).now.lock.pin && !await askNewPin(context)) return;
    if (context.mounted) await ref.run(Setting('lock', v));
  }

  return [
    YfSwitchRow(
      icon: wide ? Ph.lockKey : Ph.fingerprint,
      title: wide ? 'Lock $after' : 'Lock yfme',
      detail: wide || on ? _withWhat(ref.now((s) => s.me.kind)) : null,
      value: on,
      onChanged: turn,
    ),
    if (on)
      YfRow(
        icon: Ph.timer,
        title: 'When it locks',
        detail: '${after[0].toUpperCase()}${after.substring(1)}',
        onTap: () => chooseLockAfter(context, ref),
      ),
  ];
}

/// What the clipboard keeps, as it stands in its own card on a computer.
List<Widget> clipRows(BuildContext context, WidgetRef ref) => [
  YfSwitchRow(
    icon: Ph.clipboardText,
    title: 'Keep what I copy',
    detail: sayCount(ref.now((s) => wholeOr(s.settings['clip_days']) ?? 30), 'day'),
    value: ref.now((s) => s.on('clip_watch')),
    onChanged: (v) => ref.run(Setting('clip_watch', v)),
  ),
  _skipRow(ref, 'Skip passwords', 'And anything a password app marks'),
  ButtonRow(
    icon: Ph.prohibit,
    title: 'Ignore some apps',
    detail: ignoredText(ref.now((s) => listOf(s.settings['clip_ignore'], str).length)),
    button: YfQuietButton(label: 'Choose', expand: false, onTap: () => showClipChoices(context)),
  ),
];

/// Android tells its apps only that a copy is secret, and yfme asks no further there, whatever is set.
const secretsOnAndroid = 'Kept too. Android phones still leave them out';

Widget _skipRow(WidgetRef ref, String title, [String? detail]) {
  final skip = ref.now((s) => s.on('clip_skip_secrets'));
  return YfSwitchRow(
    icon: Ph.shieldCheck,
    title: title,
    detail: skip ? detail : secretsOnAndroid,
    value: skip,
    onChanged: (v) => ref.run(Setting('clip_skip_secrets', v)),
  );
}

List<Widget> privateRows(BuildContext context, WidgetRef ref, {bool clipboard = true}) => [
  // Hidden things and phones are sealed anyway. When the system does not say how it is, nothing is said.
  if (ref.now((s) => s.me.computer) && ref.watch(diskLockedProvider).value == false)
    YfRow(
      icon: Ph.warning,
      title: 'This disk is not encrypted',
      detail: 'Who has this computer can read your files',
      onTap: () => showDiskLock(context),
    ),
  if (ref.now((s) => !s.me.computer))
    YfSwitchRow(
      icon: Ph.eyeSlash,
      title: 'Hide it among the open apps',
      value: ref.now((s) => s.on('blur')),
      onChanged: (v) => ref.run(Setting('blur', v)),
    ),
  if (clipboard) ...[
    _skipRow(ref, 'Skip passwords in the clipboard'),
    YfRow(
      icon: Ph.clipboardText,
      title: 'What you copy',
      detail: ref.now(
        (s) => s.on('clip_watch')
            ? 'Kept for ${sayCount(wholeOr(s.settings['clip_days']) ?? 30, 'day')}'
            : 'Not kept',
      ),
      onTap: () => showClipChoices(context),
    ),
  ],
  YfRow(
    icon: Ph.globe,
    title: 'Away from home',
    detail: ref.now(
      (s) => !s.on('away')
          ? 'Off'
          : str(s.settings['relay']).isEmpty
          ? 'Direct, or a sealed relay'
          : 'Direct, or your own relay',
    ),
    onTap: () => showAway(context),
  ),
];
