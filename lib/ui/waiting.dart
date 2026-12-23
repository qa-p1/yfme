import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Stands where an answer is still to come. It stays blank for a moment, because most answers are there sooner and a
/// circle that only flashes is worse than none.
class Waiting extends StatefulWidget {
  const Waiting({super.key});

  static const _after = Duration(milliseconds: 400);

  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> {
  bool _long = false;
  late final Timer _timer = Timer(Waiting._after, () => setState(() => _long = true));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: YfSpace.xxl),
    child: Center(
      heightFactor: 1,
      child: SizedBox.square(
        dimension: 36,
        child: _long ? const CircularProgressIndicator(semanticsLabel: 'Reading') : null,
      ),
    ),
  );
}
