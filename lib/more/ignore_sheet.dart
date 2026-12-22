import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// The apps whose copies are never taken.
Future<void> showIgnored(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const IgnoreSheet());

class IgnoreSheet extends ConsumerStatefulWidget {
  const IgnoreSheet({super.key});

  @override
  ConsumerState<IgnoreSheet> createState() => _IgnoreSheetState();
}

class _IgnoreSheetState extends ConsumerState<IgnoreSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add(List<String> all) {
    final name = _name.text.trim();
    _name.clear();
    if (name.isEmpty || all.any((a) => a.toLowerCase() == name.toLowerCase())) return;
    ref.run(Setting('clip_ignore', [...all, name]));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    // A list is never the same as the one before, so it is compared as text.
    final all = ref.now((s) => listOf(s.settings['clip_ignore'], str).join('\n')).split('\n')
      ..removeWhere((x) => x.isEmpty);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Ignore some apps', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'What you copy in these programs is not kept and not sent, on any of your devices.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        for (final app in all)
          YfRow(
            icon: Ph.prohibit,
            title: app,
            trailing: YfIconButton(
              icon: Ph.x,
              label: 'Stop ignoring $app',
              onTap: () => ref.run(
                Setting('clip_ignore', [
                  for (final a in all)
                    if (a != app) a,
                ]),
              ),
            ),
          ),
        TextField(
          controller: _name,
          style: YfType.body.copyWith(color: p.ink),
          decoration: InputDecoration(
            hintText: 'Name of a program',
            suffixIcon: YfIconButton(icon: Ph.plus, label: 'Add it', onTap: () => _add(all)),
          ),
          onSubmitted: (_) => _add(all),
        ),
      ],
    );
  }
}
