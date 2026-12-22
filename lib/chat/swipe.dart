import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A thing that can be pulled aside: to the right to be reminded of it, to the left to pin it. Only by touch, since a
/// mouse marks and drags; the same is in Hold for everybody.
class Swipe extends StatefulWidget {
  const Swipe({
    super.key,
    required this.child,
    required this.onRemind,
    required this.onPin,
    this.pinned = false,
  });

  final Widget child;
  final VoidCallback onRemind;
  final VoidCallback onPin;
  final bool pinned;

  @override
  State<Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<Swipe> with SingleTickerProviderStateMixin {
  /// From here on letting go does it.
  static const _far = 72.0;
  static const _most = 104.0;

  late final AnimationController _back;
  double _x = 0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _back = AnimationController.unbounded(vsync: this);
    _back.addListener(() => setState(() => _x = _back.value));
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _pull(DragUpdateDetails d) {
    final x = (_x + d.delta.dx).clamp(-_most, _most).toDouble();
    final ready = x.abs() >= _far;
    if (ready && !_ready) HapticFeedback.mediumImpact().ignore();
    setState(() {
      _x = x;
      _ready = ready;
    });
  }

  void _let() {
    final (go, right) = (_ready, _x > 0);
    _ready = false;
    if (context.yfCalm) {
      setState(() => _x = 0);
    } else {
      _back.value = _x;
      _back.animateTo(0, duration: YfMotion.standard, curve: YfMotion.curve).ignore();
    }
    if (go) right ? widget.onRemind() : widget.onPin();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Remind me'): widget.onRemind,
        CustomSemanticsAction(label: widget.pinned ? 'Unpin' : 'Pin'): widget.onPin,
      },
      child: GestureDetector(
        excludeFromSemantics: true,
        supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus},
        onHorizontalDragUpdate: _pull,
        onHorizontalDragEnd: (_) => _let(),
        onHorizontalDragCancel: _let,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_x != 0)
              Positioned.fill(
                child: Align(
                  alignment: _x > 0 ? Alignment.centerLeft : Alignment.centerRight,
                  child: Opacity(
                    opacity: (_x.abs() / _far).clamp(0, 1),
                    child: YfBadge(
                      _x > 0
                          ? Ph.bell
                          : widget.pinned
                          ? Ph.pushPinSlash
                          : Ph.pushPin,
                      filled: _ready,
                      color: _ready ? null : p.surface,
                    ),
                  ),
                ),
              ),
            Transform.translate(offset: Offset(_x, 0), child: widget.child),
          ],
        ),
      ),
    );
  }
}
