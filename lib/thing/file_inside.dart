import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/open_file.dart';
import '../ui/kind.dart';
import '../ui/say.dart';

/// Where a thing's file lies on this device. Throws `not_found` when it is not all here.
Future<String> pathOf(CoreApi core, Thing t) async {
  final copy = await core.ask(Ask('copy', {'thing': t.id}));
  final file = listOf(copy['files'], str).firstOrNull ?? str(copy['picture']);
  if (file.isEmpty) throw const AppFailure('not_found');
  return file;
}

/// Opens it in the app the system has for it. What is not here yet opens from yfme's own address, which brings it in as it
/// is read.
Future<void> openThingFile(BuildContext context, WidgetRef ref, Thing t) async {
  final core = ref.read(coreProvider);
  final opener = ref.read(fileOpenerProvider);
  try {
    t.isHere
        ? await opener.open(await pathOf(core, t))
        : await opener.link(core.file(t.main!.root, t.main!.name));
  } on Object catch (e) {
    if (context.mounted) showFailure(context, e);
  }
}

/// "Inside", or the folder in it that is open, with the way up.
class InsideTitle extends StatelessWidget {
  const InsideTitle(this.at, {super.key, this.onUp});
  final String at;
  final VoidCallback? onUp;

  @override
  Widget build(BuildContext context) => onUp == null
      ? const YfSection('Inside')
      : Row(
          spacing: YfSpace.s,
          children: [
            YfIconButton(icon: Ph.arrowUp, label: 'Up', onTap: onUp),
            Expanded(
              child: Text(
                at.split('/').join(' / '),
                style: YfType.title.copyWith(color: context.yf.ink),
              ),
            ),
          ],
        );
}

/// A file or a folder inside a folder, as the core's answer to `folder` has it.
class InsideRow extends ConsumerWidget {
  const InsideRow(this.t, this.e, {super.key, required this.transfers, required this.onEnter});

  final Thing t;
  final Map<String, Object?> e;
  final List<Transfer> transfers;
  final ValueChanged<String> onEnter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final name = str(e['name']);
    final size = sayBytes(whole(e['size']));
    if (e['path'] == null) {
      return YfRow(
        icon: Ph.folder,
        title: name,
        detail: '${sayCount(whole(e['files']), 'file')}, $size',
        onTap: () => onEnter(name),
      );
    }
    final at = str(e['path']);
    final here = real(e['here']) >= 1;
    final core = ref.watch(coreProvider);
    final coming = transfers
        .where((x) => x.id == '${t.id}/$at' || x.title == name)
        .where((x) => x.state != TransferState.done && (x.to == null || x.to == core.now.me.id))
        .firstOrNull;

    Future<void> open() async {
      final opener = ref.read(fileOpenerProvider);
      try {
        if (here) {
          // With the whole folder here the file lies in it by its own name.
          final folder = t.isHere ? await pathOf(core, t) : '';
          final file = path.joinAll([folder, ...at.split('/')]);
          if (folder.isNotEmpty && File(file).existsSync()) return await opener.open(file);
        }
        await opener.link(core.file(str(e['root']), name));
      } on Object catch (x) {
        if (context.mounted) showFailure(context, x);
      }
    }

    return YfRow(
      icon: iconOfName(name),
      title: name,
      detail: here ? 'On ${sayHere(core.now.me)}' : size,
      onTap: () => open().ignore(),
      trailing: here
          ? Icon(PhFill.checkCircle, size: 22, color: p.accent, semanticLabel: 'Here')
          : coming != null
          ? YfPill(sayPart(coming.part), accent: true)
          : YfPress(
              onTap: () => ref.run(Get(t.id, path: at)).ignore(),
              radius: YfRadii.quiet,
              color: p.raised,
              label: 'Get $name',
              child: ExcludeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minHeight: YfSize.quiet),
                  padding: const EdgeInsets.symmetric(horizontal: YfSpace.l),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: YfSpace.s,
                    children: [
                      Icon(Ph.arrowDown, size: 18, color: p.ink),
                      Text('Get', style: YfType.strong.copyWith(color: p.ink)),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// The icon for a file by what its name ends in.
IconData iconOfName(String name) => switch (path.extension(name).toLowerCase()) {
  '.mov' || '.mp4' || '.mkv' || '.webm' || '.avi' || '.m4v' => Ph.filmStrip,
  '.wav' || '.mp3' || '.m4a' || '.flac' || '.ogg' || '.opus' || '.aac' => Ph.musicNotes,
  '.png' || '.jpg' || '.jpeg' || '.webp' || '.gif' || '.heic' || '.svg' || '.tif' => Ph.image,
  '.pdf' => Ph.filePdf,
  '.txt' || '.md' || '.doc' || '.docx' || '.odt' || '.rtf' => Ph.fileText,
  '.zip' || '.7z' || '.rar' || '.gz' || '.tar' => Ph.fileZip,
  _ => Ph.file,
};
