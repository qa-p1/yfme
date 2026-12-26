import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/outside.dart';
import '../ui/amounts.dart';
import '../ui/explain.dart';
import '../ui/say.dart';

/// Chats of an earlier yfme that lie on this phone.
final foundChatsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(outsideProvider).found(),
  retry: (_, _) => null,
);

/// `Documents/yfme` for `/storage/emulated/0/Documents/yfme`.
String outsideName(String folder) => folder
    .split('/')
    .where((x) => x.isNotEmpty)
    .toList()
    .reversed
    .take(2)
    .toList()
    .reversed
    .join('/');

/// Asks for the right to files, or for the folder, and says before that why. Null when the person did not want to.
Future<OutsidePlace?> askOutside(BuildContext context, WidgetRef ref, {required String why}) async {
  final outside = ref.read(outsideProvider);
  final go = await explain(
    context,
    icon: Ph.folderOpen,
    title: outside.picks ? 'Pick a folder' : 'Android asks first',
    text: outside.picks
        ? why
        : '$why Turn on “Allow access to manage all files” for yfme on the next page.',
  );
  if (!go) return null;
  try {
    final at = await outside.ask();
    if (at == null && !outside.picks && context.mounted) {
      showFailure(context, const AppFailure('no_permission', why: 'files'));
    }
    return at;
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
    return null;
  }
}

/// The copy that stays on the phone when yfme is deleted.
class PhoneCopyCard extends ConsumerStatefulWidget {
  const PhoneCopyCard({super.key, required this.copy, required this.onChanged});

  /// What the core says about it.
  final Map<String, Object?> copy;
  final VoidCallback onChanged;

  @override
  ConsumerState<PhoneCopyCard> createState() => _PhoneCopyCardState();
}

class _PhoneCopyCardState extends ConsumerState<PhoneCopyCard> {
  bool _busy = false;

  Future<void> _turn({required bool on}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      on ? await _on() : await _off();
    } finally {
      if (mounted) setState(() => _busy = false);
      widget.onChanged();
    }
  }

  Future<void> _on() async {
    final outside = ref.read(outsideProvider);
    // After a problem Android asks again even where yfme may write: the folder may belong to an earlier yfme.
    final again = widget.copy['problem'] != null;
    var at = outside.picks ? null : await outside.at();
    if (!mounted) return;
    if (at == null || !at.writes || again && !at.sees) {
      at = await askOutside(
        context,
        ref,
        why: outside.picks
            ? 'An iPhone deletes everything of an app with the app. In a folder you pick in Files, your chat stays. '
                  'Make a new one, like “yfme”, under On My iPhone.'
            : 'yfme writes your chat into the folder Documents, where it stays when you delete the app.',
      );
    }
    if (at == null || !mounted) return;
    final done = await ref.run(
      CopyOn(at.folder, files: at.files, sees: at.sees, beside: !outside.picks),
    );
    if (done == null || !yes(done['other']) || !outside.picks || !mounted) return;
    await outside.forget();
    if (mounted) {
      showYfToast(
        context,
        'Another chat of yours is in that folder. Bring it back, or pick an empty folder.',
      );
    }
  }

  Future<void> _off() async {
    final sure = await explain(
      context,
      icon: Ph.warning,
      title: 'Take the copy away?',
      text: 'Your files move back into yfme. When you delete the app after that, everything on this phone goes with it.',
      go: 'Take it away',
      no: 'Keep it',
    );
    if (!sure || !mounted) return;
    if (await ref.run(const CopyOff()) != null) await ref.read(outsideProvider).forget();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final c = widget.copy;
    final on = yes(c['on']);
    final folder = outsideName(str(c['folder']));
    final problem = c['problem'] as String?;
    final at = momentOr(c['at']);
    final others = [
      for (final f in ref.watch(foundChatsProvider).value ?? const <String>[])
        if (f != c['folder']) f,
    ];
    final detail = !on
        ? 'Off. When you delete yfme, everything on this phone goes with it.'
        : problem != null
        ? 'It does not go on. ${AppFailure(problem).text}'
        : at == null || yes(c['moving'])
        ? 'Your chat goes to “$folder” now. You can use yfme meanwhile.'
        : 'In “$folder”, ${sizeText(whole(c['bytes']))}, last written ${sayAgo(at)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard.rows([
          YfSwitchRow(
            icon: Ph.folderOpen,
            title: 'A copy that stays on this phone',
            detail: detail,
            value: on,
            onChanged: _busy ? null : (v) => _turn(on: v).ignore(),
          ),
          if (on && problem != null)
            YfRow(
              icon: Ph.arrowClockwise,
              title: 'Set it up again',
              detail: 'Nothing in the chat changes',
              onTap: _busy ? null : () => _turn(on: true).ignore(),
            ),
          if (others.isNotEmpty)
            YfRow(
              icon: Ph.clockCounterClockwise,
              title: 'A chat from before is on this phone',
              detail: 'Bring it back into this one',
              onTap: () => context.push('/backup?tab=restore').ignore(),
            ),
        ], gap: 6),
        Text(
          'It stays when you delete yfme, and has no password: whoever can open the files of this phone can read it. '
          'For a phone that is lost, add a computer or make a backup.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }
}
