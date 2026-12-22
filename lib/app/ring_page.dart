import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// "Where are you?" from another device: this one makes itself heard until it is tapped, for a minute at most.
class RingPage extends StatefulWidget {
  const RingPage({super.key, required this.from});
  final String from;

  @override
  State<RingPage> createState() => _RingPageState();
}

class _RingPageState extends State<RingPage> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _ring();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (t.tick >= 60) {
        _stop();
      } else {
        _ring();
      }
    });
  }

  void _ring() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
  }

  void _stop() {
    _timer.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Scaffold(
      body: Semantics(
        button: true,
        label: 'Stop ringing',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _stop,
          child: SafeArea(
            child: SizedBox.expand(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(YfSpace.xxl),
                child: Column(
                  children: [
                    const SizedBox(height: YfSpace.xxl * 4),
                    const YfBadge(Ph.bellRinging, size: 120, filled: true),
                    const SizedBox(height: YfSpace.xxl),
                    Text(
                      'Here I am',
                      textAlign: TextAlign.center,
                      style: YfType.display.copyWith(color: p.ink),
                    ),
                    const SizedBox(height: YfSpace.s),
                    Text(
                      '${widget.from.isEmpty ? 'Another device' : widget.from} is looking for this one. '
                      'Tap anywhere to stop.',
                      textAlign: TextAlign.center,
                      style: YfType.body.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
