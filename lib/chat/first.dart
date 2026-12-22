import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../core/models.dart';
import 'chat.dart';

/// The empty chat. It is the chat itself: with the first thing in it, that is what it shows.
class FirstPage extends StatelessWidget {
  const FirstPage({super.key});

  @override
  Widget build(BuildContext context) => const ChatPage();
}

/// The ways to begin that were not tried yet. After the third thing nobody needs them.
Set<String> waysLeft(CoreState s) {
  if (s.counts.things >= 3) return const {};
  final did = listOf(s.settings['first_done'], str).toSet();
  return {
    if (s.counts.of('reel') + s.counts.of('video') + s.counts.of('link') == 0) 'reel',
    if (s.counts.of('photo') == 0) 'photos',
    if (s.counts.of('note') + s.counts.of('text') == 0) 'note',
    'bring',
    if (s.devices.isEmpty) 'computer',
  }.difference(did);
}

/// The headline of the empty chat with its ways to begin.
class FirstBody extends StatelessWidget {
  const FirstBody({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: YfSpace.m),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: YfSpace.blocks,
            children: [
              Text('Drop your first thing', style: YfType.display.copyWith(color: p.ink)),
              Text(
                'Anything you’d send to yourself.',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
              const FirstWays(),
            ],
          ),
        ),
      ),
    );
  }
}

/// One card with every way to begin that is left.
class FirstWays extends ConsumerWidget {
  const FirstWays({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = ref.now((s) => _Ways(waysLeft(s))).left;
    final computer = ref.now((s) => s.me.computer);
    if (left.isEmpty) return const SizedBox.shrink();
    return YfCard(
      child: Column(
        spacing: YfSpace.cards,
        children: [
          if (left.contains('reel'))
            YfRow(
              icon: Ph.instagramLogo,
              title: computer ? 'Save a reel' : 'Share a reel',
              detail: computer
                  ? 'Copy its link, paste it here'
                  : 'Tap Share in Instagram, pick yfme',
              onTap: () => computer
                  ? context.push('/drop').ignore()
                  : showYfSheet<void>(context, builder: (_) => const _HowToShare()).ignore(),
            ),
          if (left.contains('photos'))
            YfRow(
              icon: Ph.image,
              title: 'Add photos',
              onTap: () => context.push('/drop?way=photos').ignore(),
            ),
          if (left.contains('note'))
            YfRow(
              icon: Ph.notePencil,
              title: 'Write a note',
              onTap: () => context.push('/note').ignore(),
            ),
          if (left.contains('bring'))
            YfRow(
              icon: Ph.download,
              title: 'Bring in old chats',
              detail: 'WhatsApp or Telegram',
              onTap: () => context.push('/backup?tab=bring').ignore(),
            ),
          if (left.contains('computer'))
            YfRow(
              icon: computer ? Ph.deviceMobile : Ph.desktop,
              title: computer ? 'Add your phone' : 'Add your computer',
              onTap: () => context.push('/pair').ignore(),
            ),
        ],
      ),
    );
  }
}

/// Sets have no equality of their own, and the card is built again only when a way is gone.
@immutable
class _Ways {
  const _Ways(this.left);
  final Set<String> left;
  @override
  bool operator ==(Object other) => other is _Ways && setEquals(other.left, left);
  @override
  int get hashCode => Object.hashAllUnordered(left);
}

/// How sharing from another app works, with the phone's own share sheet to try it on.
class _HowToShare extends StatelessWidget {
  const _HowToShare();

  static const _steps = [
    'Open a reel and tap Share, the paper plane.',
    'Pick “Share to…”, so that the phone’s own list of apps opens.',
    'Pick yfme. It is under More the first time.',
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('Share a reel', style: YfType.heading.copyWith(color: p.ink)),
        for (final (i, step) in _steps.indexed)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: YfSpace.m,
            children: [
              SizedBox(
                width: YfSpace.xl,
                child: Text('${i + 1}', style: YfType.number.copyWith(color: p.accentText)),
              ),
              Expanded(
                child: Text(step, style: YfType.body.copyWith(color: p.ink)),
              ),
            ],
          ),
        YfPrimaryButton(
          label: 'Show me the list of apps',
          icon: Ph.shareNetwork,
          onTap: () {
            Navigator.of(context).pop();
            SharePlus.instance.share(ShareParams(text: 'My first thing in yfme')).ignore();
          },
        ),
      ],
    );
  }
}
