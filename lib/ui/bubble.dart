import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// The card of the chat: round, but for the lower corner on the side it came from. The kit's `YfPress` knows only four
/// equal corners, so this one draws its own focus ring.
class Bubble extends StatefulWidget {
  const Bubble({
    super.key,
    required this.child,
    required this.mine,
    this.color,
    this.tide = false,
    this.progress,
    this.active = true,
    this.padding = const EdgeInsets.all(YfSpace.m),
    this.onTap,
    this.onLongPress,
    this.selected,
  });

  final Widget child;

  /// From this device: on the right, and in its colour.
  final bool mine;
  final Color? color;

  /// Shows the tide at [progress]; a drifting band when that is null.
  final bool tide;
  final double? progress;
  final bool active;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Null when nothing is being picked.
  final bool? selected;

  @override
  State<Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<Bubble> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    const round = Radius.circular(YfRadii.card);
    const small = Radius.circular(YfSpace.s);
    final shape = BorderRadiusDirectional.only(
      topStart: round,
      topEnd: round,
      bottomStart: widget.mine ? round : small,
      bottomEnd: widget.mine ? small : round,
    ).resolve(Directionality.of(context));
    Widget body = Padding(padding: widget.padding, child: widget.child);
    if (widget.tide) body = YfTide(fraction: widget.progress, active: widget.active, child: body);
    final picked = widget.selected ?? false;
    return Semantics(
      container: true,
      button: widget.onTap != null,
      selected: widget.selected,
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: shape,
          border: _focus || picked
              ? Border.all(color: picked ? p.accent : p.accentText, width: 2)
              : null,
        ),
        child: Material(
          color: widget.color ?? (widget.mine && !widget.tide ? p.accentSoft : p.surface),
          borderRadius: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onLongPress,
            onFocusChange: (v) => setState(
              () => _focus =
                  FocusManager.instance.highlightMode == FocusHighlightMode.traditional && v,
            ),
            splashColor: p.accent.withValues(alpha: .10),
            highlightColor: p.ink.withValues(alpha: .03),
            hoverColor: p.ink.withValues(alpha: .03),
            focusColor: Colors.transparent,
            child: body,
          ),
        ),
      ),
    );
  }
}
