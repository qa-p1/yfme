import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A row with a button at its end. On a narrow phone, or with large letters, the button goes below the words, which
/// would be broken in the middle otherwise.
class ButtonRow extends StatelessWidget {
  const ButtonRow({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    required this.button,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget button;

  /// The least room for all of it, at the usual text size.
  static const _least = 270.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxWidth * 100 / MediaQuery.textScalerOf(context).scale(100);
      if (room >= _least) {
        return YfRow(icon: icon, title: title, detail: detail, trailing: button);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          YfRow(icon: icon, title: title, detail: detail),
          Align(alignment: AlignmentDirectional.centerEnd, child: button),
        ],
      );
    },
  );
}
