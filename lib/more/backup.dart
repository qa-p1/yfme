import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/explain.dart';
import '../ui/say.dart';
import '../system/folders.dart';
import '../system/outside.dart';
import 'backup_sheets.dart';
import 'bring_in.dart';
import 'phone_copy.dart';
import 'restore.dart';
import 'take_out.dart';

/// Backup, bring in and take out: everything that keeps a person from depending on yfme.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key, this.tab});

  /// `backup`, `in` (or `bring`), `out`, `restore` for bringing a backup back, or `disk` for the one with a password, which a phone
  /// has on a page of its own.
  final String? tab;

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  late int _tab = switch (widget.tab) {
    'in' || 'bring' => 1,
    'out' => 2,
    _ => 0,
  };

  /// Without a chat there is nothing to back up yet, only something to bring back. Asked once: when it came back there is a
  /// chat, and the page has still to say what came.
  late final bool _restore = widget.tab == 'restore' || !ref.read(coreProvider).now.setUp;

  @override
  Widget build(BuildContext context) {
    if (_restore) return const RestorePage();
    if (widget.tab == 'disk') {
      return const YfPage(title: 'Backup on a disk', children: [_BackupTab(disk: true)]);
    }
    return YfPage(
      title: 'Your stuff',
      children: [
        YfSegmented(
          values: const [0, 1, 2],
          labels: const ['Backup', 'Bring in', 'Take out'],
          value: _tab,
          onChanged: (v) => setState(() => _tab = v),
        ),
        ...switch (_tab) {
          1 => const [BringIn()],
          2 => const [TakeOutCard()],
          _ => const [_BackupTab()],
        },
      ],
    );
  }
}

String folderName(String path) => sayFolder(path);

/// Asks for a folder and says before that why Android wants a right for it. Null when nothing was picked.
Future<String?> pickFolder(BuildContext context, WidgetRef ref, String why) async {
  final folders = ref.read(foldersProvider);
  try {
    if (await folders.asks) {
      if (!context.mounted) return null;
      final go = await explain(
        context,
        icon: Ph.folderOpen,
        title: 'Android asks first',
        text: '$why Turn on “Allow access to manage all files” for yfme on the next page.',
      );
      if (!go) return null;
    }
    return await folders.pick();
  } on Object catch (e) {
    if (!context.mounted) return null;
    if (failureOf(e).code == 'not_supported') {
      showYfToast(context, 'yfme cannot write to that place. Pick a folder on a disk or a card.');
    } else {
      showFailure(context, e);
    }
    return null;
  }
}

/// Counts the copies outside of the app, so that the page says when the last one was.
final _copiedProvider = StreamProvider.autoDispose<CoreEvent>(
  (ref) => ref.watch(coreProvider).events.where((e) => e is CopiedOut),
);

class _BackupTab extends ConsumerWidget {
  const _BackupTab({this.disk = false});

  /// Only the one on a disk.
  final bool disk;

  static const _ask = Ask('backup');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(_copiedProvider, (_, _) => ref.invalidate(askProvider(_ask)));
    final answer = ref.watch(askProvider(_ask));
    final running = ref.now((s) => s.backup);
    // The answer hangs on the disk and not on the things, so it is asked again when a backup ends.
    ref.listen(stateProvider.select((s) => s.value?.backup != null), (was, now) {
      if (was == true && !now) ref.invalidate(askProvider(_ask));
    });
    final a = answer.value;
    if (a == null) {
      return answer.hasError
          ? YfEmpty(
              icon: Ph.warning,
              title: 'It could not be read',
              detail: failureOf(answer.error!).text,
              action: YfQuietButton(
                label: 'Try again',
                expand: false,
                onPage: true,
                onTap: () => ref.invalidate(askProvider(_ask)),
              ),
            )
          : const Padding(
              padding: EdgeInsets.all(YfSpace.xxl),
              child: Center(child: CircularProgressIndicator()),
            );
    }
    final folder = str(a['folder']);
    final words = str(a['words']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        if (!disk && OldDevices.of(ref).isNotEmpty) const OldDevices(),
        if (!disk && ref.watch(outsideProvider).can) ...[
          PhoneCopyCard(
            copy: object(a['copy']),
            onChanged: () => ref.invalidate(askProvider(_ask)),
          ),
          const OtherDevicesCard(),
          YfCard.rows([
            YfRow(
              icon: Ph.clockCounterClockwise,
              title: 'Bring a backup back',
              detail: 'From this phone, or from a disk',
              onTap: () => context.push('/backup?tab=restore').ignore(),
            ),
            YfRow(
              icon: Ph.hardDrive,
              title: 'Backup on a disk',
              detail: folder.isEmpty
                  ? 'One more, with a password. Only if you want it'
                  : '“${folderName(folder)}”, with a password',
              onTap: () => context.push('/backup?tab=disk').ignore(),
            ),
          ], gap: 6),
        ] else ...[
          if (folder.isEmpty) const _First() else _Last(answer: a, running: running),
          if (folder.isNotEmpty)
            YfCard.rows([
              YfSwitchRow(
                icon: Ph.calendarDots,
                title: 'Every night',
                detail: 'When the disk is there',
                value: yes(a['nightly']),
                onChanged: (v) async {
                  await ref.run(BackupSet(nightly: v));
                  ref.invalidate(askProvider(_ask));
                },
              ),
              YfRow(
                icon: Ph.key,
                title: 'Your recovery words',
                detail: words.isEmpty
                    ? 'The ones you wrote down when it was new'
                    : yes(a['written'])
                    ? 'You wrote them down'
                    : 'Write them down once',
                onTap: words.isEmpty ? null : () => showWords(context, words),
              ),
            ], gap: 6),
          Text(
            'Lost every device? The disk and your words bring it all back.',
            style: YfType.caption.copyWith(color: context.yf.inkSoft),
          ),
          if (folder.isNotEmpty && running == null)
            YfQuietButton(
              label: 'Use another disk',
              icon: Ph.hardDrive,
              onPage: true,
              onTap: () => startBackup(context, ref),
            ),
          YfQuietButton(
            label: 'Bring a backup back',
            icon: Ph.clockCounterClockwise,
            onPage: true,
            onTap: () => context.push('/backup?tab=restore'),
          ),
        ],
      ],
    );
  }
}

