import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Puts the phone's keyboard away as soon as nobody writes: after a tap beside what is written, when a page is scrolled, and
/// when another page opens. Phones do none of that by themselves, and an iPhone has no key for it.
///
/// It stands around the whole app. What belongs to writing, like the buttons of a note, stands in a `TextFieldTapRegion`,
/// and a tap there leaves the keyboard where it is.
class KeyboardAway extends StatefulWidget {
  const KeyboardAway({super.key, required this.child});
  final Widget child;

  @override
  State<KeyboardAway> createState() => _KeyboardAwayState();
}

class _KeyboardAwayState extends State<KeyboardAway> {
  /// Where the finger came down outside of the text. Null while it is not down.
  Offset? _down;

  late final Map<Type, Action<Intent>> _actions = {
    EditableTextTapOutsideIntent: _Outside((i) => _down = i.pointerDownEvent.position),
    EditableTextTapUpOutsideIntent: CallbackAction<EditableTextTapUpOutsideIntent>(
      onInvoke: (i) {
        final down = _down;
        _down = null;
        // A finger that moved was scrolling, which has its own rule.
        if (down != null && (i.pointerUpEvent.position - down).distance < kTouchSlop) {
          i.focusNode.unfocus();
        }
        return null;
      },
    ),
  };

  bool _scrolled(ScrollUpdateNotification n) {
    // Only a finger counts, and only on the page: long text also scrolls inside its own field.
    if (n.dragDetails == null || n.metrics.axis != Axis.vertical) return false;
    final field = FocusManager.instance.primaryFocus;
    final writing = field?.context?.findAncestorStateOfType<EditableTextState>() != null;
    // What belongs to writing may be a list too, like what an @ can do.
    final belongs = n.context?.findAncestorWidgetOfExactType<TextFieldTapRegion>() != null;
    if (writing && !belongs) {
      field!.unfocus();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
    onNotification: _scrolled,
    child: Actions(actions: _actions, child: widget.child),
  );
}

/// A finger waits for its way up. A mouse, and a computer, stay as they are.
class _Outside extends Action<EditableTextTapOutsideIntent> {
  _Outside(this.touched);
  final ValueChanged<EditableTextTapOutsideIntent> touched;

  @override
  void invoke(EditableTextTapOutsideIntent intent) {
    if (intent.pointerDownEvent.kind == PointerDeviceKind.touch) return touched(intent);
    intent.focusNode.unfocus();
  }
}

/// Another page over the one that is written on: coming back, the keyboard does not jump up again.
class KeyboardAwayOnPages extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute<dynamic> || previousRoute == null) return;
    final field = FocusManager.instance.primaryFocus;
    if (field?.context?.findAncestorStateOfType<EditableTextState>() != null) field!.unfocus();
  }
}
