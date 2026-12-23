import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/log.dart';
import '../system/about_app.dart';
import '../ui/button_row.dart';
import '../ui/say.dart';

/// Every place yfme talks to, and when. The same list as in `docs/spec.md`, "Where it connects".
const whereItConnects = [
  (Ph.devices, 'Your own devices', 'Always, sealed from one to the other.'),
  (
    Ph.globe,
    'The public relays and the address service of iroh',
    'Only while “Away from home” is on. They help two devices find each other, and pass sealed data along '
        'when there is no direct way. They see the devices’ keys, their network addresses and how much goes by. '
        'They cannot read any of it. Your own relay can take their place.',
  ),
  (Ph.link, 'The site of a link', 'When you drop the link, to save the video or the page.'),
  (
    Ph.sparkle,
    'Hugging Face',
    'When you turn on something that needs a model. You see the size first.',
  ),
  (
    Ph.arrowsClockwise,
    'The Python package index',
    'To keep the video saver new, once a week or when you press Check.',
  ),
  (Ph.mapPin, 'OpenStreetMap', 'When you open a map.'),
  (
    Ph.mapTrifold,
    'The maps site of a short link',
    'When you make a place of a link from a maps app, to ask where it leads.',
  ),
  (Ph.coins, 'The European Central Bank', 'Once a day, after you wrote a sum with two currencies.'),
  (
    Ph.puzzlePiece,
    'Hosts that a plugin names',
    'Only plugins you added, and only what you allowed them.',
  ),
];

/// The version, where yfme connects, whose work is in it, and the log for when something goes wrong.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _copyLog(BuildContext context) async {
    final lines = Log.last;
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (context.mounted) {
      showYfToast(context, '${sayCount(lines.length, 'line')} copied');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final version = ref.watch(versionProvider).value;
    return YfPage(
      title: 'About',
      children: [
        YfCard(
          padding: const EdgeInsets.all(YfSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.m,
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: YfWordmark('yfme', size: 40),
              ),
              if (version != null)
                Text('Version $version', style: YfType.strong.copyWith(color: p.ink)),
              Text(
                'Free, with its source open under the MIT licence. No account, no ads, and nobody counts what you '
                'do.',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
            ],
          ),
        ),
        YfCard.rows([
          YfRow(
            icon: Ph.scales,
            title: 'Licences',
            detail: 'Whose work is in yfme',
            onTap: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const LicencesPage())),
          ),
          ButtonRow(
            icon: Ph.copy,
            title: 'What happened last',
            detail: 'To send along when something does not work. No names, links or words of yours are in it.',
            button: YfQuietButton(label: 'Copy', expand: false, onTap: () => _copyLog(context)),
          ),
        ], gap: YfSpace.cards),
        const YfSection('Where it connects'),
        Text(
          'This is the whole list. yfme talks to nobody else.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        YfCard.rows([
          for (final (icon, who, why) in whereItConnects)
            YfRow(icon: icon, title: who, detail: why),
        ], gap: YfSpace.blocks),
      ],
    );
  }
}

/// Every licence. There are hundreds, so only those that show are built.
class LicencesPage extends ConsumerStatefulWidget {
  const LicencesPage({super.key});

  @override
  ConsumerState<LicencesPage> createState() => _LicencesPageState();
}

class _LicencesPageState extends ConsumerState<LicencesPage> {
  final _find = TextEditingController();

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  /// Three names, and how many more.
  static String _names(Licence l) => l.names.length < 5
      ? l.names.join(', ')
      : '${l.names.take(3).join(', ')} and ${l.names.length - 3} more';

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final answer = ref.watch(licencesProvider);
    final words = _find.text.trim().toLowerCase();
    final all = [
      for (final l in answer.value ?? const <Licence>[])
        if (words.isEmpty || l.names.any((n) => n.toLowerCase().contains(words))) l,
    ];
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 14, 20, YfSpace.m),
                  child: Row(
                    spacing: YfSpace.xs,
                    children: [
                      YfIconButton(
                        icon: Ph.arrowLeft,
                        label: 'Back',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text('Licences', style: YfType.title.copyWith(color: p.ink)),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, YfSpace.m),
                  child: TextField(
                    controller: _find,
                    style: YfType.body.copyWith(color: p.ink),
                    decoration: const InputDecoration(hintText: 'Find a name'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: !answer.hasValue
                      ? const Center(child: CircularProgressIndicator())
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, YfSpace.xxl),
                          itemCount: all.length,
                          separatorBuilder: (_, _) => const SizedBox(height: YfSpace.s),
                          itemBuilder: (context, i) => YfCard(
                            onTap: () => _show(all[i]),
                            child: Row(
                              spacing: YfSpace.s,
                              children: [
                                Expanded(
                                  child: Text(
                                    _names(all[i]),
                                    style: YfType.strong.copyWith(color: p.ink),
                                  ),
                                ),
                                Icon(Ph.caretRight, size: 16, color: p.inkFaint),
                              ],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _show(Licence l) => showYfSheet<void>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text(l.names.join(', '), style: YfType.strong.copyWith(color: context.yf.ink)),
        SelectableText(l.text, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
      ],
    ),
  );
}
