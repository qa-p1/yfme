import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/open_file.dart';
import '../system/unlock.dart';
import '../ui/amounts.dart';
import '../ui/pin_entry.dart';
import '../ui/say.dart';
import 'backup.dart';
import 'long_work.dart';

/// All of it as normal files, for a life without yfme.
class TakeOutCard extends ConsumerStatefulWidget {
  const TakeOutCard({super.key});

  @override
  ConsumerState<TakeOutCard> createState() => _TakeOutCardState();
}

class _TakeOutCardState extends ConsumerState<TakeOutCard> {
  static final _work = longWorkProvider('taking_out');
  bool _hidden = false;

  Future<void> _go() async {
    final hidden = _hidden;
    if (hidden && !await _unlock()) return;
    if (!mounted) return;
    final locker = ref.read(lockerProvider.notifier);
    final work = ref.read(_work.notifier);
    final to = await pickFolder(context, ref, 'yfme writes your files into the folder you pick.');
    if (to == null) return hidden ? locker.close() : null;
    await work.start(TakeOut(to, hidden: hidden), after: hidden ? locker.close : null);
  }

  Future<bool> _unlock() async {
    if (ref.read(coreProvider).now.lock.open) return true;
    if (await ref.read(lockerProvider.notifier).bySystem('Take out hidden things too')) return true;
    if (!mounted) return false;
    return await showYfSheet<bool>(context, builder: (_) => const _HiddenPin()) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final work = ref.watch(_work);
    final used = whole(ref.watch(askProvider(const Ask('storage'))).value?['used']);
    final (hidden, pin) = ref.now((s) => (s.counts.hidden, s.lock.pin));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard(
          padding: const EdgeInsets.all(YfSpace.xl),
          progress: work.busy ? work.part ?? 0 : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.blocks,
            children: [
              Text('Everything as normal files', style: YfType.heading.copyWith(color: p.ink)),
              Text(
                'Folders by month, your notes as text and a list you can open in any browser. Works without yfme.',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
              if (work.busy)
                YfQuietButton(
                  label: 'Stop, at ${sayPart(work.part ?? 0)}',
                  icon: Ph.stop,
                  onTap: ref.read(_work.notifier).stop,
                )
              else
                YfPrimaryButton(
                  label: 'Take it all out',
                  icon: Ph.export,
                  trailing: used > 0 ? sizeText(used) : null,
                  onTap: _go,
                ),
            ],
          ),
        ),
        if (hidden > 0 && pin && !work.busy)
          YfCard.rows([
            YfSwitchRow(
              icon: Ph.eyeSlash,
              title: 'Hidden things too',
              detail: 'Out there nothing seals them',
              value: _hidden,
              onChanged: (v) => setState(() => _hidden = v),
            ),
          ]),
        if (work.problem != null)
          YfCard(
            child: YfRow(
              icon: Ph.warning,
              title: 'It did not work',
              detail: '${work.problem!.text} What was written until then is still there.',
            ),
          )
        else if (work.result != null)
          _Out(work: work),
      ],
    );
  }
}

class _Out extends ConsumerWidget {
  const _Out({required this.work});
  final LongWork work;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = work.result!;
    final folder = str(r['folder']);
    final away = whole(r['away']);
    final opener = ref.watch(fileOpenerProvider);
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          YfRow(
            icon: Ph.check,
            title:
                '${sayCount(whole(r['things']), 'thing')} in “${folderName(folder)}”'
                '${work.stopped ? ', then you stopped it' : ''}',
            detail: away == 0
                ? 'Open “index.html” in it with any browser'
                : '${sayCount(away, 'file')} ${away == 1 ? 'is' : 'are'} only on your other devices. The list says which.',
          ),
          if (opener.canShow)
            YfQuietButton(
              label: 'Show the folder',
              icon: Ph.folderOpen,
              onTap: () async {
                try {
                  await opener.show(folder);
                } on Object catch (e) {
                  if (context.mounted) showFailure(context, e);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _HiddenPin extends ConsumerWidget {
  const _HiddenPin();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text(
        'Unlock to take hidden things out',
        style: YfType.heading.copyWith(color: context.yf.ink),
      ),
      PinEntry(
        wait: ref.now((s) => s.lock.wait),
        onPin: (pin) async {
          final wrong = await ref.read(lockerProvider.notifier).byPin(pin);
          if (wrong == null && context.mounted) Navigator.of(context).pop(true);
          return wrong;
        },
      ),
    ],
  );
}
