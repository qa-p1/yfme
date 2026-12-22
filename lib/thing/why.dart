import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/collection_look.dart';
import '../ui/fit_pill.dart';
import '../ui/say.dart';

/// Why this was kept: the note, the collections and the reminder. A tap writes the note.
class WhyCard extends ConsumerWidget {
  const WhyCard(this.t, {super.key});
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = t.collections.isEmpty
        ? const <Map<String, Object?>>[]
        : listOf(ref.watch(askProvider(const Ask('collections'))).value?['collections'], object);
    final r = t.remind;
    final when = r == null || t.yes('remind_done') && r.every == null
        ? null
        : r.at != null
        ? sayWhen(r.at!)
        : r.place?.name;
    final pills = [
      for (final c in all)
        if (t.collections.contains(c['id']))
          FitPill(str(c['name']), icon: collectionIcon(str(c['icon'])), accent: true),
      if (when != null && when.isNotEmpty) FitPill(when, icon: Ph.bell, accent: true),
    ];
    final note = t.note.trim();
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.blocks),
      onTap: () => writeNote(context, ref, t).ignore(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text(
            note.isEmpty ? 'Write why you kept it' : note,
            style: YfType.body.copyWith(color: note.isEmpty ? p.inkSoft : p.ink),
          ),
          if (pills.isNotEmpty) Wrap(spacing: 6, runSpacing: 6, children: pills),
        ],
      ),
    );
  }
}

/// The note of a thing, in a sheet. It is saved when the sheet closes, however it closes.
Future<void> writeNote(BuildContext context, WidgetRef ref, Thing t) async {
  final text = TextEditingController(text: t.note);
  await showYfSheet<void>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Why you kept it', style: YfType.heading.copyWith(color: context.yf.ink)),
        TextField(
          controller: text,
          autofocus: true,
          minLines: 2,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          style: YfType.body.copyWith(color: context.yf.ink),
          decoration: const InputDecoration(hintText: 'For Sunday. Buy basil.'),
        ),
        YfPrimaryButton(
          label: 'Keep the note',
          icon: Ph.check,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
  final now = text.text.trim();
  // The sheet still slides away with its field.
  Future<void>.delayed(const Duration(seconds: 1), text.dispose).ignore();
  if (context.mounted && now != t.note.trim()) {
    await ref.run(SetField(t.id, 'note', now.isEmpty ? null : now));
  }
}
