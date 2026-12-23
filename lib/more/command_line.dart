import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../system/computer.dart';
import '../ui/thing_body.dart';

/// What can be written, as `yfme --help` says it too.
const _commands = [
  ('yfme send report.pdf', 'Puts a file, a folder, a link or a text in the chat'),
  ('ls | yfme send -', 'Puts in what another program wrote'),
  ('yfme find invoice', 'Searches'),
  ('yfme list', 'The newest things'),
  ('yfme get 5f2c .', 'Writes a thing to a folder. The letters stand in the list'),
  ('yfme paste', 'What you copied last, on any device'),
  ('yfme find invoice --json', 'Any answer for another program to read'),
  ('yfme home', 'Keeps a full copy on a machine without a screen'),
];

/// yfme without a window, for who likes to type.
class CommandLineRow extends StatelessWidget {
  const CommandLineRow({super.key});

  @override
  Widget build(BuildContext context) => YfRow(
    icon: Ph.terminalWindow,
    title: 'Command line',
    detail: context.yfWide ? 'yfme send, yfme find, yfme paste' : 'yfme send, yfme find',
    onTap: () => showYfSheet<void>(context, builder: (_) => const _Commands()),
  );
}

class _Commands extends ConsumerWidget {
  const _Commands();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final here = ref.now((s) => s.me.computer);
    final at = here ? ref.watch(computerProvider).commandLine : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Command line', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          here
              ? 'Open a terminal and write one of these. They use the yfme that runs, or open the chat themselves.'
              : 'On your computers, in a terminal. It comes with yfme.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        for (final (command, what) in [
          ..._commands,
          if (at != null) (at, 'In place of yfme, when your terminal does not know that word'),
        ])
          Row(
            spacing: YfSpace.s,
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(command, style: codeStyle(context)),
                      Text(what, style: YfType.caption.copyWith(color: p.inkSoft)),
                    ],
                  ),
                ),
              ),
              YfIconButton(
                icon: Ph.copy,
                label: 'Copy $command',
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: command));
                  if (context.mounted) showYfToast(context, 'Copied');
                },
              ),
            ],
          ),
      ],
    );
  }
}
