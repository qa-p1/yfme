import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';

/// Hiding seals a thing with a key that is there only while yfme is unlocked. Asks for the PIN when it is not. True when
/// things can be hidden now.
Future<bool> askUnlock(BuildContext context, WidgetRef ref) async {
  if (ref.read(coreProvider).now.lock.open) return true;
  return await showYfSheet<bool>(context, builder: (_) => const _PinSheet()) ?? false;
}

class _PinSheet extends ConsumerStatefulWidget {
  const _PinSheet();

  @override
  ConsumerState<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends ConsumerState<_PinSheet> {
  final _pin = TextEditingController();
  String? _wrong;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_pin.text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref.read(coreProvider).run(Unlock(pin: _pin.text));
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      final wait = ref.read(coreProvider).now.lock.wait;
      setState(() {
        _busy = false;
        _pin.clear();
        _wrong = wait > 0
            ? 'Too many tries. Wait ${(wait / 1000).ceil()} seconds.'
            : failureOf(e).code == 'wrong_password'
            ? 'That PIN is wrong.'
            : failureOf(e).text;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Unlock to hide things', style: YfType.heading.copyWith(color: p.ink)),
        Text('Write your yfme PIN.', style: YfType.body.copyWith(color: p.inkSoft)),
        TextField(
          controller: _pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          style: YfType.headline.copyWith(color: p.ink),
          onSubmitted: (_) => _open(),
          decoration: InputDecoration(labelText: 'PIN', errorText: _wrong),
        ),
        YfPrimaryButton(label: 'Unlock', icon: Ph.lockKeyOpen, busy: _busy, onTap: _open),
      ],
    );
  }
}
