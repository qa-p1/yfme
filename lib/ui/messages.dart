import 'package:material_ui/material_ui.dart';

/// Lets every short message go by itself. Flutter keeps one with a button until it is touched, and there it would lie on the box
/// for good. Who steers with a screen reader still gets all the time there is.
class PassingMessages extends ScaffoldMessenger {
  const PassingMessages({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _PassingMessagesState();
}

class _PassingMessagesState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) => super.showSnackBar(
    snackBar.persist && snackBar.action != null
        ? SnackBar(
            content: snackBar.content,
            action: snackBar.action,
            duration: snackBar.duration,
            persist: MediaQuery.accessibleNavigationOf(context),
          )
        : snackBar,
    snackBarAnimationStyle: snackBarAnimationStyle,
  );
}
