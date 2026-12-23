import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../ui/thing_body.dart' show codeStyle;
import 'doc.dart';

/// Stands before the words of a line, so that the delete key at their start is noticed: phones say nothing when there is
/// nothing to delete.
const _start = '\u200B';

final webAddress = RegExp(r'https?://[^\s<>"]+[^\s<>".,;:!?)\]]');

/// The words of one line in its field, drawn with what is bold and what leads somewhere.
class LineController extends TextEditingController {
  LineController(this.line) : super(text: '$_start${line.s}');

  Line line;

  String get words => text.startsWith(_start) ? text.substring(1) : text;

  /// Where the cursor is in the words.
  TextRange get at => selection.isValid
      ? TextRange(
          start: (selection.start - 1).clamp(0, words.length),
          end: (selection.end - 1).clamp(0, words.length),
        )
      : TextRange.collapsed(words.length);

  @override
  set value(TextEditingValue v) {
    // Nobody can stand before the hidden letter.
    final s = v.selection;
    super.value = v.text.startsWith(_start) && s.isValid && s.start < 1 && v.text.length > 1
        ? v.copyWith(
            selection: s.copyWith(
              baseOffset: s.baseOffset < 1 ? 1 : s.baseOffset,
              extentOffset: s.extentOffset < 1 ? 1 : s.extentOffset,
            ),
          )
        : v;
  }

  /// Shows [l]. The cursor goes along with the words it stood in, or to [cursor].
  void show(Line l, {int? cursor}) {
    final before = words;
    line = l;
    if (before == l.s && cursor == null) {
      notifyListeners();
      return;
    }
    TextSelection where() {
      if (cursor != null) return TextSelection.collapsed(offset: cursor.clamp(0, l.s.length) + 1);
      if (!selection.isValid) return selection;
      int go(int x) => moved(before, l.s, (x - 1).clamp(0, before.length)) + 1;
      return selection.copyWith(
        baseOffset: go(selection.baseOffset),
        extentOffset: go(selection.extentOffset),
      );
    }

    value = TextEditingValue(text: '$_start${l.s}', selection: where());
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final p = context.yf;
    final links = [
      ...line.links,
      for (final m in webAddress.allMatches(words)) Span(m.start, m.end, m[0]),
    ];
    final composing = withComposing && value.isComposingRangeValid ? value.composing : null;
    // Where the look may change.
    final cuts = <int>{0, words.length};
    for (final s in [...line.bold, ...links]) {
      cuts
        ..add(s.a.clamp(0, words.length))
        ..add(s.b.clamp(0, words.length));
    }
    if (composing != null) {
      cuts
        ..add((composing.start - 1).clamp(0, words.length))
        ..add((composing.end - 1).clamp(0, words.length));
    }
    final all = cuts.toList()..sort();
    return TextSpan(
      style: style,
      children: [
        if (text.startsWith(_start)) const TextSpan(text: _start),
        for (var i = 1; i < all.length; i++)
          TextSpan(
            text: words.substring(all[i - 1], all[i]),
            style: () {
              final a = all[i - 1];
              var s = const TextStyle();
              if (line.bold.any((x) => x.a <= a && a < x.b)) {
                s = (style ?? YfType.body).weight(720);
              }
              final link = links.any((x) => x.a <= a && a < x.b);
              final typing = composing != null && a >= composing.start - 1 && a < composing.end - 1;
              return s.copyWith(
                color: link ? p.accentText : null,
                decoration: link || typing ? TextDecoration.underline : null,
                decorationColor: link ? p.accentText : null,
              );
            }(),
          ),
      ],
    );
  }
}

/// How the words of a line look.
TextStyle lineStyle(BuildContext context, Line l) {
  final p = context.yf;
  final body = YfType.body.copyWith(fontSize: YfType.number.fontSize, height: 1.5, color: p.ink);
  return switch (l.t) {
    'h' => YfType.heading.copyWith(color: p.ink),
    'check' => YfType.body.copyWith(color: l.done ? p.inkSoft : p.ink),
    'quote' => body.copyWith(color: p.inkSoft),
    'code' => codeStyle(context),
    _ => body,
  };
}

typedef LineEdit = void Function(String words, int cursor);

/// A line to write in.
class LineField extends StatelessWidget {
  const LineField({
    super.key,
    required this.controller,
    required this.focus,
    required this.style,
    required this.onEdit,
    required this.onBack,
    this.onStep,
    this.hint,
    this.label,
    this.menu,
  });

  final LineController controller;
  final FocusNode focus;
  final TextStyle style;
  final LineEdit onEdit;

  /// The delete key at the start.
  final VoidCallback onBack;

  /// An arrow key at the first or the last row: to the line above, or below.
  final void Function(bool down)? onStep;
  final String? hint;
  final String? label;

  /// What else can be done with words that are marked.
  final List<ContextMenuButtonItem> Function()? menu;

  void _changed(String text) {
    final c = controller;
    if (!text.startsWith(_start)) {
      final cursor = c.selection.isValid ? c.selection.baseOffset : 0;
      final words = text.replaceAll(_start, '');
      final only = words == c.line.s && cursor <= 0;
      c.value = TextEditingValue(
        text: '$_start$words',
        selection: TextSelection.collapsed(offset: cursor.clamp(0, words.length) + 1),
      );
      if (only) return onBack();
      return onEdit(words, cursor);
    }
    onEdit(c.words, c.at.start);
  }

  KeyEventResult _key(BuildContext context, KeyEvent e) {
    if (e is KeyUpEvent || onStep == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed || keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final down = e.logicalKey == LogicalKeyboardKey.arrowDown;
    if (!down && e.logicalKey != LogicalKeyboardKey.arrowUp) return KeyEventResult.ignored;
    final width = (context.findRenderObject() as RenderBox?)?.size.width ?? 0;
    final painter = TextPainter(
      text: controller.buildTextSpan(context: context, style: style, withComposing: false),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width <= 4 ? double.infinity : width - 3);
    final y = painter.getOffsetForCaret(controller.selection.extent, Rect.zero).dy;
    final row = painter.preferredLineHeight;
    final edge = down ? y + row * 1.5 >= painter.height : y < row * .5;
    painter.dispose();
    if (!edge) return KeyEventResult.ignored;
    onStep!(down);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => _key(context, e),
      child: _hinted(
        context,
        TextField(
          controller: controller,
          focusNode: focus,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          style: style,
          onChanged: _changed,
          contextMenuBuilder: (context, field) => AdaptiveTextSelectionToolbar.buttonItems(
            anchors: field.contextMenuAnchors,
            buttonItems: [
              ...field.contextMenuButtonItems,
              if (!controller.at.isCollapsed) ...?menu?.call(),
            ],
          ),
          decoration: InputDecoration(
            filled: false,
            isCollapsed: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    ),
  );

  /// The mark at the start keeps the field from ever being empty, so its own hint would never show.
  Widget _hinted(BuildContext context, Widget field) => hint == null
      ? field
      : Stack(
          children: [
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => controller.words.isEmpty
                  ? IgnorePointer(
                      child: Text(hint!, style: style.copyWith(color: context.yf.inkSoft)),
                    )
                  : const SizedBox.shrink(),
            ),
            field,
          ],
        );
}
