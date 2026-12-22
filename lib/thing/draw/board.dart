import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../system/passing.dart';
import '../../ui/pen.dart';
import '../../ui/pen_canvas.dart';
import '../../ui/wide_page.dart';

export '../../ui/pen.dart';

/// The page of a drawing: its name, the pens and "Keep" above, the sheet below.
class PenBoard extends StatefulWidget {
  const PenBoard({
    super.key,
    required this.sheet,
    required this.title,
    required this.onKeep,
    this.onWords,
    this.words = false,
    this.under,
    this.onMore,
    this.busy = false,
    this.back = true,
  });

  final PenSheet sheet;
  final Widget title;

  /// Null when there is nothing to keep.
  final VoidCallback? onKeep;

  /// Turns what is written on it into text.
  final VoidCallback? onWords;

  /// Shows its button, also while there is nothing to read.
  final bool words;

  /// A picture below the lines.
  final Widget? under;
  final VoidCallback? onMore;
  final bool busy;
  final bool back;

  @override
  State<PenBoard> createState() => _PenBoardState();
}

class _PenBoardState extends State<PenBoard> {
  late bool _colors = widget.sheet.isEmpty && widget.under == null;

  /// The sheet gets its shape with the first line, and stays the same sheet.
  final _canvas = GlobalKey();

  void _pick(PenTool tool) {
    final s = widget.sheet;
    setState(() => _colors = tool != PenTool.eraser && (s.tool != tool || !_colors));
    s.use(tool: tool);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sheet;
    final undo = ListenableBuilder(
      listenable: s,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          YfIconButton(
            icon: Ph.arrowCounterClockwise,
            label: 'Undo',
            onTap: s.canUndo ? s.undo : null,
          ),
          if (s.canRedo) YfIconButton(icon: Ph.arrowClockwise, label: 'Redo', onTap: s.redo),
        ],
      ),
    );
    final pens = [
      undo,
      PenButtons(sheet: s, onPick: _pick),
      if (widget.words)
        YfIconButton(icon: Ph.textAa, label: 'Turn into text', onTap: widget.onWords),
    ];
    final more = widget.onMore == null
        ? null
        : YfIconButton(icon: Ph.dotsThree, label: 'More', onTap: widget.onMore);
    final keep = LoudButton(
      label: 'Keep',
      icon: Ph.check,
      onTap: widget.busy ? null : widget.onKeep,
    );
    return CallbackShortcuts(
      bindings: {
        for (final (ctrl, meta) in const [(true, false), (false, true)]) ...{
          SingleActivator(LogicalKeyboardKey.keyZ, control: ctrl, meta: meta): s.undo,
          SingleActivator(LogicalKeyboardKey.keyZ, control: ctrl, meta: meta, shift: true): s.redo,
          SingleActivator(LogicalKeyboardKey.keyY, control: ctrl, meta: meta): s.redo,
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 620;
                final back = widget.back && Navigator.of(context).canPop()
                    ? YfIconButton(
                        icon: Ph.arrowLeft,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      )
                    : null;
                final title = Expanded(child: widget.title);
                return Padding(
                  padding: wide
                      ? const EdgeInsets.fromLTRB(24, 24, 26, 24)
                      : const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: YfSpace.m,
                    children: [
                      if (wide)
                        Row(spacing: 6, children: [?back, title, ...pens, ?more, keep])
                      else ...[
                        Row(spacing: 6, children: [?back, title, ?more, keep]),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(spacing: 6, children: pens),
                              ),
                            ),
                          ],
                        ),
                      ],
                      Expanded(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(child: _sheet()),
                            if (_colors)
                              Positioned(
                                left: YfSpace.s,
                                right: YfSpace.s,
                                bottom: YfSpace.m,
                                child: Center(child: PenColors(sheet: s)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheet() {
    final canvas = PenCanvas(
      key: _canvas,
      sheet: widget.sheet,
      under: widget.under,
      dots: widget.under == null,
      onStart: () {
        if (_colors) setState(() => _colors = false);
      },
    );
    // A drawing keeps its own shape, on whatever screen it is opened.
    return ListenableBuilder(
      listenable: widget.sheet,
      builder: (_, child) => widget.sheet.shape == null
          ? child!
          : Center(
              child: AspectRatio(aspectRatio: widget.sheet.shape!, child: child),
            ),
      child: canvas,
    );
  }
}

/// Drawing something into a note. Gives the sheet, or null when it is left without "Keep".
class DrawInNote extends StatefulWidget {
  const DrawInNote(this.sheet, {super.key});
  final PenSheet sheet;

  @override
  State<DrawInNote> createState() => _DrawInNoteState();
}

class _DrawInNoteState extends State<DrawInNote> {
  bool _sure = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sheet,
    builder: (context, _) => PopScope(
      canPop: _sure || !widget.sheet.canUndo,
      onPopInvokedWithResult: (gone, _) async {
        if (gone || !await askLeave(context) || !context.mounted) return;
        setState(() => _sure = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.of(context).pop();
        });
      },
      child: PenBoard(
        sheet: widget.sheet,
        title: Text(
          'Drawing',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: YfType.title.copyWith(color: context.yf.ink),
        ),
        onKeep: widget.sheet.isEmpty
            ? null
            : () {
                setState(() => _sure = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) Navigator.of(context).pop(widget.sheet);
                });
              },
      ),
    ),
  );
}

/// Asks once before changes are thrown away. True to go.
Future<bool> askLeave(BuildContext context, {String what = 'drawing'}) async =>
    await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Text('Leave without keeping it?', style: YfType.heading.copyWith(color: context.yf.ink)),
          Text(
            'What you changed in this $what is gone then.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          YfPrimaryButton(label: 'Stay here', onTap: () => Navigator.of(context).pop(false)),
          YfQuietButton(
            label: 'Leave it',
            danger: true,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

/// Makes the picture of a sheet. Tests put their own in its place, because drawing one takes real time.
final sheetPictureProvider = Provider<Future<List<int>> Function(PenSheet)>((_) => penPicture);

/// The same without paper, to lie over a video or a picture.
final overPictureProvider = Provider<Future<List<int>> Function(PenSheet)>(
  (_) =>
      (s) => penPicture(s, paper: false),
);

/// What lies beside the picture of a drawing, so that its lines can be changed later.
List<int> sheetBytes(PenSheet s) => utf8.encode(jsonEncode(s.toJson()));

/// Reads that file again.
Future<PenSheet> readSheet(CoreApi core, Passing passing, Map<String, Object?> file) async {
  final f = FileRef.fromJson(file);
  final bytes = await passing.read(core.file(f.root, f.name));
  try {
    return PenSheet.of(object(jsonDecode(utf8.decode(bytes))));
  } on FormatException {
    throw const AppFailure('damaged');
  }
}
