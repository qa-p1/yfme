import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/core_api.dart';
import '../../core/live.dart';
import '../../system/codes.dart';
import '../../system/paste.dart';
import '../../system/wifi_sheet.dart';
import '../../ui/qr_card.dart';
import '../../ui/tool_tiles.dart';

/// A Wi-Fi that was kept: a code for the camera of a guest, and the password for everybody else.
class WifiOf extends ConsumerStatefulWidget {
  const WifiOf(this.t, this.wifi, {super.key});
  final Thing t;
  final WifiNet wifi;

  @override
  ConsumerState<WifiOf> createState() => _WifiOfState();
}

class _WifiOfState extends ConsumerState<WifiOf> {
  bool _open = false;

  Future<void> _change() async {
    final now = await showYfSheet<WifiNet>(
      context,
      builder: (_) => WifiSheet(was: widget.wifi, button: 'Save', icon: Ph.check),
    );
    if (now == null || now == widget.wifi) return;
    await ref.run(SetFields(widget.t.id, {'title': now.name, 'text': now.code}));
  }

  Future<void> _copy() async {
    await ref.read(pasteProvider).put({'text': widget.wifi.password});
    if (mounted) showYfToast(context, 'The password is copied');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final w = widget.wifi;
    final has = w.password.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.blocks,
      children: [
        Semantics(
          header: true,
          child: Text(w.name, style: YfType.display.copyWith(color: p.ink)),
        ),
        QrCard(data: w.code, height: 340, label: 'Code to join ${w.name}'),
        Text(
          'Point a phone’s camera here to join.',
          textAlign: TextAlign.center,
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfCard(
          child: YfRow(
            icon: has ? Ph.lockKey : Ph.lockKeyOpen,
            title: !has
                ? 'No password'
                : _open
                ? w.password
                : '•' * 10,
            detail: has ? 'Password' : 'Everybody can join',
            trailing: has
                ? YfIconButton(
                    icon: _open ? Ph.eyeSlash : Ph.eye,
                    label: _open ? 'Hide the password' : 'Show the password',
                    onTap: () => setState(() => _open = !_open),
                  )
                : null,
          ),
        ),
        ToolTiles([
          Tool(Ph.pencilSimple, 'Change', () => _change().ignore()),
          Tool(Ph.shareNetwork, 'Share', () => context.push('/friend/${widget.t.id}').ignore()),
        ]),
        if (has)
          YfPrimaryButton(label: 'Copy the password', icon: Ph.copy, onTap: () => _copy().ignore()),
      ],
    );
  }
}
