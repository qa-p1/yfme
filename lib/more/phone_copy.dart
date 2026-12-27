import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/outside.dart';
import '../ui/amounts.dart';
import '../ui/button_row.dart';
import '../ui/explain.dart';
import '../ui/kind.dart';
import '../ui/say.dart';

/// Chats of an earlier yfme that lie on this phone.
final foundChatsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(outsideProvider).found(),
  retry: (_, _) => null,
);

/// `Documents/yfme` for `/storage/emulated/0/Documents/yfme`. An iPhone has names of its own for the places in Files.
String outsideName(String folder) {
  final all = folder
      .replaceFirst(RegExp('^.*/File Provider Storage(?=/|\$)'), 'On My iPhone')
      .replaceFirst(RegExp('^.*/com~apple~CloudDocs(?=/|\$)'), 'iCloud Drive')
      .split('/')
      .where((x) => x.isNotEmpty)
      .toList();
  return all.skip(all.length > 2 ? all.length - 2 : 0).join('/');
}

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

/// A phone's backup: the chat in a folder of the phone, where it stays when yfme is deleted.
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

  /// The person asked for it just now.
  bool _saving = false;

  @override
  void didUpdateWidget(PhoneCopyCard old) {
    super.didUpdateWidget(old);
    if (_saving && (widget.copy['at'] != old.copy['at'] || widget.copy['problem'] != null)) {
      _saving = false;
    }
  }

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
      CopyOn(
        at.folder,
        files: at.files,
        sees: at.sees,
        beside: !outside.picks,
        inside: outside.picks,
      ),
    );
    if (done == null || !yes(done['other']) || !outside.picks || !mounted) return;
    final bring = await explain(
      context,
      icon: Ph.clockCounterClockwise,
      title: 'Your chat from before is in there',
      text: 'Bring it back, and the two are one. After that yfme saves into this folder again.',
      go: 'Bring it back',
      no: 'Not now',
    );
    if (bring && mounted) context.push('/backup?tab=restore').ignore();
  }

  Future<void> _off() async {
    final sure = await explain(
      context,
      icon: Ph.warning,
      title: 'Take the backup away?',
      text: ref.read(outsideProvider).picks
          ? 'It is deleted from the folder. When you delete the app after that, everything on this phone goes with it.'
          : 'Your files move back into yfme. When you delete the app after that, everything on this phone goes with it.',
      go: 'Take it away',
      no: 'Keep it',
    );
    if (!sure || !mounted) return;
    if (await ref.run(const CopyOff()) != null) await ref.read(outsideProvider).forget();
  }

  Future<void> _now() async {
    setState(() => _saving = true);
    if (await ref.run(const CopyNow(again: true)) == null && mounted) {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final c = widget.copy;
    final on = yes(c['on']);
    final folder = outsideName(str(c['folder']));
    final problem = c['problem'] as String?;
    final at = momentOr(c['at']);
    final saving = _saving || at == null || yes(c['moving']);
    final others = [
      for (final f in ref.watch(foundChatsProvider).value ?? const <String>[])
        if (!str(c['folder']).startsWith(f)) f,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard.rows([
          YfSwitchRow(
            icon: Ph.floppyDisk,
            title: 'Backup on this phone',
            detail: !on
                ? 'Off. When you delete yfme, everything on this phone goes with it.'
                : problem != null
                ? 'It does not go on. ${AppFailure(problem).text}'
                : 'On, after every change, in “$folder”',
            value: on,
            onChanged: _busy ? null : (v) => _turn(on: v).ignore(),
          ),
          if (on && problem != null)
            YfRow(
              icon: Ph.arrowClockwise,
              title: 'Set it up again',
              detail: 'Nothing in the chat changes',
              onTap: _busy ? null : () => _turn(on: true).ignore(),
            )
          else if (on)
            ButtonRow(
              icon: saving ? Ph.arrowClockwise : Ph.check,
              title: saving
                  ? 'Saving'
                  : 'Saved ${sayAgo(at)}${daysAgo(at) == 0 ? ', ${sayTime(at)}' : ''}',
              detail: at == null
                  ? 'Your chat goes there now. You can use yfme meanwhile.'
                  : '${sayCount(whole(c['things']), 'thing')}, ${sizeText(whole(c['bytes']))}',
              button: YfQuietButton(
                label: 'Back up',
                expand: false,
                onTap: saving ? null : () => _now().ignore(),
              ),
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
          'It stays when you delete yfme. Install yfme again and bring it back: the phone is the same as before, with its '
          'name, and your other devices know it. It has no password, so whoever can open the files of this phone can read it.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }
}

/// The other devices keep the chat too. For a phone that is lost, this is the backup.
class OtherDevicesCard extends ConsumerWidget {
  const OtherDevicesCard({super.key});

  static String _says(Device d) => d.waiting > 0
      ? 'Gets ${sayCount(d.waiting, 'change')} when ${d.connected ? 'it is ready' : 'it wakes'}'
      : switch (d.keep.mode) {
          KeepMode.all => 'Has everything, big files too',
          KeepMode.small => 'Has your chat, and files up to ${sizeText(d.keep.upTo)}',
          KeepMode.recent => 'Has your chat, and the files of the last 30 days',
        };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.now((s) => s.devices);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        const YfSection('If the phone gets lost'),
        YfCard.rows([
          for (final d in all)
            YfRow(
              icon: iconOfDevice(d.kind, home: d.home),
              title: d.name,
              detail: _says(d),
              onTap: () => context.push('/devices/${d.id}').ignore(),
            ),
          if (!all.any((d) => d.computer))
            YfRow(
              icon: Ph.plus,
              title: 'Add a computer',
              detail: 'It keeps everything too, by itself and for free',
              onTap: () => context.push('/pair').ignore(),
            ),
        ], gap: 6),
      ],
    );
  }
}
