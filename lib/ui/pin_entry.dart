import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'say.dart';

/// Where the PIN is written, and what was wrong with it. After too many tries it counts down until the next one.
class PinEntry extends StatefulWidget {
  const PinEntry({super.key, required this.onPin, this.wait = 0, this.autofocus = true});

  /// Null when it was right, else what to say.
  final Future<String?> Function(String pin) onPin;

  /// How many milliseconds the core still waits, as it said last.
  final int wait;
  final bool autofocus;

  @override
  State<PinEntry> createState() => _PinEntryState();
}

class _PinEntryState extends State<PinEntry> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  String? _wrong;
  bool _busy = false;

  /// Seconds until the next try.
  int _left = 0;
  Timer? _count;

  @override
  void initState() {
    super.initState();
    _waitFor(widget.wait);
  }

  @override
  void didUpdateWidget(PinEntry old) {
    super.didUpdateWidget(old);
    if (old.wait != widget.wait) _waitFor(widget.wait);
  }

  @override
  void dispose() {
    _count?.cancel();
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _waitFor(int ms) {
    _count?.cancel();
    _left = (ms / 1000).ceil();
    if (_left <= 0) return;
    _count = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _left--);
      if (_left > 0) return;
      t.cancel();
      _wrong = null;
    });
  }

  Future<void> _open() async {
    if (_pin.text.isEmpty || _busy || _left > 0) return;
    setState(() => _busy = true);
    final wrong = await widget.onPin(_pin.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _wrong = wrong;
      _pin.clear();
    });
    if (wrong != null) {
      HapticFeedback.heavyImpact().ignore();
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        TextField(
          controller: _pin,
          focusNode: _focus,
          autofocus: widget.autofocus,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 12,
          textAlign: TextAlign.center,
          style: YfType.headline.copyWith(color: context.yf.ink),
          onSubmitted: (_) => _open(),
          decoration: InputDecoration(
            labelText: 'PIN',
            counterText: '',
            errorMaxLines: 3,
            errorText: left > 0
                ? 'Too many tries. Again in ${left < 60 ? sayCount(left, 'second') : sayLeft(Duration(seconds: left))}.'
                : _wrong,
          ),
        ),
        YfPrimaryButton(
          label: 'Unlock',
          icon: Ph.lockKeyOpen,
          busy: _busy,
          onTap: left > 0 ? null : _open,
        ),
      ],
    );
  }
}
