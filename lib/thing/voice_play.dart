import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/sound.dart';
import '../ui/button_row.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/sound_wave.dart';
import '../ui/words_view.dart';
import 'voice.dart';

/// Plays a voice note, with its words following along and what was found in them.
class VoicePlay extends ConsumerStatefulWidget {
  const VoicePlay(this.thing, {super.key, this.ms});
  final String thing;
  final int? ms;

  @override
  ConsumerState<VoicePlay> createState() => _VoicePlayState();
}

/// A time that somebody said, and the words around it.
typedef Meant = ({String words, String what, DateTime at});

/// Looks for what a time that was found in a voice note belongs to: "book the dentist", Friday.
final meantProvider = FutureProvider.autoDispose.family<Meant?, String>((ref, line) async {
  final core = ref.watch(coreProvider);
  final parts = line
      .split(RegExp(r'[,.;:!?…]+\s*(?:and\s+)?|\s+and\s+'))
      .where((p) => p.trim().isNotEmpty)
      .toList();
  for (final part in [...parts, if (parts.length > 1) line]) {
    final when = object((await core.ask(Ask('when', {'text': part})))['when']);
    final at = momentOr(when['at']);
    // "Before Friday" leaves "before" behind.
    final what = str(when['text']).replaceFirst(RegExp(r'\s+(before|by|until|till|on|at)$'), '');
    if (at != null && what.isNotEmpty) return (words: part.trim(), what: what, at: at);
  }
  return null;
}, retry: (_, _) => null);

class _VoicePlayState extends ConsumerState<VoicePlay> {
  static const _speeds = [1.0, 1.25, 1.5, 2.0];
  late final SoundPlayer _player = ref.read(soundProvider);
  bool _began = false;

  @override
  void didUpdateWidget(VoicePlay old) {
    super.didUpdateWidget(old);
    if (widget.ms != null && widget.ms != old.ms) _began = false;
  }

  Uri _address(Thing t) => ref.read(coreProvider).file(t.main!.root, t.main!.name);

  void _from(Thing t, Duration at) {
    final now = _player.now.value;
    now.thing == t.id && !now.failed
        ? _player.seek(at).ignore()
        : _player.play(t.id, _address(t), from: at).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thingProvider(widget.thing)).value;
    if (t == null) return const YfPage(title: '', children: []);
    if (t.main == null) {
      return YfPage(
        title: t.name,
        children: const [
          YfEmpty(icon: Ph.waveform, title: 'No sound in it', detail: 'Its file is gone.'),
        ],
      );
    }
    if (widget.ms != null && !_began) {
      _began = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _from(t, Duration(milliseconds: widget.ms!)),
      );
    }
    final wave = ref.watch(askProvider(Ask('wave', {'thing': t.id, 'bars': 34}))).value;
    final bars = listOf(wave?['bars'], real);
    return ValueListenableBuilder(
      valueListenable: _player.now,
      builder: (context, now, _) => _page(context, t, now, bars),
    );
  }

  Widget _page(BuildContext context, Thing t, SoundNow now, List<double> bars) {
    final its = now.thing == t.id;
    final length = its && now.length > Duration.zero
        ? now.length
        : Duration(milliseconds: t.main!.ms ?? 0);
    final at = its ? now.at : Duration(milliseconds: whole(t.f['played']));
    final began = at > Duration.zero;
    final said = t.said;
    final (hears, ready, me) = ref.now((s) => (s.on('speech'), s.job('speech').usable, s.me));
    final playing = its && now.playing;
    final speed = now.speed;

    return VoiceFrame(
      title: t.title.isEmpty ? 'Voice note' : t.title,
      actions: [
        YfIconButton(
          icon: Ph.dotsThree,
          label: 'More',
          onTap: () => context.push('/hold/${t.id}').ignore(),
        ),
      ],
      time: sayLength((began ? at : length).inMilliseconds),
      under: its && now.failed
          ? 'It cannot be played. Get it from another device, or open it in another app.'
          : began
          ? 'of ${sayLength(length.inMilliseconds)}'
          : null,
      wave: SoundWave(
        levels: bars.isEmpty ? List.filled(34, .12) : bars,
        part: length == Duration.zero
            ? 0
            : (at.inMilliseconds / length.inMilliseconds).clamp(0, 1).toDouble(),
        height: 96,
        bar: 6,
        onSeek: length == Duration.zero ? null : (x) => _from(t, length * x),
      ),
      words: said.isEmpty
          ? Text(
              hears && ready
                  ? 'The words are on their way, if somebody speaks in it.'
                  : 'Words can be made from it. Turn that on in Settings.',
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            )
          : WordsView(said: said, at: its ? at : null, centred: true, onSeek: (to) => _from(t, to)),
      buttons: [
        RoundButton(
          icon: Ph.arrowCounterClockwise,
          label: 'Back 10 seconds',
          onTap: began
              ? () => _from(
                  t,
                  at > const Duration(seconds: 10)
                      ? at - const Duration(seconds: 10)
                      : Duration.zero,
                )
              : null,
        ),
        RoundButton(
          icon: playing ? PhFill.pause : PhFill.play,
          label: playing ? 'Pause' : 'Play',
          large: true,
          onTap: () => playSound(ref, t),
        ),
        RoundButton(
          icon: Ph.gauge,
          text: '${'$speed'.replaceFirst('.0', '')}×',
          label: 'Speed, now ${'$speed'.replaceFirst('.0', '')}',
          onTap: () => _player
              .speed(_speeds[(_speeds.indexWhere((x) => x >= speed) + 1) % _speeds.length])
              .ignore(),
        ),
      ],
      foot: [
        if (_line(t) case final line?) _Found(line),
        if (said.isNotEmpty)
          VoiceNote(Ph.lockKey, 'Turned into words on ${ready ? sayHere(me) : 'your own devices'}')
        else if (!hears)
          YfQuietButton(
            label: 'Turn speech into words',
            icon: Ph.textAa,
            onTap: () => context.push('/settings').ignore(),
          ),
      ],
    );
  }

  /// The line in which a day or a time was found.
  static String? _line(Thing t) {
    final date = t.facts.where((f) => f.f == 'date' && f.ms != null).firstOrNull;
    if (date == null || t.remind != null) return null;
    return t.said.where((s) => s.ms <= date.ms!).lastOrNull?.text;
  }
}

/// Offers a reminder for what was said.
class _Found extends ConsumerWidget {
  const _Found(this.line);
  final String line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(meantProvider(line)).value;
    // What is over needs no reminder.
    if (m == null || m.at.isBefore(Clock.now())) return const SizedBox.shrink();
    final days = -daysAgo(m.at);
    final day = days == 0
        ? 'today'
        : days == 1
        ? 'tomorrow'
        : days < 7
        ? dayNames[m.at.weekday - 1]
        : sayDate(m.at);
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      child: ButtonRow(
        icon: Ph.bell,
        title: 'Found: ${m.what}, $day',
        detail: 'Add a reminder?',
        button: YfQuietButton(
          label: 'Add',
          icon: Ph.plus,
          expand: false,
          onTap: () => context.push('/remind?text=${Uri.encodeQueryComponent(m.words)}').ignore(),
        ),
      ),
    );
  }
}
