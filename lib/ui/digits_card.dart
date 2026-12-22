import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Six boxes for the six digits another device shows. Pasting all of them at once works too.
class DigitsCard extends StatefulWidget {
  const DigitsCard({
    super.key,
    required this.onDone,
    this.title = 'Code from your other device',
    this.text = 'Both screens show the same six numbers.',
    this.problem,
    this.busy = false,
    this.onChanged,
    this.count = 6,
  });

  /// All digits are there. Gives whether they were right; the boxes are emptied when not.
  final Future<bool> Function(String code) onDone;
  final VoidCallback? onChanged;
  final String title;
  final String text;

  /// What was wrong with the last ones. Stands in place of [text].
  final String? problem;
  final bool busy;
  final int count;

  @override
  State<DigitsCard> createState() => _DigitsCardState();
}

class _DigitsCardState extends State<DigitsCard> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _typed(String v) async {
    setState(() {});
    widget.onChanged?.call();
    if (v.length < widget.count || _asking) return;
    _asking = true;
    final good = await widget.onDone(v);
    _asking = false;
    if (!mounted || good) return;
    HapticFeedback.heavyImpact();
    setState(_text.clear);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final digits = _text.text;
    return YfCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.l,
        children: [
          Text(widget.title, style: YfType.strong.copyWith(color: p.ink)),
          Stack(
            children: [
              ExcludeSemantics(
                child: Row(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < widget.count; i++)
                      Expanded(
                        child: Container(
                          height: 64,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.raised,
                            borderRadius: BorderRadius.circular(YfRadii.chip),
                            border: _focus.hasFocus && i == digits.length
                                ? Border.all(color: p.accent, width: 2)
                                : null,
                          ),
                          child: FittedBox(
                            child: Text(
                              i < digits.length ? digits[i] : '',
                              style: YfType.headline.copyWith(color: p.ink),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  alwaysIncludeSemantics: true,
                  child: Semantics(
                    label: widget.title,
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      readOnly: widget.busy,
                      expands: true,
                      maxLines: null,
                      showCursor: false,
                      enableInteractiveSelection: false,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(widget.count),
                      ],
                      onChanged: _typed,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Semantics(
            liveRegion: widget.problem != null,
            child: Text(
              widget.problem ?? widget.text,
              style: YfType.body.copyWith(color: widget.problem == null ? p.inkSoft : p.warn),
            ),
          ),
        ],
      ),
    );
  }
}
