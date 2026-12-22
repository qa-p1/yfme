import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../ui/amounts.dart';
import '../../ui/say.dart';
import '../../ui/wide_page.dart';
import '../draw/board.dart' show askLeave;

/// What can be done, as chips below the picture.
enum EditTool {
  trim('Trim', Ph.scissors),
  crop('Crop', Ph.crop),
  shrink('Shrink', Ph.arrowsIn),
  type('Change type', Ph.arrowsClockwise),
  blur('Blur', Ph.drop),
  draw('Draw', Ph.scribbleLoop),
  sign('Sign', Ph.signature),
  pages('Pages', Ph.files),
  join('Add pages', Ph.filePlus),
  pictures('To pictures', Ph.images);

  const EditTool(this.label, this.icon);
  final String label;
  final IconData icon;

  static EditTool? of(String? name, List<EditTool> some) =>
      some.where((t) => t.name == name).firstOrNull;
}

/// Something that is being made. [part] is null while nobody knows how far it is.
@immutable
class Making {
  const Making({this.part, this.stop});
  final double? part;
  final VoidCallback? stop;
}

/// The page that all editors share: the picture above, the tools and what belongs to them below. Leaving with changes
/// asks once.
class EditFrame extends StatefulWidget {
  const EditFrame({
    super.key,
    required this.stage,
    required this.tools,
    required this.tool,
    required this.onTool,
    required this.panel,
    required this.changed,
    required this.onSave,
    this.onUndo,
    this.making,
    this.above,
  });

  final Widget stage;

  /// Between the picture and the tools: which of several files is meant.
  final Widget? above;
  final List<EditTool> tools;
  final EditTool tool;
  final ValueChanged<EditTool> onTool;
  final Widget panel;
  final bool changed;
  final VoidCallback onSave;

  /// Null when there is nothing to undo.
  final VoidCallback? onUndo;
  final Making? making;

  @override
  State<EditFrame> createState() => _EditFrameState();
}

class _EditFrameState extends State<EditFrame> {
  bool _sure = false;

  Future<void> _leave() async {
    if (!await askLeave(context, what: 'edit') || !mounted) return;
    widget.making?.stop?.call();
    setState(() => _sure = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final busy = w.making != null;
    final bar = YfTopBar(
      title: 'Edit',
      actions: [
        if (w.onUndo != null && !busy)
          YfIconButton(icon: Ph.arrowCounterClockwise, label: 'Undo', onTap: w.onUndo),
        LoudButton(label: 'Save', icon: Ph.check, onTap: w.changed && !busy ? w.onSave : null),
      ],
    );
    final below = busy
        ? [MakingCard(w.making!)]
        : [
            ?w.above,
            YfChips<EditTool>(
              choices: [for (final t in w.tools) YfChoice(t, t.label, icon: t.icon)],
              value: w.tool,
              onChanged: w.onTool,
            ),
            YfCard(child: w.panel),
          ];
    return PopScope(
      canPop: _sure || !w.changed && !busy,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) _leave().ignore();
      },
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 860
            ? YfPage(
                children: [
                  bar,
                  SizedBox(
                    height: (box.maxHeight * .55).clamp(260, 380),
                    child: IgnorePointer(ignoring: busy, child: w.stage),
                  ),
                  ...below,
                ],
              )
            : Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 26, 24),
                    child: Column(
                      spacing: YfSpace.blocks,
                      children: [
                        bar,
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: YfSpace.xl,
                            children: [
                              Expanded(
                                child: IgnorePointer(ignoring: busy, child: w.stage),
                              ),
                              SizedBox(
                                width: 360,
                                child: SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    spacing: YfSpace.blocks,
                                    children: below,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The picture in its round frame. [over] lies exactly on it, for tools that need all of it: with [shape], width by
/// height, it is shown whole, and otherwise it fills the frame.
class EditStage extends StatelessWidget {
  const EditStage({super.key, required this.child, this.shape, this.over, this.extra = const []});
  final Widget child;
  final double? shape;
  final Widget? over;

  /// Lies on the frame and not on the picture.
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final all = Stack(fit: StackFit.expand, children: [child, ?over]);
    return ClipRRect(
      borderRadius: BorderRadius.circular(YfRadii.picture),
      child: ColoredBox(
        color: context.yf.surface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (shape == null)
              all
            else
              // Handles at its edge need a little room.
              Padding(
                padding: over == null ? EdgeInsets.zero : const EdgeInsets.all(YfSpace.l),
                child: Center(
                  child: AspectRatio(aspectRatio: shape!, child: all),
                ),
              ),
            const PositionedDirectional(
              start: YfSpace.m,
              top: YfSpace.m,
              child: IgnorePointer(
                child: YfPill(
                  'Your original is kept',
                  icon: Ph.clockCounterClockwise,
                  onPicture: true,
                ),
              ),
            ),
            ...extra,
          ],
        ),
      ),
    );
  }
}

/// Keeps the page still while something on the picture is moved. What is inside must listen to the pointer itself.
class HoldsPage extends StatelessWidget {
  const HoldsPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    behavior: HitTestBehavior.opaque,
    gestures: {
      EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
        EagerGestureRecognizer.new,
        (_) {},
      ),
    },
    child: child,
  );
}

