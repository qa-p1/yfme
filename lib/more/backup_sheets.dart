import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// Asks for the password of a backup in [folder] and starts it. Gives the recovery words of a new one, nothing for a disk
/// that has one already, and null when the person went back.
Future<String?> askPassword(BuildContext context, String folder) =>
    showYfSheet<String>(context, builder: (_) => _PasswordSheet(folder));

class _PasswordSheet extends ConsumerStatefulWidget {
  const _PasswordSheet(this.folder);
  final String folder;

  @override
  ConsumerState<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends ConsumerState<_PasswordSheet> {
  final _one = TextEditingController();
  final _two = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _one.dispose();
    _two.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_one.text.length < 8) return setState(() => _problem = 'At least 8 letters or numbers');
    if (_one.text != _two.text) return setState(() => _problem = 'They are not the same');
    setState(() => (_busy = true, _problem = null));
    try {
      final r = await ref.read(coreProvider).run(Backup(widget.folder, password: _one.text));
      if (mounted) Navigator.of(context).pop(str(r['words']));
    } on Object catch (e) {
      final f = failureOf(e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = switch (f.code) {
          'wrong_password' => 'There is a backup on this disk already, with another password. Write that one, or pick another folder.',
          'refused' => 'That folder belongs to yfme itself. Pick one on another disk.',
          _ => f.text,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('A password for the backup', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'Without it, or your recovery words, nobody can read the disk. Nobody can tell it to you when you forget '
          'it.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        SecretField(controller: _one, label: 'Password', autofocus: true),
        SecretField(
          controller: _two,
          label: 'The same again',
          error: _problem,
          onSubmitted: _start,
        ),
        YfPrimaryButton(label: 'Back up', icon: Ph.lockKey, busy: _busy, onTap: _start),
      ],
    );
  }
}

/// A field for a password, which can be looked at.
class SecretField extends StatefulWidget {
  const SecretField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  State<SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<SecretField> {
  bool _seen = false;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    autofocus: widget.autofocus,
    obscureText: !_seen,
    enableSuggestions: false,
    autocorrect: false,
    textInputAction: widget.onSubmitted == null ? TextInputAction.next : TextInputAction.done,
    onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
    style: YfType.body.copyWith(color: context.yf.ink),
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: widget.error,
      errorMaxLines: 4,
      suffixIcon: YfIconButton(
        icon: _seen ? Ph.eyeSlash : Ph.eye,
        label: _seen ? 'Hide the password' : 'Show the password',
        onTap: () => setState(() => _seen = !_seen),
      ),
    ),
  );
}

/// The twelve recovery words, to write down on paper.
Future<void> showWords(BuildContext context, String words) =>
    showYfSheet<void>(context, builder: (_) => _WordsSheet(words.split(' ')));

class _WordsSheet extends ConsumerWidget {
  const _WordsSheet(this.words);
  final List<String> words;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Your recovery words', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'Write them on paper, in this order. They open the disk when the password is forgotten and every device is '
          'gone.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final columns = MediaQuery.textScalerOf(context).scale(15) > 20 || box.maxWidth < 260
                ? 1
                : 2;
            final wide = (box.maxWidth - YfSpace.s * (columns - 1)) / columns;
            return Wrap(
              spacing: YfSpace.s,
              runSpacing: YfSpace.s,
              children: [
                for (final (i, w) in words.indexed)
                  Container(
                    width: wide,
                    padding: const EdgeInsets.symmetric(
                      horizontal: YfSpace.m,
                      vertical: YfSpace.s + 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.raised,
                      borderRadius: BorderRadius.circular(YfRadii.chip),
                    ),
                    child: MergeSemantics(
                      child: Row(
                        spacing: YfSpace.s,
                        children: [
                          SizedBox(
                            width: MediaQuery.textScalerOf(context).scale(22),
                            child: Text(
                              '${i + 1}',
                              style: YfType.numberSmall.copyWith(color: p.inkSoft),
                            ),
                          ),
                          Expanded(
                            child: Text(w, style: YfType.strong.copyWith(color: p.ink)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        YfPrimaryButton(
          label: 'I wrote them down',
          icon: Ph.check,
          onTap: () async {
            await ref.run(const BackupSet(written: true));
            ref.invalidate(askProvider(const Ask('backup')));
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
        YfQuietButton(
          label: 'Copy them',
          icon: Ph.copy,
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: words.join(' ')));
            if (context.mounted) showYfToast(context, 'Copied. Paper is safer than a file.');
          },
        ),
      ],
    );
  }
}