/// Picks a disk, asks for the password and shows the words when it is a new backup.
Future<void> startBackup(BuildContext context, WidgetRef ref) async {
  final folder = await pickFolder(
    context,
    ref,
    'yfme writes your backup into the folder you pick, also on a disk or a card.',
  );
  if (folder == null || !context.mounted) return;
  final words = await askPassword(context, folder);
  ref.invalidate(askProvider(_BackupTab._ask));
  if (words != null && words.isNotEmpty && context.mounted) await showWords(context, words);
}

class _First extends ConsumerWidget {
  const _First();

  @override
  Widget build(BuildContext context, WidgetRef ref) => YfCard(
    padding: const EdgeInsets.all(YfSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: YfBadge(Ph.floppyDisk, size: 64),
        ),
        Text('No backup yet', style: YfType.heading.copyWith(color: context.yf.ink)),
        Text(
          'Pick a disk, or a folder on one. Everything goes there, locked with a password, and later only what is '
          'new.',
          style: YfType.body.copyWith(color: context.yf.inkSoft),
        ),
        YfPrimaryButton(
          label: 'Pick a disk',
          icon: Ph.hardDrive,
          onTap: () => startBackup(context, ref),
        ),
      ],
    ),
  );
}

/// The last one, the one that runs now, or why there is none.
class _Last extends ConsumerWidget {
  const _Last({required this.answer, required this.running});
  final Map<String, Object?> answer;
  final Steps? running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final name = folderName(str(answer['folder']));
    final there = yes(answer['there']);
    final at = momentOr(answer['at']);
    final problem = answer['problem'] as String?;
    final away = whole(answer['away']);
    final fresh = whole(answer['fresh']);
    final now = running;
    final lines = [
      if (now != null)
        'To “$name”. You can use yfme meanwhile.'
      else if (at != null)
        '${sizeText(whole(answer['bytes']))} on “$name”, locked with your password',
      if (now == null) ...[
        if (!there) 'The disk is not here now. Connect it to back up again.',
        if (problem == 'stopped')
          'The last one was stopped. The one before is whole, and the next goes on from there.'
        else if (problem != null)
          'The last one did not work. ${AppFailure(problem).text}',
        if (away > 0)
          '${sayCount(away, 'file')} ${away == 1 ? 'is' : 'are'} only on your other devices and not in it.',
      ],
    ];
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      progress: now?.part,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.blocks,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: YfBadge(Ph.floppyDisk, size: 64, filled: problem == null || now != null),
          ),
          Text(
            now != null
                ? 'Backing up, ${sayPart(now.part)}'
                : at == null
                ? 'Not backed up yet'
                : 'Backed up ${_when(at)}',
            style: YfType.heading.copyWith(color: p.ink),
          ),
          for (final (i, line) in lines.indexed)
            Text(
              line,
              style: YfType.body.copyWith(
                color: i > 0 && problem != null && now == null ? p.ink : p.inkSoft,
              ),
            ),
          if (now != null)
            YfQuietButton(label: 'Stop', icon: Ph.stop, onTap: () => ref.run(const StopLong()))
          else if (there)
            YfPrimaryButton(
              label: 'Back up now',
              icon: Ph.arrowClockwise,
              trailing: fresh > 0 ? '${sizeText(fresh)} new' : null,
              onTap: () => ref.run(Backup(str(answer['folder']))),
            )
          else
            YfPrimaryButton(
              label: 'Look again',
              icon: Ph.arrowClockwise,
              onTap: () => ref.invalidate(askProvider(_BackupTab._ask)),
            ),
        ],
      ),
    );
  }

  static String _when(DateTime at) {
    final ago = sayAgo(at);
    return daysAgo(at) < 2 ? ago : 'on $ago';
  }
}
