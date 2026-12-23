import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/open_file.dart';
import '../system/save_again.dart';

/// Opens the page a thing came from.
Future<void> openOriginal(BuildContext context, WidgetRef ref, Thing t) async {
  try {
    await ref.read(fileOpenerProvider).link(Uri.parse(t.link!.url));
  } on Object catch (e) {
    if (!context.mounted) return;
    showFailure(context, e is FormatException ? const AppFailure('not_found') : e);
  }
}

/// How the saving of a link stands: on its way, or not possible, with what helps. Nothing when it is saved.
class SaveNotice extends ConsumerWidget {
  const SaveNotice(this.t, {super.key});
  final Thing t;

  static bool on(Thing t) => t.saveState.isNotEmpty && t.saveState != 'done';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final url = t.link?.url ?? '';
    if (t.saveState != 'failed') {
      final move = ref.now((s) => s.transfers.where((x) => x.id == 'save/${t.id}').firstOrNull);
      final part = move == null || move.size == 0 ? null : move.part;
      return YfCard(
        progress: part ?? 0,
        child: YfRow(
          icon: Ph.downloadSimple,
          title: t.saveState == 'wait' ? 'It is saved next' : 'Saving it now',
          detail: part == null
              ? 'You can leave this page. It goes on.'
              : '${(part * 100).round()}% is here. You can leave this page.',
        ),
      );
    }
    final f = AppFailure.saving(t.saveCode);
    return YfCard(
      color: p.warnSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            spacing: YfSpace.m,
            children: [
              Icon(Ph.warning, size: 22, color: p.warn),
              Expanded(
                child: Text(f.text, style: YfType.body.copyWith(color: p.ink)),
              ),
            ],
          ),
          Wrap(
            spacing: YfSpace.s,
            runSpacing: YfSpace.s,
            children: [
              if (f.fix != null)
                YfQuietButton(
                  label: f.fix!,
                  icon: f.code == 'needs_sign_in' ? Ph.signIn : Ph.arrowRight,
                  expand: false,
                  onPage: true,
                  onTap: () => context.push(f.fixRoute!).ignore(),
                ),
              if (url.isNotEmpty)
                YfQuietButton(
                  label: 'Try again',
                  icon: Ph.arrowClockwise,
                  expand: false,
                  onPage: true,
                  onTap: () async {
                    try {
                      await ref.read(saveAgainProvider)(t.id, url);
                    } on Object catch (e) {
                      if (context.mounted) showFailure(context, e);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
