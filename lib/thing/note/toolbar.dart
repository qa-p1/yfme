import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'doc.dart';

/// What can be put into a note. While a line is written there is a second row: what this line is.
class NoteToolbar extends StatelessWidget {
  const NoteToolbar({
    super.key,
    required this.line,
    required this.bold,
    required this.busy,
    required this.openLink,
    required this.onBold,
    required this.onMake,
    required this.onTable,
    required this.onDraw,
    required this.onPicture,
    required this.onFile,
    required this.onLink,
  });

  /// The line that is written in. Null shows only what can be put in.
  final Line? line;
  final bool bold;

  /// A file is being taken in.
  final bool busy;

  /// Follows the link the cursor stands in.
  final VoidCallback? openLink;
  final VoidCallback onBold;
  final ValueChanged<String> onMake;
  final VoidCallback onTable;
  final VoidCallback onDraw;
  final VoidCallback onPicture;
  final VoidCallback onFile;
  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget button(IconData icon, String label, VoidCallback? onTap, {bool on = false}) => Semantics(
      selected: on,
      child: YfIconButton(
        icon: icon,
        label: label,
        color: on ? p.accentSoft : null,
        iconColor: on ? p.accentText : null,
        onTap: onTap,
      ),
    );
    final t = line?.t;
    // A tap here is no tap outside of the text, so the keyboard stays.
    return TextFieldTapRegion(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, t == null ? YfSpace.xxl : YfSpace.s),
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(YfRadii.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: YfSpace.s, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (t != null)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // A long note leaves nothing beside the text to tap on.
                        if (const {
                          TargetPlatform.android,
                          TargetPlatform.iOS,
                        }.contains(Theme.of(context).platform))
                          button(
                            Ph.caretDown,
                            'Hide the keyboard',
                            () => FocusManager.instance.primaryFocus?.unfocus(),
                          ),
                        for (final (make, icon, label) in const [
                          ('h', Ph.textH, 'Heading'),
                          ('bullet', Ph.listBullets, 'List'),
                          ('num', Ph.listNumbers, 'Numbers'),
                          ('quote', Ph.quotes, 'Quote'),
                          ('code', Ph.code, 'Code'),
                        ])
                          button(icon, label, () => onMake(make), on: t == make),
                        if (t != 'code') button(Ph.link, 'Link', onLink),
                        if (openLink != null) button(Ph.arrowSquareOut, 'Open the link', openLink),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    button(Ph.textB, 'Bold', t == 'code' ? null : onBold, on: t != null && bold),
                    button(Ph.listChecks, 'Checklist', () => onMake('check'), on: t == 'check'),
                    button(Ph.table, 'Table', onTable),
                    button(Ph.scribbleLoop, 'Draw', busy ? null : onDraw),
                    button(Ph.image, 'Add picture', busy ? null : onPicture),
                    if (busy)
                      SizedBox.square(
                        dimension: YfSize.minTap,
                        child: Center(
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent),
                          ),
                        ),
                      )
                    else
                      button(Ph.paperclip, 'Attach', onFile),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
