import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Says in one sentence what a permission is for, before the system asks. True when the person goes on.
Future<bool> explain(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String text,
  String go = 'Go on',
  String no = 'Not now',
}) async =>
    await showYfSheet<bool>(
      context,
      builder: (context) {
        final p = context.yf;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: YfSpace.m,
          children: [
            Align(alignment: AlignmentDirectional.centerStart, child: YfBadge(icon, size: 56)),
            Text(title, style: YfType.heading.copyWith(color: p.ink)),
            Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
            YfPrimaryButton(label: go, onTap: () => Navigator.of(context).pop(true)),
            YfQuietButton(label: no, onTap: () => Navigator.of(context).pop(false)),
          ],
        );
      },
    ) ??
    false;
