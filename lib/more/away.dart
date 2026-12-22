import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';

/// What "Away from home" does right now, in one line.
String awayText(CoreState s) => !s.on('away')
    ? 'Off. Devices meet on your own Wi-Fi only'
    : str(s.settings['relay']).isEmpty
    ? 'Direct when it can, sealed relay when not'
    : 'Direct when it can, your own relay when not';

/// Connections outside the own network, on or off, and the person's own relay.
Future<void> showAway(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const AwaySheet());

class AwaySheet extends ConsumerStatefulWidget {
  const AwaySheet({super.key});

  @override
  ConsumerState<AwaySheet> createState() => _AwaySheetState();
}

class _AwaySheetState extends ConsumerState<AwaySheet> {
  late final _relay = TextEditingController(
    text: str(ref.read(coreProvider).now.settings['relay']),
  );
  String? _problem;

  @override
  void dispose() {
    _relay.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    final text = _relay.text.trim();
    final at = Uri.tryParse(text);
    if (text.isNotEmpty && (at == null || at.scheme != 'https' || !at.host.contains('.'))) {
      setState(() => _problem = 'An address looks like https://relay.example.org');
      return;
    }
    setState(() => _problem = null);
    if (await ref.run(Setting('relay', text)) != null && mounted) {
      showYfToast(context, text.isEmpty ? 'The public relays are used' : 'Your own relay is used');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final on = ref.now((s) => s.on('away'));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Away from home', style: YfType.heading.copyWith(color: p.ink)),
        YfSwitchRow(
          icon: Ph.globe,
          title: 'Connect outside your own network',
          detail: 'Devices find each other through public relays, which cannot read anything',
          value: on,
          onChanged: (v) => ref.run(Setting('away', v)),
        ),
        if (on) ...[
          TextField(
            controller: _relay,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: YfType.body.copyWith(color: p.ink),
            decoration: InputDecoration(
              labelText: 'Your own relay',
              hintText: 'https://',
              errorText: _problem,
            ),
            onSubmitted: (_) => _keep(),
          ),
          Text(
            'With your own relay, nothing goes to the public ones. Leave it empty if you have none.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
          YfQuietButton(label: 'Use this relay', icon: Ph.check, onTap: _keep),
        ],
      ],
    );
  }
}
