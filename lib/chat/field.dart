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
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final TextInputType? keyboard;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: keyboard,
    textInputAction: onSubmitted == null ? TextInputAction.next : TextInputAction.done,
    textCapitalization: keyboard == null ? TextCapitalization.sentences : TextCapitalization.none,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    style: YfType.body.copyWith(color: context.yf.ink),
    decoration: InputDecoration(labelText: label, errorText: error),
  );
}
