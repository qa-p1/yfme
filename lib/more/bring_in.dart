import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/folders.dart';
import '../system/pick.dart';
import '../ui/button_row.dart';
import '../ui/say.dart';
import 'backup.dart';
import 'long_work.dart';

/// Brings in what a person has elsewhere: exported chats, bookmarks, any folder. With their dates.
class BringIn extends ConsumerWidget {
  const BringIn({super.key});

  static final _work = longWorkProvider('bringing');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final work = ref.watch(_work);
    final phone = ref.now((s) => !s.me.computer);
    Widget pick(IconData icon, String title, String? detail, {bool folder = false}) => ButtonRow(
      icon: icon,
      title: title,
      detail: detail,
      button: YfQuietButton(
        label: 'Pick',
        expand: false,
        onTap: work.busy ? null : () => _pick(context, ref, folder: folder),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        YfCard.rows([
          pick(Ph.whatsappLogo, 'WhatsApp', 'A chat you exported'),
          pick(
            Ph.telegramLogo,
            'Telegram',
            phone ? 'Its export, as a zip' : 'Saved Messages export',
            folder: !phone,
          ),
          pick(Ph.bookmarkSimple, 'Browser bookmarks', null),
          pick(Ph.folder, 'Any folder', 'Keeps the dates', folder: true),
        ], gap: YfSpace.cards),
        if (work.busy)
          YfCard(
            progress: work.part ?? 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: YfSpace.m,
              children: [
                Text(
                  work.part == null ? 'Looking at it' : 'Bringing it in, ${sayPart(work.part!)}',
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                YfQuietButton(label: 'Stop', icon: Ph.stop, onTap: ref.read(_work.notifier).stop),
              ],
            ),
          )
        else if (work.problem != null)
          _Note(
            icon: Ph.warning,
            title: 'It could not be brought in',
            text: switch (work.problem!.code) {
              'not_supported' =>
                'yfme does not know this kind of file. Pick a WhatsApp or Telegram export, a file with bookmarks, '
                    'or a folder.',
              _ => work.problem!.text,
            },
          )
        else if (work.result != null)
          _Came(work: work),
        Text(
          'Bringing in the same twice adds nothing twice.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, {required bool folder}) async {
    final folders = ref.read(foldersProvider);
    DropFile? from;
    if (folder) {
      final path = await pickFolder(
        context,
        ref,
        'yfme reads the folder you pick, and changes nothing in it.',
      );
      from = path == null ? null : DropFile(path: path, folder: true);
    } else {
      try {
        from = (await ref.read(pickerProvider).files()).firstOrNull;
      } on Object catch (e) {
        if (context.mounted) showFailure(context, e);
      }
    }
    final path = from?.path;
    if (path == null) return;
    if (!context.mounted) return;
    final work = ref.read(_work.notifier);
    if (await showYfSheet<bool>(context, builder: (_) => _Look(path)) != true) {
      return folders.done(from!);
    }
    await work.start(Bring(path), after: () => folders.done(from!));
  }
}

/// The source as a person calls it.
String sourceText(Object? from) => switch (from) {
  'whatsapp' => 'A WhatsApp chat',
  'telegram' => 'A Telegram export',
  'bookmarks' => 'Bookmarks',
  'yfme' => 'Taken out of yfme before',
  _ => 'A folder',
};

/// What is in it, before anything comes.
class _Look extends ConsumerWidget {
  const _Look(this.path);
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final look = ref.watch(askProvider(Ask('bring_look', {'path': path})));
    // What is packed in a zip is seen only while it comes in.
    final zip = path.toLowerCase().endsWith('.zip');
    final a = look.value;
    final (title, text, can) = a != null
        ? (
            sourceText(a['from']),
            '${sayCount(whole(a['things']), 'thing')} with their dates, from “${folderName(path)}”.'
                '${whole(a['left_out']) > 0 ? ' ${sayCount(whole(a['left_out']), 'line')} cannot be read and stay out.' : ''}',
            whole(a['things']) > 0,
          )
        : look.hasError && !zip
        ? (
            'yfme cannot read this',
            failureOf(look.error!).code == 'not_supported'
                ? 'It knows WhatsApp and Telegram exports, bookmarks from a browser, and folders.'
                : failureOf(look.error!).text,
            false,
          )
        : zip
        ? ('“${folderName(path)}”', 'yfme opens the zip and brings in what is in it.', true)
        : ('Looking at it', 'This takes a moment for a large one.', false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(title, style: YfType.heading.copyWith(color: p.ink)),
        Text(text, style: YfType.body.copyWith(color: p.inkSoft)),
        if (can)
          YfPrimaryButton(
            label: 'Bring it in',
            icon: Ph.downloadSimple,
            onTap: () => Navigator.of(context).pop(true),
          ),
        YfQuietButton(label: 'Not now', onTap: () => Navigator.of(context).pop(false)),
      ],
    );
  }
}

class _Came extends ConsumerWidget {
  const _Came({required this.work});
  final LongWork work;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = work.result!;
    final came = whole(r['came']);
    final there = whole(r['there']);
    final out = whole(r['left_out']);
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          YfRow(
            icon: came == 0 ? Ph.info : Ph.check,
            title: came == 0
                ? 'Nothing new'
                : '${sayCount(came, 'thing')} came${work.stopped ? ', then you stopped it' : ''}',
            detail: [
              sourceText(r['from']),
              if (there > 0) '${sayNumber(there)} were here already',
              if (out > 0) '${sayNumber(out)} could not be read',
            ].join(', '),
          ),
          if (came > 0)
            Row(
              spacing: YfSpace.s,
              children: [
                Expanded(
                  child: YfQuietButton(
                    label: 'Undo',
                    icon: Ph.arrowCounterClockwise,
                    onTap: () async {
                      final n = await ref.run(UndoBring(str(r['batch'])));
                      if (n == null) return;
                      ref.read(BringIn._work.notifier).clear();
                      if (context.mounted) {
                        showYfToast(
                          context,
                          'Taken back. It waits in the Recycle bin for 30 days.',
                        );
                      }
                    },
                  ),
                ),
                Expanded(
                  child: YfQuietButton(label: 'See it', onTap: () => context.go('/chat')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => YfCard(
    child: YfRow(icon: icon, title: title, detail: text),
  );
}
