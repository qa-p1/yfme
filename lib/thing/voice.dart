import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'voice_play.dart';
import 'voice_record.dart';

/// A voice note: recording a new one, or hearing one that is there.
class VoicePage extends StatelessWidget {
  const VoicePage({super.key, this.thing, this.ms});

  /// Without a thing it records a new one.
  final String? thing;

  /// Where it begins to play. Without it, it waits for the button.
  final int? ms;

  @override
  Widget build(BuildContext context) =>
      thing == null ? const VoiceRecord() : VoicePlay(thing!, ms: ms, key: ValueKey(thing));
}

/// The page both share: a title above, the time, the wave and the words in the middle, the buttons and [foot] below. On a
/// low screen all of it scrolls.
class VoiceFrame extends StatelessWidget {
  const VoiceFrame({
    super.key,
    required this.title,
    this.actions = const [],
    required this.time,
    this.under,
    required this.wave,
    required this.words,
    required this.buttons,
    this.foot = const [],
  });

  final String title;
  final List<Widget> actions;
  final String time;

  /// A line below the time.
  final String? under;
  final Widget wave;
  final Widget words;
  final List<Widget> buttons;
  final List<Widget> foot;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget centred(Widget child) => Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
        child: child,
      ),
    );
    final middle = [
      Semantics(
        liveRegion: false,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(time, style: YfType.big.copyWith(color: p.ink)),
        ),
      ),
      if (under != null)
        Text(
          under!,
          textAlign: TextAlign.center,
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      const SizedBox(height: YfSpace.s),
      Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 300), child: wave),
      ),
      const SizedBox(height: YfSpace.s),
    ];
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // The words get what is left. Below this there would be no room for them.
            final low = box.maxHeight < 700 * MediaQuery.textScalerOf(context).scale(1);
            final bar = YfTopBar(title: title, actions: actions);
            final below = [
              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: buttons),
              ...foot,
            ];
            const pad = EdgeInsets.fromLTRB(20, 14, 20, 28);
            if (low) {
              return SingleChildScrollView(
                padding: pad,
                child: centred(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: YfSpace.l,
                    children: [
                      bar,
                      ...middle,
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 260),
                        child: words,
                      ),
                      ...below,
                    ],
                  ),
                ),
              );
            }
            return Padding(
              padding: pad,
              child: centred(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: YfSpace.l,
                  children: [
                    bar,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: YfSpace.s,
                        children: [
                          ...middle,
                          Flexible(child: words),
                        ],
                      ),
                    ),
                    ...below,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One of the round buttons below: small ones beside a large one.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.large = false,
    this.text,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool large;

  /// Stands in place of the icon.
  final String? text;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final size = large ? 92.0 : 60.0;
    final fg = large ? p.onAccent : p.ink;
    return YfPress(
      onTap: onTap,
      radius: size / 2,
      color: large ? p.accent : p.raised,
      label: label,
      haptic: large,
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: text == null
              ? Icon(icon, size: large ? 44 : 29, color: fg)
              : ExcludeSemantics(
                  child: Text(
                    text!,
                    textScaler: TextScaler.noScaling,
                    style: YfType.number.copyWith(color: fg),
                  ),
                ),
        ),
      ),
    );
  }
}

/// A quiet line with a sign, centred at the end of the page.
class VoiceNote extends StatelessWidget {
  const VoiceNote(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: YfSpace.s,
    children: [
      Icon(icon, size: 18, color: context.yf.accent),
      Flexible(
        child: Text(text, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
      ),
    ],
  );
}
