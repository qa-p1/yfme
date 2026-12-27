import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../system/unlock.dart';
import '../ui/hit_row.dart';
import '../ui/say.dart';

/// Everything that is not the chat, with what is going on in it.
class MenuPage extends ConsumerWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (counts, me, pin) = ref.now((s) => (s.counts, s.me.kind, s.lock.pin));
    final collections = listOf(
      ref.watch(askProvider(const Ask('collections'))).value?['collections'],
      object,
    );
    final moving = ref.now((s) => s.transfers.where((t) => t.state == TransferState.moving).length);
    void go(String to) => context.push(to).ignore();
    final here = switch (me) {
      DeviceKind.android || DeviceKind.iphone => 'phone',
      DeviceKind.ipad => 'tablet',
      _ => 'computer',
    };
    final cards = [
      _Card(
        Ph.squaresFour,
        'Library',
        counts.things == 0 ? 'Nothing yet' : sayCount(counts.things, 'thing'),
        () => go('/library'),
      ),
      _Card(
        Ph.stack,
        'Collections',
        collections.isEmpty
            ? 'Put things together'
            : collections.take(3).map((c) => str(c['name'])).join(', '),
        () => go('/collections'),
      ),
      _Card(Ph.clipboardText, 'Clipboard', 'Copied anywhere', () => go('/clipboard')),
      _Card(
        Ph.bell,
        'Remember',
        counts.reminders == 0 ? 'Nothing coming up' : '${counts.reminders} coming up',
        () => go('/remember'),
      ),
      _Card(Ph.calendarDots, 'Days', 'On this day', () => go('/days')),
      _Card(
        Ph.arrowsDownUp,
        'Moving now',
        moving == 0 ? 'Nothing' : sayCount(moving, 'file'),
        () => go('/transfers'),
      ),
    ];
    return YfPage(
      title: 'Everything else',
      children: [
        Column(
          spacing: YfSpace.cards,
          children: [
            for (var i = 0; i < cards.length; i += 2)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: YfSpace.cards,
                  children: [
                    Expanded(child: cards[i]),
                    Expanded(child: cards[i + 1]),
                  ],
                ),
              ),
          ],
        ),
        YfCard.rows([
          YfRow(
            icon: Ph.devices,
            title: 'My devices',
            detail: _devices(ref),
            onTap: () => go('/devices'),
          ),
          YfRow(
            icon: Ph.floppyDisk,
            title: 'Backup',
            detail: sayBackup(
              ref.watch(askProvider(const Ask('backup'))).value,
              ref.now((s) => s.backup),
            ),
            onTap: () => go('/backup'),
          ),
          YfRow(
            icon: Ph.hardDrives,
            title: 'Space',
            detail: 'What stays on this $here',
            onTap: () => go('/storage'),
          ),
          YfRow(
            icon: Ph.userPlus,
            title: 'Send to a friend',
            detail: 'They need nothing installed',
            onTap: () async {
              final id = await showYfSheet<String>(context, builder: (_) => const _PickOne());
              if (id != null && context.mounted) go('/friend/$id');
            },
          ),
          YfRow(icon: Ph.lightning, title: 'Rules', detail: _rules(ref), onTap: () => go('/rules')),
          YfRow(
            icon: Ph.eyeSlash,
            title: 'Hidden',
            detail: pin
                ? 'Opens with ${ref.watch(lockerProvider.select((s) => s.way))?.name ?? 'your PIN'}'
                : 'What only you should see',
            onTap: () => go('/hidden'),
          ),
          YfRow(
            icon: Ph.clockCounterClockwise,
            title: 'Recycle bin',
            detail: 'What you removed, and past edits',
            onTap: () => go('/history'),
          ),
          YfRow(icon: Ph.gearSix, title: 'Settings', onTap: () => go('/settings')),
        ]),
      ],
    );
  }

  String _devices(WidgetRef ref) {
    final (n, waiting, failed) = ref.now(
      (s) => (
        s.devices.length + 1,
        s.devices.where((d) => !d.connected && d.waiting > 0).length,
        s.transfers
            .where((t) => t.state == TransferState.failed && !t.id.startsWith('save/'))
            .length,
      ),
    );
    if (n == 1) return 'Only this one';
    if (failed > 0) return '$n, ${sayCount(failed, 'file')} did not arrive';
    return waiting > 1 ? '$n, $waiting catch up when they wake' : '$n, all up to date';
  }

  /// The first rule in a few words, and how many more there are.
  String _rules(WidgetRef ref) {
    final all = [
      for (final r in listOf(ref.watch(askProvider(const Ask('rules'))).value?['rules'], object))
        Rule.fromJson(r),
    ];
    if (all.isEmpty) return 'When this arrives, do that';
    final first = all.first;
    final what = switch (first.when) {
      {'ext': final String ext} => '${ext.toUpperCase()}s',
      {'kind': 'reel'} => 'Reels',
      {'kind': 'photo'} => 'Photos',
      {'kind': 'link'} => 'Links',
      {'kind': 'file'} => 'Files',
      _ => '',
    };
    final to = ref.now((s) => s.nameOf(first.then.firstOrNull?['device'] as String?));
    if (what.isEmpty || to.isEmpty) return sayCount(all.length, 'rule');
    return all.length == 1 ? '$what to $to' : '$what to $to, and ${all.length - 1} more';
  }
}

class _Card extends StatelessWidget {
  const _Card(this.icon, this.title, this.detail, this.onTap);
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      radius: YfRadii.card,
      color: p.surface,
      child: Container(
        constraints: const BoxConstraints(minHeight: 120),
        padding: const EdgeInsets.all(YfSpace.blocks),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: YfSpace.m,
          children: [
            YfBadge(icon, size: 42),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: YfType.strong.copyWith(color: p.ink)),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A friend gets one thing. Which one: the newest are here, all others are found by searching.
class _PickOne extends ConsumerWidget {
  const _PickOne();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(pageProvider(const Query()));
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: YfSpace.m,
      children: [
        Text('What do you want to send?', style: YfType.heading.copyWith(color: p.ink)),
        if (list.isEmpty)
          Text(
            'Your chat is empty. Drop something first.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
        for (final t in list.things.take(6))
          HitRow(Hit(thing: t), onTap: () => Navigator.of(context).pop(t.id)),
        if (!list.isEmpty)
          YfQuietButton(
            label: 'Find something else',
            icon: Ph.magnifyingGlass,
            onTap: () {
              Navigator.of(context).pop();
              context.push('/search').ignore();
            },
          ),
      ],
    );
  }
}
