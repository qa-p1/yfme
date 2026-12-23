import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/core_api.dart';
import '../core/live.dart';
import '../ui/amounts.dart';
import '../ui/say.dart';
import '../ui/device_card.dart';
import '../ui/wide_page.dart';
import 'away.dart';
import 'clock_note.dart';

/// Every device, its state and what it keeps.
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.now((s) => s);
    final known = whole(ref.watch(askProvider(const Ask('storage'))).value?['all']);
    // Whoever has the most shows how large the chat is, when nobody counted it.
    final all = s.all.fold(known, (n, d) => d.bytes > n ? d.bytes : n);
    DeviceCard card(Device d, {bool wide = false}) => DeviceCard(
      key: ValueKey(d.id),
      device: d,
      mine: d.id == s.me.id,
      things: s.counts.things,
      all: all,
      wide: wide,
      onTap: () => context.push('/devices/${d.id}'),
    );
    final off = sayClocks(s.devices);
    final clocks = off == null ? null : ClockNote(off);
    void add() => context.push('/pair');
    if (!context.yfWide) {
      return YfPage(
        title: 'My devices',
        actions: [YfIconButton(icon: Ph.plus, label: 'Add a device', filled: true, onTap: add)],
        children: [
          s.devices.isEmpty ? _Alone(add: add) : _State(state: s),
          ?clocks,
          for (final d in s.all) card(d),
          YfCard(child: _Away(text: awayText(s))),
        ],
      );
    }
    final order = [s.me, ...s.devices.where((d) => d.home), ...s.devices.where((d) => !d.home)];
    return WidePage(
      title: 'My devices',
      actions: [LoudButton(label: 'Add a device', icon: Ph.plus, onTap: add)],
      children: [
        ?clocks,
        CardGrid(children: [for (final d in order) card(d, wide: true)]),
        _HomeCard(me: s.me, others: s.devices.any((d) => d.home)),
        const YfCard(
          padding: EdgeInsets.all(18),
          child: YfRow(
            icon: Ph.terminalWindow,
            title: 'No screen on it?',
            detail: 'Run “yfme home” and scan the code it prints',
          ),
        ),
        YfCard(
          padding: const EdgeInsets.all(18),
          child: _Away(text: awayText(s)),
        ),
      ],
    );
  }
}

class _Away extends StatelessWidget {
  const _Away({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) =>
      YfRow(icon: Ph.globe, title: 'Away from home', detail: text, onTap: () => showAway(context));
}

/// Whether all that is awake has everything.
class _State extends StatelessWidget {
  const _State({required this.state});
  final CoreState state;

  @override
  Widget build(BuildContext context) {
    final behind = [
      for (final d in state.devices)
        if (d.connected && d.waiting > 0) d,
    ];
    final asleep = [
      for (final d in state.devices)
        if (!d.connected) d.name,
    ];
    final sleeps = asleep.isEmpty
        ? null
        : asleep.length == 1
        ? '${asleep.single} catches up when it wakes'
        : '${listText(asleep)} catch up when they wake';
    if (behind.isEmpty) {
      return _Banner(
        icon: Ph.check,
        title: asleep.length == state.devices.length
            ? 'No other device is awake'
            : 'Every device is up to date',
        detail: sleeps ?? 'All of them are awake',
      );
    }
    final n = behind.fold(0, (n, d) => n + d.waiting);
    return _Banner(
      icon: Ph.arrowsClockwise,
      title: '${listText([for (final d in behind) d.name])} still catching up',
      detail: '${sayCount(n, 'thing')} on the way',
      onTap: () => context.push('/transfers'),
    );
  }
}

class _Alone extends StatelessWidget {
  const _Alone({required this.add});
  final VoidCallback add;

  @override
  Widget build(BuildContext context) => _Banner(
    icon: Ph.plus,
    title: 'Only this device so far',
    detail: 'Add another one, and your chat is on both. Two copies are safer than one.',
    onTap: add,
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.title, required this.detail, this.onTap});
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      color: p.accentSoft,
      onTap: onTap,
      child: Row(
        spacing: YfSpace.m,
        children: [
          YfBadge(icon, size: 48, filled: true),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(title, style: YfType.title.copyWith(color: p.ink)),
                Text(detail, style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What a Home device is good for, and the switch that makes this computer one.
class _HomeCard extends ConsumerWidget {
  const _HomeCard({required this.me, required this.others});
  final Device me;
  final bool others;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final what = 'this ${thisIs(me)}';
    return YfCard(
      padding: const EdgeInsets.all(YfSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: YfSpace.blocks,
            children: [
              const YfBadge(Ph.house, size: 52, filled: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: YfSpace.xs,
                  children: [
                    Text('What a Home device does', style: YfType.title.copyWith(color: p.ink)),
                    Text(
                      'It stays on, keeps a full copy and hands things over while your other devices '
                      'sleep. An old laptop, a mini PC or this computer is fine. It costs nothing.',
                      style: YfType.body.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (me.computer)
            YfSwitchRow(
              icon: Ph.house,
              title: others ? 'Make $what one too' : 'Make $what one',
              detail: 'Two copies are safer than one',
              value: me.home,
              onChanged: (v) => ref.run(MakeHome(me.id, on: v)),
            ),
        ],
      ),
    );
  }
}
