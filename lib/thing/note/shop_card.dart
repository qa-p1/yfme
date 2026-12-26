import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/paste.dart';
import '../../ui/bar_code.dart';
import '../../ui/qr_card.dart';
import '../../ui/tool_tiles.dart';
import 'plain.dart';

/// The card of a shop: its code, large enough for the till.
class ShopCardOf extends ConsumerWidget {
  const ShopCardOf(this.t, {super.key});
  final Thing t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final code = t.words.trim();
    final bars = barsOf(code);
    final qr = t.text('card') == 'qr' || bars == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        SavedField(
          t,
          'title',
          value: t.title,
          style: YfType.display.copyWith(color: p.ink),
          hint: 'Which shop',
        ),
        if (qr)
          QrCard(data: code, height: 340, label: 'Code of ${t.name} for the till')
        else
          BarCard(code: code, bars: bars, label: 'Bars of ${t.name} for the till'),
        Text(
          'Hold it to the scanner at the till, with the screen bright.',
          textAlign: TextAlign.center,
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        ToolTiles([
          if (bars != null)
            Tool(
              qr ? Ph.barcode : Ph.qrCode,
              qr ? 'Show bars' : 'Show a square',
              () => ref.run(SetField(t.id, 'card', qr ? 'bars' : 'qr')).ignore(),
            ),
          Tool(Ph.copy, 'Copy the number', () async {
            await ref.read(pasteProvider).put({'text': code});
            if (context.mounted) showYfToast(context, 'Copied');
          }),
          Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${t.id}').ignore()),
        ]),
      ],
    );
  }
}
