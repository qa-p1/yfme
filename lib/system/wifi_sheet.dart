import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'codes.dart';

/// The name and the password of a Wi-Fi, written down or changed. Gives a [WifiNet], or null when it is closed.
class WifiSheet extends StatefulWidget {
  const WifiSheet({super.key, this.was, this.button = 'Drop it', this.icon = Ph.arrowUp});

  final WifiNet? was;
  final String button;
  final IconData icon;

  @override
  State<WifiSheet> createState() => _WifiSheetState();
}

class _WifiSheetState extends State<WifiSheet> {
  late final _name = TextEditingController(text: widget.was?.name ?? '');
  late final _password = TextEditingController(text: widget.was?.password ?? '');
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _missing = true);
    final was = widget.was;
    Navigator.of(context).pop(
      WifiNet(
        name: name,
        password: _password.text,
        type: was == null || was.type == 'nopass' ? 'WPA' : was.type,
        hidden: was?.hidden ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final body = YfType.body.copyWith(color: p.ink);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('A Wi-Fi', style: YfType.heading.copyWith(color: p.ink)),
        Text(
          'Guests join it by pointing their camera at a code.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        TextField(
          controller: _name,
          autofocus: widget.was == null,
          autocorrect: false,
          style: body,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _missing ? setState(() => _missing = false) : null,
          decoration: InputDecoration(
            labelText: 'Its name',
            errorText: _missing ? 'Give its name' : null,
          ),
        ),
        // To be seen while it is written: a wrong letter would lock every guest out.
        TextField(
          controller: _password,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          style: body,
          onSubmitted: (_) => _done(),
          decoration: const InputDecoration(
            labelText: 'Password',
            helperText: 'Leave it empty when there is none',
          ),
        ),
        YfPrimaryButton(label: widget.button, icon: widget.icon, onTap: _done),
      ],
    );
  }
}
