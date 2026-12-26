import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/codes.dart';
import '../system/next_drop.dart';
import '../system/open_file.dart';
import '../system/paste.dart';
import '../system/pick.dart';
import '../system/scanner.dart';
import '../system/way_there.dart';
import '../ui/code_finder.dart';

/// The camera on any code: a link, a Wi-Fi, a contact, a place, or what stands on a packet. Nothing is opened or kept by
/// itself.
class ScanCodePage extends ConsumerStatefulWidget {
  const ScanCodePage({super.key, this.only = false});

  /// Gives what the code says to the page that asked, and does nothing else with it.
  final bool only;

  @override
  ConsumerState<ScanCodePage> createState() => _ScanCodePageState();
}

class _ScanCodePageState extends ConsumerState<ScanCodePage> {
  late final CodeScanner _scanner = ref.read(scannerProvider);
  CodeSaid? _said;
  ScanProblem? _problem;
  bool _busy = false;

  void _found(String text) {
    if (_said != null || text.trim().isEmpty) return;
    if (widget.only) {
      _said = CodeSaidText(text);
      return Navigator.of(context).pop(text);
    }
    setState(() => _said = CodeSaid.of(text));
  }

  Drop get _drop => switch (_said!) {
    CodeSaidWifi(:final wifi) => Drop(kind: 'code', title: wifi.name, text: wifi.code),
    CodeSaidPlace(:final spot) => Drop(
      kind: 'place',
      title: spot.name.isEmpty ? 'A place' : spot.name,
      more: {
        if (spot.hasPoint)
          'place': Place(lat: spot.lat!, lon: spot.lon!, metres: 30, name: spot.name).toJson(),
      },
    ),
    CodeSaidPerson(:final who) => Drop(
      kind: 'contact',
      title: who.name,
      text: who.lines.isEmpty ? null : who.lines.join('\n'),
    ),
    CodeSaidLink(:final link) => Drop(text: '$link'),
    CodeSaidText(:final text) => Drop(text: text),
    CodeSaidDevice() => const Drop(),
  };

  Future<void> _keep() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      var d = _drop;
      if (_said case CodeSaidPerson(:final who)) {
        final at = await ref.read(pickerProvider).write(utf8.encode(who.card), 'vcf');
        d = d.copyWith(
          files: [DropFile(path: at, name: '${who.name}.vcf', take: true)],
        );
      }
      final id = await ref.dropNext(d);
      if (id == null || !mounted) return;
      showYfToast(context, 'In your chat');
      context.go('/chat');
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String text, String say) async {
    await ref.read(pasteProvider).put({'text': text});
    if (mounted) showYfToast(context, say);
  }

  Future<void> _open(Uri link) async {
    try {
      await ref.read(fileOpenerProvider).link(link);
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final said = _said;
    return YfPage(
      title: 'Scan a code',
      children: [
        if (said != null)
          ..._what(said)
        else if (!_scanner.can)
          const YfCard(
            child: YfRow(
              icon: Ph.cameraSlash,
              title: 'This computer cannot read codes',
              detail: 'Scan it with yfme on your phone. It lands here too.',
            ),
          )
        else if (_problem != null)
          YfCard(
            child: _problem == ScanProblem.refused
                ? YfRow(
                    icon: Ph.cameraSlash,
                    title: 'yfme may not use the camera',
                    detail: 'Allow it in the settings',
                    onTap: () => _scanner.openSettings().ignore(),
                  )
                : const YfRow(
                    icon: Ph.cameraSlash,
                    title: 'The camera does not answer',
                    detail: 'Another app may be using it',
                  ),
          )
        else ...[
          CodeFinder(
            busy: false,
            child: _scanner.view(
              onCode: _found,
              onProblem: (x) => setState(() => _problem = x),
              any: true,
            ),
          ),
          Text(
            widget.only
                ? 'Hold the code on the card in front of the camera.'
                : 'A link, a Wi-Fi, a contact, a place or a packet. Nothing opens by itself.',
            textAlign: TextAlign.center,
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
        ],
      ],
    );
  }

  List<Widget> _what(CodeSaid said) {
    final p = context.yf;
    final (icon, title, detail) = switch (said) {
      CodeSaidLink(:final link) => (Ph.link, link.host, '$link'),
      CodeSaidWifi(:final wifi) => (
        Ph.wifiHigh,
        wifi.name,
        wifi.password.isEmpty ? 'A Wi-Fi without a password' : 'A Wi-Fi with its password',
      ),
      CodeSaidPerson(:final who) => (Ph.user, who.name, who.lines.join('\n')),
      CodeSaidPlace(:final spot) => (
        Ph.mapPin,
        spot.name.isEmpty ? 'A place' : spot.name,
        spot.hasPoint ? spot.point : spot.address,
      ),
      CodeSaidDevice() => (Ph.devices, 'Another yfme', 'This code adds a device to your chat'),
      CodeSaidText(:final text) => (Ph.barcode, text, 'What the code says'),
    };
    return [
      YfCard(
        padding: const EdgeInsets.all(YfRadii.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: YfSpace.m,
          children: [
            YfBadge(icon, size: 56),
            SelectableText(title, style: YfType.heading.copyWith(color: p.ink)),
            if (detail.isNotEmpty)
              SelectableText(detail, style: YfType.body.copyWith(color: p.inkSoft)),
          ],
        ),
      ),
      if (said is CodeSaidDevice)
        YfPrimaryButton(
          label: 'Add a device',
          icon: Ph.devices,
          onTap: () => context.pushReplacement('/pair'),
        )
      else
        YfPrimaryButton(
          label: 'Drop it',
          icon: Ph.arrowUp,
          onTap: _busy ? null : () => _keep().ignore(),
        ),
      ...switch (said) {
        CodeSaidLink(:final link) => [
          _quiet('Open it', Ph.arrowSquareOut, () => _open(link).ignore()),
        ],
        CodeSaidWifi(:final wifi) when wifi.password.isNotEmpty => [
          _quiet(
            'Copy the password',
            Ph.copy,
            () => _copy(wifi.password, 'The password is copied').ignore(),
          ),
        ],
        CodeSaidPlace(:final spot) => [
          _quiet('Show me the way', Ph.navigationArrow, () => ref.goTo(context, spot).ignore()),
        ],
        CodeSaidText(:final text) => [
          _quiet('Copy it', Ph.copy, () => _copy(text, 'Copied').ignore()),
        ],
        _ => const [],
      },
      _quiet('Scan another', Ph.scan, () => setState(() => _said = null)),
    ];
  }

  Widget _quiet(String label, IconData icon, VoidCallback onTap) =>
      YfQuietButton(label: label, icon: icon, onPage: true, onTap: onTap);
}
