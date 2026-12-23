import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/pictures.dart';
import 'copy_row.dart';

/// All of one copy, and what can be done with it.
Future<void> showCopy(BuildContext context, String id) =>
    showYfSheet<void>(context, builder: (_) => CopySheet(id: id));

class CopySheet extends ConsumerStatefulWidget {
  const CopySheet({super.key, required this.id});
  final String id;

  @override
  ConsumerState<CopySheet> createState() => _CopySheetState();
}

class _CopySheetState extends ConsumerState<CopySheet> {
  TextEditingController? _note;

  @override
  void dispose() {
    _note?.dispose();
    super.dispose();
  }

  /// From now on it is a thing of the chat, and does not go by itself.
  Future<void> _keep(Thing t) async {
    final kind = switch (t.text('clip')) {
      'picture' => 'photo',
      'files' => t.mains.any((f) => f.tree) ? 'folder' : 'file',
      'link' => 'link',
      'code' => 'code',
      _ => 'text',
    };
    final done = await ref.run(SetFields(t.id, {'kind': kind, 'until': null}));
    if (done == null || !mounted) return;
    final router = GoRouter.maybeOf(context);
    showYfToast(
      context,
      'It is in your chat now',
      action: 'Open',
      onAction: () => router?.push('/thing/${t.id}'),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final answer = ref.watch(thingProvider(widget.id));
    final t = answer.value;
    if (t == null) {
      return Padding(
        padding: const EdgeInsets.all(YfSpace.xl),
        child: answer.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Text('It is gone already.', style: YfType.body.copyWith(color: p.ink)),
      );
    }
    final note = _note ??= TextEditingController(text: t.note);
    final picture = t.text('clip') == 'picture' && t.main != null
        ? Pictures.of(context)(t.main!)
        : null;
    final text = t.words.trim();
    final styled = t.f['html'] != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        if (picture != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(YfRadii.card),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: Image(
                image: picture,
                fit: BoxFit.cover,
                width: double.infinity,
                semanticLabel: 'What was copied',
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          )
        else if (text.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: SelectableText(text, style: YfType.title.copyWith(color: p.ink)),
            ),
          )
        else
          for (final f in t.mains.take(12))
            Text(f.name, style: YfType.strong.copyWith(color: p.ink)),
        TextField(
          controller: note,
          style: YfType.body.copyWith(color: p.ink),
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What is it for?'),
          onSubmitted: (v) => _say(t, v),
          onTapOutside: (_) {
            _say(t, note.text);
            FocusManager.instance.primaryFocus?.unfocus();
          },
        ),
        YfPrimaryButton(label: 'Copy', icon: Ph.copy, onTap: () => copyAgain(context, ref, t.id)),
        if (styled)
          YfQuietButton(
            label: 'Copy without styling',
            icon: Ph.textT,
            onTap: () => copyAgain(context, ref, t.id, plain: true),
          ),
        YfQuietButton(label: 'Keep it in the chat', icon: Ph.chatCircle, onTap: () => _keep(t)),
        YfQuietButton(
          label: 'Remove',
          icon: Ph.trash,
          danger: true,
          onTap: () async {
            final done = await ref.run(Remove([t.id]));
            if (done != null && context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }

  void _say(Thing t, String v) {
    final note = v.trim();
    if (note != t.note) ref.run(SetField(t.id, 'note', note.isEmpty ? null : note));
  }
}
