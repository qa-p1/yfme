import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/no_thing.dart';
import '../ui/say.dart';
import '../ui/thing_picture.dart';
import '../ui/waiting.dart';
import 'draw/board.dart' show askLeave;
import 'edit/film_edit.dart';
import 'edit/pdf_edit.dart';
import 'edit/picture_edit.dart';

/// Changes a video, a sound, a picture or a PDF. The original stays: what comes out is a new thing, or a new version.
class EditPage extends ConsumerStatefulWidget {
  const EditPage({super.key, required this.thing, this.tool});

  final String thing;

  /// The tool that is open first: `trim`, `crop`, `shrink`, `type`, `draw`, `sign`.
  final String? tool;

  @override
  ConsumerState<EditPage> createState() => _EditPageState();
}

class _EditPageState extends ConsumerState<EditPage> {
  /// Which of several files.
  int _index = 0;

  /// The thing as it was when the page began to change it. A sync from another device must not move what is edited.
  Thing? _held;

  static bool _fits(FileRef f) =>
      !f.tree &&
      (f.mime == 'application/pdf' || const ['image/', 'video/', 'audio/'].any(f.mime.startsWith));

  Future<void> _pick(int i, bool changed) async {
    if (i == _index) return;
    if (changed && !await askLeave(context, what: 'picture')) return;
    if (mounted) setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(thingProvider(widget.thing));
    final t = _held ?? read.value;
    if (t == null) {
      return YfPage(
        title: 'Edit',
        children: [
          if (read.hasValue || read.hasError)
            NoThing(
              problem: read.hasError ? failureOf(read.error!).text : null,
              onAgain: () => ref.invalidate(thingProvider(widget.thing)),
              onRemoved: () => context.push('/history').ignore(),
            )
          else
            const Waiting(),
        ],
      );
    }
    final files = t.mains.toList();
    final some = [
      for (final (i, f) in files.indexed)
        if (_fits(f)) i,
    ];
    if (some.isEmpty) {
      return YfPage(
        title: 'Edit',
        children: const [
          YfEmpty(
            icon: Ph.scissors,
            title: 'This cannot be changed here',
            detail: 'Videos, sounds, pictures and PDFs can.',
          ),
        ],
      );
    }
    if (!t.isHere) {
      final coming = ref.now(
        (s) => s.transfers.any((x) => x.thing == t.id && x.state != TransferState.done),
      );
      return YfPage(
        title: 'Edit',
        children: [
          YfEmpty(
            icon: Ph.arrowDown,
            title: coming ? 'It is on its way here' : 'It is on another device',
            detail: 'Editing needs all of it, ${sayBytes(t.size)}.',
            action: coming
                ? null
                : YfPrimaryButton(
                    label: 'Get it',
                    icon: Ph.arrowDown,
                    onTap: () => ref.run(Get(t.id)).ignore(),
                  ),
          ),
        ],
      );
    }
    _held = t;
    final index = some.contains(_index) ? _index : some.first;
    final f = files[index];
    Widget which(bool changed) => _Which(
      thing: t,
      files: [for (final i in some) (i, files[i])],
      at: index,
      onPick: (i) => _pick(i, changed).ignore(),
    );
    final above = some.length < 2 ? null : which;
    final key = ValueKey((t.id, f.root, index));
    final mime = f.mime;
    if (mime == 'application/pdf') {
      return PdfEdit(key: key, thing: t, file: f, index: index, tool: widget.tool, above: above);
    }
    if (mime.startsWith('image/')) {
      return PictureEdit(
        key: key,
        thing: t,
        file: f,
        index: index,
        tool: widget.tool,
        above: above,
      );
    }
    return FilmEdit(key: key, thing: t, file: f, tool: widget.tool, above: above);
  }
}

/// The files of a thing with several, to pick the one that is edited.
class _Which extends StatelessWidget {
  const _Which({required this.thing, required this.files, required this.at, required this.onPick});
  final Thing thing;
  final List<(int, FileRef)> files;
  final int at;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: files.length,
      separatorBuilder: (_, _) => const SizedBox(width: YfSpace.s),
      itemBuilder: (context, n) {
        final (i, f) = files[n];
        return YfPress(
          onTap: () => onPick(i),
          label: '${n + 1} of ${files.length}',
          selected: i == at,
          radius: YfRadii.badge,
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(YfRadii.badge),
              border: Border.all(color: i == at ? context.yf.accent : Colors.transparent, width: 4),
            ),
            child: ThingPicture(
              f.mime.startsWith('image/') ? f : thing.thumb(f),
              kind: thing.kind,
              width: 56,
              height: 56,
              radius: YfRadii.badge,
            ),
          ),
        );
      },
    ),
  );
}
