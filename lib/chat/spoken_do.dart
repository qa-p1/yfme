import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/next_drop.dart';
import '../system/screen_recorder.dart';
import '../ui/amounts.dart';
import '../ui/ask_sheet.dart';
import '../ui/kind.dart';
import '../ui/say.dart';
import '../ui/thing_words.dart';
import 'at.dart';
import 'at_do.dart';
import 'keep_here.dart';
import 'spoken.dart';

/// What the line over the box says while somebody speaks.
(IconData, String, String) sayListening(
  String words, {
  List<String> others = const [],
  required bool thinking,
  required int turn,
}) {
  if (words.isEmpty) {
    return thinking
        ? (Ph.microphone, 'One moment', 'Reading what you said')
        : (
            Ph.microphone,
            'Say what to do',
            'Like “${spokenExamples[turn % spokenExamples.length].$2}”',
          );
  }
  final (icon, name) = switch (Spoken.of(words, others: others)) {
    SpokenAt(:final call) => (call.what.icon, call.what.label),
    SpokenPage(:final icon, :final label) => (icon, label),
    SpokenDeed(:final deed) => (deed.icon, deed.label),
    SpokenText() => (Ph.microphone, thinking ? 'One moment' : 'Listening'),
  };
  return (icon, name, '“$words”');
}

/// Does what was said, with what yfme can do already. Gives the words that shall stand in the box, because they are no command or
/// nothing came of them.
Future<String> doSpoken(
  BuildContext context,
  WidgetRef ref,
  Spoken said, {
  required bool Function(At) can,
  required Future<void> Function() paste,
}) async {
  switch (said) {
    case SpokenText(:final text):
      return text;
    case SpokenPage(:final path):
      context.push(path).ignore();
    case SpokenAt(:final call):
      if (!can(call.what)) {
        showYfToast(context, '${capital(sayHere(ref.read(coreProvider).now.me))} cannot do that');
        return said.written;
      }
      return await doAt(context, ref, call) ? '' : said.written;
    case SpokenDeed():
      try {
        return await _deed(context, ref, said, paste);
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
  }
  return '';
}

Future<String> _deed(
  BuildContext context,
  WidgetRef ref,
  SpokenDeed said,
  Future<void> Function() paste,
) async {
  final core = ref.read(coreProvider);
  void tell(String text, {String? action, VoidCallback? on}) {
    if (context.mounted) showYfToast(context, text, action: action, onAction: on);
  }

  switch (said.deed) {
    case Deed.nothing:
      break;
    case Deed.help:
      await showYfSheet<void>(context, builder: (_) => const SayingsSheet());
    case Deed.undo:
      final t = await _last(core);
      if (t == null) {
        tell('There is nothing to remove');
      } else if (await ref.run(Remove([t.id])) != null) {
        tell(
          'Removed ${_called(t)}. It stays for 30 days.',
          action: 'Bring back',
          on: () => core.run(BringBack([t.id])).ignore(),
        );
      }
    case Deed.pin:
      final t = await _last(core);
      if (t == null) {
        tell('There is nothing to pin');
      } else if (await ref.run(SetField(t.id, 'pinned', true)) != null) {
        tell('Pinned ${_called(t)}');
      }
    case Deed.lock:
      if (!core.now.lock.pin) {
        tell(
          'Choose a PIN first',
          action: 'Settings',
          on: () => context.push('/settings').ignore(),
        );
      } else if (await ref.run(const LockNow()) != null) {
        tell('Locked');
      }
    case Deed.paste:
      await paste();
    case Deed.ring:
      final d = said.device;
      if (d == null) {
        tell('There is no other ${said.rest} here');
      } else if (_awake(tell, d) && await ref.run(DoOn(d.id, const {'t': 'ring'})) != null) {
        tell('${d.name} rings now');
      }
    case Deed.send:
      // Another device may be asleep: it gets it when it wakes up.
      final d = said.device!;
      ref.read(nextDropProvider.notifier).to(d.id);
      if (await ref.dropNext(Drop(text: said.rest)) == null) {
        ref.read(nextDropProvider.notifier).to(null);
        return said.rest;
      }
      tell('Sent to ${d.name}');
    case Deed.stopScreen:
      if (ref.read(screenRecordingProvider) == null) {
        tell('The screen is not recorded');
      } else {
        await ref.read(screenRecordingProvider.notifier).stop();
      }
    case Deed.pause:
      if (await ref.run(const PauseMove()) != null) tell('Everything waits');
    case Deed.resume:
      if (await ref.run(const PauseMove(paused: false)) != null) tell('It goes on');
    case Deed.sum:
      // The chat shows the answer below it, as when it is written.
      return await ref.dropNext(Drop(text: said.rest)) == null ? said.rest : '';
  }
  return '';
}

bool _awake(void Function(String) tell, Device d) {
  if (d.connected) return true;
  tell('${d.name} is asleep. Wake it first.');
  return false;
}

/// The newest thing that was dropped on this device. One that has just come from another is not what somebody means here.
Future<Thing?> _last(CoreApi core) async => (await core.things(
  const Query(),
  limit: 60,
)).things.where((t) => t.by == core.now.me.id).firstOrNull;

String _called(Thing t) {
  final name = (t.name.isEmpty ? wordsIn(t) : t.name).trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.isEmpty) return 'it';
  return '“${name.characters.length > 40 ? '${name.characters.take(38)}…' : name}”';
}