/// How far it is, and a way to stop it.
class MakingCard extends StatelessWidget {
  const MakingCard(this.making, {super.key});
  final Making making;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final part = making.part;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              part == null ? 'Working on it' : 'Working on it, ${sayPart(part.clamp(0, .99))}',
              style: YfType.strong.copyWith(color: p.ink),
            ),
          ),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(YfRadii.pill),
              child: LinearProgressIndicator(
                value: part ?? (context.yfCalm ? 0 : null),
                minHeight: YfSpace.s,
                color: p.accent,
                backgroundColor: p.line,
              ),
            ),
          ),
          if (making.stop != null)
            YfQuietButton(label: 'Stop', icon: Ph.x, danger: true, onTap: making.stop),
        ],
      ),
    );
  }
}

/// Words in a panel.
class PanelText extends StatelessWidget {
  const PanelText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: YfType.body.copyWith(color: context.yf.inkSoft));
}

/// A row in a panel that stands for one of several choices.
class PickRow extends StatelessWidget {
  const PickRow({
    super.key,
    required this.icon,
    required this.title,
    required this.on,
    required this.onTap,
    this.detail,
  });
  final IconData icon;
  final String title;
  final String? detail;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    child: YfRow(
      icon: icon,
      title: title,
      detail: detail,
      onTap: onTap,
      trailing: on ? Icon(PhBold.check, size: 18, color: context.yf.accentText) : const SizedBox(),
    ),
  );
}

/// Something an editor made: its file, and how large it was and is.
typedef Made = ({String path, String name, int before, int size});

/// Shows the sizes and asks where it goes. [inPlace] offers to take the place of the old one. True when it is kept.
Future<bool> keepMade(
  BuildContext context,
  WidgetRef ref,
  Thing t,
  Made made, {
  required bool inPlace,
}) async {
  final version = await showYfSheet<bool>(context, builder: (_) => _KeepSheet(made, inPlace));
  if (version == null || !context.mounted) return false;
  final got = await ref.run(KeepEdit(t.id, made.path, made.name, version: version));
  if (got == null || !context.mounted) return false;
  // What was read and heard belongs to the old file. The core does it again for the new one.
  if (version) await readAgain(ref.read(coreProvider), t.id);
  if (!context.mounted) return true;
  sayKept(context, str(got['value']), version ? 'The new version is in its place' : null);
  return true;
}

/// Words, their places and what was said were found in a file that is another one now.
Future<void> readAgain(CoreApi core, String thing) async {
  try {
    await core.run(
      SetFields(thing, const {
        'job/words': null,
        'job/speech': null,
        'job/picture': null,
        'boxes': null,
      }),
    );
  } on AppFailure {
    // The new version is kept all the same.
  }
}

/// Says that something new is in the chat, with a way to it.
void sayKept(BuildContext context, String id, [String? text]) {
  final router = GoRouter.of(context);
  showYfToast(
    context,
    text ?? 'It is in your chat',
    action: text == null && id.isNotEmpty ? 'Open' : null,
    onAction: text == null && id.isNotEmpty ? () => router.push('/thing/$id').ignore() : null,
  );
}

class _KeepSheet extends StatelessWidget {
  const _KeepSheet(this.made, this.inPlace);
  final Made made;
  final bool inPlace;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: YfSpace.m,
    children: [
      Text('It is ready', style: YfType.heading.copyWith(color: context.yf.ink)),
      PanelText(
        made.before > 0
            ? 'It was ${sizeText(made.before)} and is ${sizeText(made.size)} now.'
            : 'It is ${sizeText(made.size)}.',
      ),
      YfPrimaryButton(
        label: 'Keep it as a new one',
        icon: Ph.plus,
        onTap: () => Navigator.of(context).pop(false),
      ),
      if (inPlace) ...[
        YfQuietButton(
          label: 'Put it in place of the old one',
          icon: Ph.clockCounterClockwise,
          onTap: () => Navigator.of(context).pop(true),
        ),
        const PanelText('The old one stays under Older versions.'),
      ],
    ],
  );
}

/// `Report.pdf` with the ending of [path], which a tool made.
String nameLike(String name, String path) {
  final ending = path.split('.').last;
  final bare = name.replaceFirst(RegExp(r'\.[^.\s]{1,5}$'), '');
  return '${bare.isEmpty ? 'Edited' : bare}.$ending';
}
