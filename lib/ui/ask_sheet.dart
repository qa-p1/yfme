import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// What asks for a few things in a sheet: a title, a line about it, and below what there is to write or to choose.
class AskSheet extends StatelessWidget {
  const AskSheet({super.key, required this.title, this.text, required this.children});
  final String title;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(title, style: YfType.heading.copyWith(color: p.ink)),
        if (text != null) Text(text!, style: YfType.body.copyWith(color: p.inkSoft)),
        ...children,
      ],
    );
  }
}