/// What can be said.
class SayingsSheet extends StatelessWidget {
  const SayingsSheet({super.key});

  @override
  Widget build(BuildContext context) => AskSheet(
    title: 'What you can say',
    text: 'In English, in your own words. What is no command comes into the box as text.',
    children: [for (final (icon, say) in spokenExamples) YfRow(icon: icon, title: say)],
  );
}

/// What somebody chooses who taps the microphone before yfme can understand words.
enum FirstWords { get, record }

/// Offers to get what words are understood with, once. [job] tells how far that is.
class FirstWordsSheet extends ConsumerWidget {
  const FirstWordsSheet({super.key, this.better = false});

  /// It hears already, and could hear much better.
  final bool better;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (on, job) = ref.now((s) => (s.on('speech'), s.job('speech')));
    if (better) {
      return AskSheet(
        title: 'yfme can hear better now',
        text:
            'Also when you mumble, or when it is loud around you. For that it downloads '
            '${sizeText(job.size - job.here)} once, best on Wi-Fi. Until it is here, it hears as before.',
        children: [
          YfPrimaryButton(
            label: 'Download it',
            onTap: () => Navigator.of(context).pop(FirstWords.get),
          ),
          YfQuietButton(label: 'Not now', onTap: () => Navigator.of(context).pop()),
        ],
      );
    }
    final comes = on && job.problem == null;
    return AskSheet(
      title: 'Tell yfme what to do',
      text: comes
          ? 'What it understands words with is on its way: ${sayPart(job.part)} of ${sizeText(job.size)}. '
                'Tap the microphone again when it is here.'
          : 'Say “Save my current location as home” or “Set a reminder”, and it is done. For that it downloads '
                '${sizeText(job.size)} once, best on Wi-Fi. Your voice stays on this device. Voice notes and videos are turned into words with it, too.',
      children: [
        if (job.problem case final code?)
          Text(AppFailure(code).text, style: YfType.body.copyWith(color: context.yf.warn)),
        if (comes)
          YfPrimaryButton(label: 'All right', onTap: () => Navigator.of(context).pop())
        else
          YfPrimaryButton(
            label: 'Download it',
            onTap: () => Navigator.of(context).pop(FirstWords.get),
          ),
        YfQuietButton(
          label: 'Record a voice note',
          icon: Ph.microphone,
          onTap: () => Navigator.of(context).pop(FirstWords.record),
        ),
      ],
    );
  }
}
