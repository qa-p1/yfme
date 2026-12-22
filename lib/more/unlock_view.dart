import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../system/unlock.dart';
import '../ui/pin_entry.dart';

/// The middle and the foot of a locked page: a finger, a face or the PIN. Asks the system by itself when it comes up.
/// It is as high as there is room, and scrolls when that is not enough.
class UnlockView extends ConsumerStatefulWidget {
  const UnlockView({
    super.key,
    required this.text,
    required this.onOpen,
    this.why = 'Open what only you may see',
    this.top,
    this.cards = const [],
  });

  /// What is locked, below the one sentence.
  final String text;

  /// What the system's own window says.
  final String why;
  final VoidCallback onOpen;
  final Widget? top;

  /// Stands above "Use my PIN".
  final List<Widget> cards;

  @override
  ConsumerState<UnlockView> createState() => _UnlockViewState();
}

class _UnlockViewState extends ConsumerState<UnlockView> {
  /// The person rather writes the PIN.
  bool _pin = false;
  bool _asked = false;

  Locker get _locker => ref.read(lockerProvider.notifier);

  Future<void> _ask() async {
    _asked = true;
    if (await _locker.bySystem(widget.why) && mounted) widget.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final way = ref.watch(lockerProvider.select((s) => s.way));
    if (way != null && !_asked) {
      // Once, by itself. After a no the person touches it again.
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask();
      });
    }
    final pin = _pin || way == null;
    final icon = switch (way) {
      _ when pin => Ph.password,
      LockWay.finger || LockWay.touchId => Ph.fingerprint,
      LockWay.face || LockWay.faceId => Ph.scanSmiley,
      _ => Ph.lockKey,
    };
    final sign = Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(color: p.accentSoft, shape: BoxShape.circle),
      child: Icon(icon, size: 60, color: p.accentText),
    );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(YfSpace.xl, YfSpace.xl + 2, YfSpace.xl, YfSpace.xxl),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: YfSize.pageMax,
              minHeight: box.maxHeight - YfSpace.xl - 2 - YfSpace.xxl,
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: YfSpace.l,
                children: [
                  ?widget.top,
                  const Spacer(),
                  Center(
                    child: pin
                        ? sign
                        : YfPress(onTap: _ask, radius: 60, label: way.title, child: sign),
                  ),
                  Text(
                    pin ? 'Your PIN' : way.title,
                    textAlign: TextAlign.center,
                    style: YfType.display.copyWith(color: p.ink),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: YfSpace.xl),
                    child: Text(
                      widget.text,
                      textAlign: TextAlign.center,
                      style: YfType.body.copyWith(color: p.inkSoft),
                    ),
                  ),
                  if (pin)
                    PinEntry(
                      wait: ref.now((s) => s.lock.wait),
                      onPin: (x) async {
                        final wrong = await _locker.byPin(x);
                        if (wrong == null && mounted) widget.onOpen();
                        return wrong;
                      },
                    ),
                  const Spacer(),
                  ...widget.cards,
                  if (way != null)
                    YfQuietButton(
                      label: pin ? 'Use ${way.name}' : 'Use my PIN',
                      icon: pin ? null : Ph.password,
                      onTap: () {
                        setState(() => _pin = !_pin);
                        if (!_pin) _ask();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
