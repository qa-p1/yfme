import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Asks for the PIN. [open] tries it, and gives what to say when it was not the right one. True when it was.
class PinSheet extends StatefulWidget {
  const PinSheet({super.key, required this.title, required this.open});
  final String title;
  final Future<String?> Function(String pin) open;

  @override
  State<PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends State<PinSheet> {
  final _pin = TextEditingController();
  String? _wrong;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_pin.text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final wrong = await widget.open(_pin.text);
    if (!mounted) return;
    if (wrong == null) return Navigator.of(context).pop(true);
    setState(() {
      _busy = false;
      _pin.clear();
      _wrong = wrong;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(widget.title, style: YfType.heading.copyWith(color: p.ink)),
        Text('Write your yfme PIN.', style: YfType.body.copyWith(color: p.inkSoft)),
        TextField(
          controller: _pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          style: YfType.headline.copyWith(color: p.ink),
          onSubmitted: (_) => _open().ignore(),
          decoration: InputDecoration(labelText: 'PIN', errorText: _wrong),
        ),
        YfPrimaryButton(
          label: 'Unlock',
          icon: Ph.lockKeyOpen,
          busy: _busy,
          onTap: () => _open().ignore(),
        ),
      ],
    );
  }
}
