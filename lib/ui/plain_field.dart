import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A line to write on, inside a sheet.
class PlainField extends StatelessWidget {
  const PlainField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.keyboard,
    this.autofocus = false,
    this.lines = 1,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final TextInputType? keyboard;
  final bool autofocus;

  /// How many are seen at most. Above one, Enter begins a new line.
  final int lines;
  final VoidCallback? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    minLines: lines > 1 ? 2 : null,
    maxLines: lines,
    keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
    textInputAction: lines > 1
        ? TextInputAction.newline
        : onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    textCapitalization: keyboard == null ? TextCapitalization.sentences : TextCapitalization.none,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    onChanged: onChanged,
    style: YfType.body.copyWith(color: context.yf.ink),
    decoration: InputDecoration(labelText: label, errorText: error),
  );
}
